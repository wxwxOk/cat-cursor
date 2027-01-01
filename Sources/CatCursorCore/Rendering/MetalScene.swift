import Foundation
import CoreGraphics

/// Float4 layouts mirror Frame, Bone and segment records in MetalShader.
final class MetalScene {
    let ink = MetalInk()
    let workspace = RigWorkspace()
    private static let shadowColor = CGColor(gray: 0, alpha: 1)
    var bounds = GPUVector.zero
    var frame = [GPUVector]()
    var bones = [GPUVector]()
    var segments = [GPUVector]()
    var shadowPairs = [SIMD2<UInt32>]()
    var ends = [UInt32](repeating: 0, count: 10)
    var gridWidth = 0, gridHeight = 0
    var maskWidth = 0, maskHeight = 0
    var shadowWidth = 0, shadowHeight = 0

    func project(_ ws: RigWorkspace, rig: SolvedCatRig, pose: CatPose, unit: Double, anchor: Double,
                 width: Int, height: Int, options: CatRenderer.RenderOptions) {
        ink.reset(unit: unit)
        bones.removeAll(keepingCapacity: true)
        segments.removeAll(keepingCapacity: true)
        shadowPairs.removeAll(keepingCapacity: true)
        frame.removeAll(keepingCapacity: true)
        let origin = Double(width) / 2
        let sh = pose.shadow.scale, sx = min(2, max(1, unit)), sy = sx * CatRigSpec.sinElev
        var x0 = Double.infinity, x1 = -Double.infinity, y0 = x0, y1 = x1
        for i in 0..<ws.count {
            let x = pose.root.x + (ws.shX[i] - pose.root.x) * sh
            let y = pose.root.z + (ws.shZ[i] - pose.root.z) * sh
            let spread = 0.55 + max(0, ws.wy[i]) / 38
            let xx = ws.shXX[i] * sh * sh, yy = ws.shZZ[i] * sh * sh
            let dx = sqrt(xx) + 4.5 * spread, dy = sqrt(yy) + 4.5 * spread
            x0 = min(x0, x - dx)
            x1 = max(x1, x + dx)
            y0 = min(y0, y - dy)
            y1 = max(y1, y + dy)
            bones.append(.init(Float(ws.cx[i]), Float(ws.cy[i]), Float(ws.cz[i]), Float(ws.part[i])))
            bones.append(.init(Float(ws.cxx[i]), Float(ws.cxy[i]), Float(ws.cyy[i]), Float(ws.approxR[i])))
            bones.append(.init(Float(ws.inv00[i]), Float(ws.inv01[i]), Float(ws.inv11[i]), Float(ws.zVar[i])))
            bones.append(.init(Float(ws.dzx[i]), Float(ws.dzy[i]), Float(ws.rad2[i]), 0))
            bones.append(.init(Float(x), Float(y), Float(spread), Float(ws.shMinR[i])))
            bones.append(.init(Float(xx), Float(ws.shXZ[i] * sh * sh), Float(yy), 0))
        }
        var crouch = 0.0
        for part in 0..<9 {
            for span in ws.spans where span.part == part {
                let end = max(span.a + 1, span.b)
                for j in span.a..<end {
                    let blend = span.rim == 1 && part != RigWorkspace.partTail && j == end - 1
                    segments.append(.init(Float(j), Float(min(j + 1, span.b)), blend ? 2.5 : 0, 0))
                }
                let step = part >= RigWorkspace.partEarL ? max(1, span.b - span.a) : (part == 5 ? 2 : 1)
                for j in stride(from: span.a, to: end, by: step) {
                    shadowPairs.append(.init(UInt32(j), UInt32(min(j + step, span.b))))
                }
            }
            if part == 0 {
                crouch = ws.bellyWelds(rig: rig, pose: pose) { a, b, shrink in
                    segments.append(.init(Float(a), Float(b), 0, Float(shrink)))
                }
            }
            ends[part + 1] = UInt32(segments.count)
        }
        gridWidth = ws.gridW
        gridHeight = ws.gridH
        let left = floor(ws.gridX0 * unit + origin) - 2, top = floor(ws.gridY0 * unit + anchor) - 2
        maskWidth = Int(ceil((ws.gridX0 + Double(gridWidth) * ws.gridStep) * unit + origin) - left) + 2
        maskHeight = Int(ceil((ws.gridY0 + Double(gridHeight) * ws.gridStep) * unit + anchor) - top) + 2
        bounds = .init(Float((left-origin)/unit), Float((top-anchor)/unit),
                       Float((left+Double(maskWidth)-origin)/unit), Float((top+Double(maskHeight)-anchor)/unit))
        let shLeft = floor(x0*sx) - 2, shTop = floor(y0*sy) - 2
        shadowWidth = Int(ceil(x1*sx) - shLeft) + 2
        shadowHeight = Int(ceil(y1*sy) - shTop) + 2
        let opacity = options.showShadow ? min(1, max(0, pose.shadow.alpha)) * 0.16 : 0
        if opacity > 0.002 {
            let rect = GPUVector(Float(shLeft/sx), Float(shTop/sx),
                                 Float((shLeft+Double(shadowWidth))/sx), Float((shTop+Double(shadowHeight))/sx))
            ink.mask(.shadow, bounds: rect, color: Self.shadowColor)
        } else {
            shadowPairs.removeAll(keepingCapacity: true)
            shadowWidth = 0
            shadowHeight = 0
        }
        let l = CatRigSolver.projectRigYDown(rig.earL.tip), r = CatRigSolver.projectRigYDown(rig.earR.tip)
        frame.append(.init(Float(ws.gridX0), Float(ws.gridY0), Float(ws.gridStep), Float(unit)))
        frame.append(.init(Float(gridWidth), Float(gridHeight), Float(width), Float(height)))
        frame.append(.init(Float(origin), Float(anchor), Float(0.5+4.5*(1-crouch)), Float(CatRigSpec.earMelt)))
        frame.append(.init(Float(l.x), Float(l.y), Float(r.x), Float(r.y)))
        frame.append(.init(Float(left), Float(top), Float(maskWidth), Float(maskHeight)))
        frame.append(.init(Float(shLeft), Float(shTop), Float(shadowWidth), Float(shadowHeight)))
        frame.append(.init(Float(sx), Float(sy), Float(opacity), Float(ws.count)))
        frame.append(.init(Float(CatRigSpec.outline * options.stickerOutlineScale), 0,
                           Float(max(0.85, 1/unit)), 0))
    }
}
