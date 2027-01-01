import CoreGraphics
import Foundation

/// Both renderers use the same projected decal geometry. The Metal path records
/// edges only. The fragment shader computes coverage and blends the colors.
protocol CatInk: AnyObject {
    func saveGState()
    func restoreGState()
    func translateBy(x: CGFloat, y: CGFloat)
    func rotate(by: CGFloat)
    func scaleBy(x: CGFloat, y: CGFloat)
    func setAlpha(_ value: CGFloat)
    func setLineWidth(_ width: CGFloat)
    func setLineJoin(_ join: CGLineJoin)
    func setLineCap(_ cap: CGLineCap)
    func setFillColor(_ color: CGColor)
    func setStrokeColor(_ color: CGColor)
    func beginPath()
    func closePath()
    func addPath(_ path: CGPath)
    func move(to: CGPoint)
    func addLine(to: CGPoint)
    func addQuadCurve(to: CGPoint, control: CGPoint)
    func addArc(center: CGPoint, radius: CGFloat, startAngle: CGFloat, endAngle: CGFloat, clockwise: Bool)
    func fillEllipse(in: CGRect)
    func fillPath()
    func strokePath()
    func drawPath(using: CGPathDrawingMode)
}

extension CGContext: CatInk {
    func fillPath() { fillPath(using: .winding) }
}

typealias GPUVector = SIMD4<Float>

extension SIMD4 where Scalar == Float {
    init(rgba color: CGColor) {
        let c = color.components!
        self = c.count == 2 ? .init(Float(c[0]), Float(c[0]), Float(c[0]), Float(c[1]))
                            : .init(Float(c[0]), Float(c[1]), Float(c[2]), Float(c[3]))
    }
}

/// Each draw instance is three float4s. Bounds are in rig coordinates.
final class MetalInk: CatInk {
    enum Kind: Float { case fill, stroke, fur, outline, rim, shadow }
    private struct State {
        var transform = CGAffineTransform.identity
        var alpha: CGFloat = 1
        var width: CGFloat = 1
        var fill = CatPalette.colInk
        var stroke = CatPalette.colInk
    }
    private var state = State()
    private var stack: [State] = []
    private enum PointCommand {
        case move(CGPoint)
        case line(CGPoint)
        case close
    }
    private var lines = [PointCommand]()
    private var curves: CGMutablePath?
    private(set) var instances: [GPUVector] = []
    private(set) var edges: [GPUVector] = []
    var clipToFur = false
    var unit: Double = 1

    func reset(unit: Double) {
        instances.removeAll(keepingCapacity: true)
        edges.removeAll(keepingCapacity: true)
        state = State()
        self.unit = unit
        clipToFur = false
        beginPath()
    }

    func saveGState() { stack.append(state) }
    func restoreGState() { state = stack.removeLast() }
    func translateBy(x: CGFloat, y: CGFloat) { state.transform = state.transform.translatedBy(x: x, y: y) }
    func rotate(by a: CGFloat) { state.transform = state.transform.rotated(by: a) }
    func scaleBy(x: CGFloat, y: CGFloat) { state.transform = state.transform.scaledBy(x: x, y: y) }
    func setAlpha(_ value: CGFloat) { state.alpha = value }
    func setLineWidth(_ width: CGFloat) { state.width = width }
    // The shader uses circular distance at all stroke ends and joins.
    func setLineJoin(_ join: CGLineJoin) {}
    func setLineCap(_ cap: CGLineCap) {}
    func setFillColor(_ color: CGColor) { state.fill = color }
    func setStrokeColor(_ color: CGColor) { state.stroke = color }
    func beginPath() {
        lines.removeAll(keepingCapacity: true)
        curves = nil
    }

    // Straight segments make up most face decals. Send their coordinates
    // directly to the Metal edge list. Only paths with curves need CGPath.
    private func curvePath() -> CGMutablePath {
        if let curves { return curves }
        let path = CGMutablePath()
        for command in lines {
            switch command {
            case .move(let p): path.move(to: p)
            case .line(let p): path.addLine(to: p)
            case .close: path.closeSubpath()
            }
        }
        curves = path
        return path
    }

    func closePath() {
        if let curves { curves.closeSubpath() }
        else { lines.append(.close) }
    }
    func addPath(_ p: CGPath) { curvePath().addPath(p, transform: state.transform) }
    func move(to p: CGPoint) {
        if let curves { curves.move(to: p, transform: state.transform) }
        else { lines.append(.move(p.applying(state.transform))) }
    }
    func addLine(to p: CGPoint) {
        if let curves { curves.addLine(to: p, transform: state.transform) }
        else { lines.append(.line(p.applying(state.transform))) }
    }
    func addQuadCurve(to p: CGPoint, control c: CGPoint) {
        curvePath().addQuadCurve(to: p, control: c, transform: state.transform)
    }
    func addArc(center: CGPoint, radius: CGFloat, startAngle: CGFloat, endAngle: CGFloat, clockwise: Bool) {
        curvePath().addArc(center: center, radius: radius, startAngle: startAngle, endAngle: endAngle,
                           clockwise: clockwise, transform: state.transform)
    }
    func fillEllipse(in rect: CGRect) {
        let ellipse = CGMutablePath()
        ellipse.addEllipse(in: rect, transform: state.transform)
        record(ellipse, using: .fill)
    }
    func fillPath() { drawPath(using: .fill) }
    func strokePath() { drawPath(using: .stroke) }

    func mask(_ kind: Kind, bounds: GPUVector, color: CGColor) {
        instances.append(bounds)
        instances.append(GPUVector(rgba: color))
        instances.append(.init(kind.rawValue, 0, 0, 0))
    }

    func drawPath(using mode: CGPathDrawingMode) {
        record(curves, using: mode)
        beginPath()
    }

    private func record(_ path: CGPath?, using mode: CGPathDrawingMode) {
        guard state.alpha > 0 else { return }
        let start = edges.count
        var first = CGPoint.zero, last = CGPoint.zero
        func segment(_ to: CGPoint) {
            if last != to {
                edges.append(.init(Float(last.x), Float(last.y), Float(to.x), Float(to.y)))
                last = to
            }
        }
        let rect: CGRect
        if let path {
            rect = path.boundingBox
            path.applyWithBlock { element in
                let points = element.pointee.points
                switch element.pointee.type {
                case .moveToPoint: first = points[0]; last = first
                case .addLineToPoint: segment(points[0])
                case .closeSubpath: segment(first)
                case .addQuadCurveToPoint:
                    let a = last, b = points[0], c = points[1]
                    let error = hypot(a.x + c.x - 2*b.x, a.y + c.y - 2*b.y) * self.unit
                    let steps = min(16, max(1, Int(ceil(sqrt(error * 2)))))
                    for i in 1...steps {
                        let t = Double(i) / Double(steps), s = 1 - t
                        segment(.init(x: s*s*a.x + 2*s*t*b.x + t*t*c.x, y: s*s*a.y + 2*s*t*b.y + t*t*c.y))
                    }
                case .addCurveToPoint:
                    let a = last, b = points[0], c = points[1], d = points[2]
                    for i in 1...8 {
                        let t = Double(i) / 8, s = 1 - t
                        let x = s*s*s*a.x + 3*s*s*t*b.x + 3*s*t*t*c.x + t*t*t*d.x
                        let y = s*s*s*a.y + 3*s*s*t*b.y + 3*s*t*t*c.y + t*t*t*d.y
                        segment(.init(x: x, y: y))
                    }
                @unknown default: break
                }
            }
        } else {
            var left = CGFloat.infinity, top = CGFloat.infinity
            var right = -left, bottom = -top
            for command in lines {
                switch command {
                case .move(let p): first = p; last = p
                case .line(let p): segment(p)
                case .close: segment(first)
                }
                left = min(left, last.x)
                top = min(top, last.y)
                right = max(right, last.x)
                bottom = max(bottom, last.y)
            }
            guard !lines.isEmpty else { return }
            rect = CGRect(x: left, y: top, width: right - left, height: bottom - top)
        }
        guard edges.count > start else { return }
        func draw(_ kind: Kind, _ color: CGColor, radius: CGFloat) {
            let r = rect.insetBy(dx: -radius - 1/unit, dy: -radius - 1/unit)
            var rgba = GPUVector(rgba: color)
            rgba.w *= Float(state.alpha)
            instances.append(.init(Float(r.minX), Float(r.minY), Float(r.maxX), Float(r.maxY)))
            instances.append(rgba)
            // Codes 6 and 7 are fills and strokes clipped to the fur.
            instances.append(.init(kind.rawValue + (clipToFur ? 6 : 0), Float(start), Float(edges.count),
                                   Float(radius)))
        }
        if mode != .stroke { draw(.fill, state.fill, radius: 0) }
        if mode != .fill {
            draw(.stroke, state.stroke, radius: state.width * hypot(state.transform.a, state.transform.b) / 2)
        }
    }
}
