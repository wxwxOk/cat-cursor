import AppKit
import Metal
import IOSurface
import CatCursorCore

/// Keep the artwork in a small layer. Moving the layer within a transparent
/// margin avoids a synchronous WindowServer round trip on every mouse update.
@MainActor
private final class TrackingPanel: NSPanel {
    let artwork = CALayer()
    private var displayBounds: CGRect?

    init() {
        let frame = CGRect(x: 0, y: 0, width: 1280, height: 1024)
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        isFloatingPanel = true
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.cursorWindow)))
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        colorSpace = .sRGB

        // A layer-hosting view has no window-sized drawing buffer.
        let host = NSView(frame: frame)
        let root = CALayer()
        root.frame = host.bounds
        host.layer = root
        host.wantsLayer = true
        artwork.contentsGravity = .center
        root.addSublayer(artwork)
        contentView = host
        NotificationCenter.default.addObserver(self, selector: #selector(resetDisplay),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    @objc private func resetDisplay() {
        displayBounds = nil
        nextPosition = nil
    }

    // Only defer a local move when the new cat image can share its commit.
    // Keep screen changes and resizes immediate.
    private var nextPosition: CGPoint?

    func applyPosition() {
        guard let nextPosition else { return }
        if artwork.position != nextPosition { artwork.position = nextPosition }
        self.nextPosition = nil
    }

    func cancelPosition() { nextPosition = nil }

    func place(at center: CGPoint, side: CGFloat, deferPosition: Bool = false) {
        var later = deferPosition
        let rect = CGRect(x: round(center.x - side * 0.5), y: round(center.y - side * 0.5),
                          width: side, height: side)
        var frame = self.frame
        if !frame.contains(rect) || displayBounds?.contains(center) != true {
            let origin = CGPoint(x: round(rect.midX - frame.width / 2), y: round(rect.midY - frame.height / 2))
            if origin != frame.origin {
                setFrameOrigin(origin)
                frame = self.frame
            }
            displayBounds = screen?.frame
            later = false
        }
        let local = CGPoint(x: rect.midX - frame.minX, y: rect.midY - frame.minY)
        if artwork.bounds.size != rect.size {
            artwork.bounds = CGRect(origin: .zero, size: rect.size)
            later = false
        }
        nextPosition = local
        if !later { applyPosition() }
    }
}

/// Independent zero-lag floating dot panel pinned directly to the real macOS pointer hotspot,
/// matching the `#dot` target on catcursor.space (or a glowing red laser dot).
@MainActor
public final class PointerDotWindow {
    private let panel: NSPanel
    private let dotView: PointerDotView
    private let windowSize: CGFloat = 34
    private var isVisible = false

    public init() {
        let frame = NSRect(x: 0, y: 0, width: windowSize, height: windowSize)
        panel = NSPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isFloatingPanel = true
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.cursorWindow)) - 1)
        panel.collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .stationary,
            .ignoresCycle
        ]

        dotView = PointerDotView(frame: NSRect(origin: .zero, size: frame.size))
        dotView.wantsLayer = true
        dotView.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentView = dotView
    }

    public func hide() {
        if isVisible {
            panel.orderOut(nil)
            isVisible = false
        }
    }

    public func update(pointerScreenPos: CGPoint, style: PointerDotStyle, enabled: Bool) {
        guard enabled, style != .off else {
            hide()
            return
        }

        let origin = CGPoint(
            x: round(pointerScreenPos.x - windowSize * 0.5),
            y: round(pointerScreenPos.y - windowSize * 0.5)
        )
        if panel.frame.origin != origin {
            panel.setFrameOrigin(origin)
        }

        if dotView.style != style {
            dotView.style = style
            dotView.needsDisplay = true
        }

        if !isVisible {
            panel.orderFrontRegardless()
            isVisible = true
        }
    }
}

private final class PointerDotView: NSView {
    var style: PointerDotStyle = .classic

    override var isOpaque: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)

        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        switch style {
        case .off:
            return

        case .classic:
            // Classic catcursor.space dot: crisp #050505 circle with bright white rim + subtle drop shadow
            ctx.saveGState()
            let r: CGFloat = 5.4
            let shadowRect = CGRect(x: center.x - r - 2.4, y: center.y - r - 3.2, width: (r + 2.4) * 2, height: (r + 2.4) * 2)
            ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.14))
            ctx.fillEllipse(in: shadowRect)

            let dotRect = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
            ctx.setFillColor(CGColor(srgbRed: 0.02, green: 0.02, blue: 0.02, alpha: 0.98))
            ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.98))
            ctx.setLineWidth(2.6)
            ctx.fillEllipse(in: dotRect)
            ctx.strokeEllipse(in: dotRect)
            ctx.restoreGState()

        case .laser:
            // Playful glowing red laser pointer dot!
            ctx.saveGState()
            let cs = CGColorSpaceCreateDeviceRGB()
            let haloColors: [CGColor] = [
                CGColor(srgbRed: 0.98, green: 0.22, blue: 0.22, alpha: 0.52),
                CGColor(srgbRed: 0.98, green: 0.22, blue: 0.22, alpha: 0.0)
            ]
            if let grad = CGGradient(colorsSpace: cs, colors: haloColors as CFArray, locations: [0.0, 1.0]) {
                ctx.drawRadialGradient(
                    grad,
                    startCenter: center,
                    startRadius: 2.0,
                    endCenter: center,
                    endRadius: 14.5,
                    options: []
                )
            }
            let r: CGFloat = 5.0
            let dotRect = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
            ctx.setFillColor(CGColor(srgbRed: 0.96, green: 0.19, blue: 0.22, alpha: 1.0))
            ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.95))
            ctx.setLineWidth(2.0)
            ctx.fillEllipse(in: dotRect)
            ctx.strokeEllipse(in: dotRect)

            // Tiny bright specular core
            let cr: CGFloat = 1.9
            ctx.setFillColor(CGColor(srgbRed: 1, green: 0.92, blue: 0.92, alpha: 0.95))
            ctx.fillEllipse(in: CGRect(x: center.x - cr, y: center.y - cr, width: cr * 2, height: cr * 2))
            ctx.restoreGState()
        }
    }
}

/// Only the serial worker encodes commands or releases the renderer's scratch
/// buffers. The main actor owns the layer, reservations and presentation order.
@MainActor
private final class MetalPresenter {
    let pipeline: MetalCatPipeline
    private let panel: TrackingPanel
    private var layer: CALayer { panel.artwork }
    private let worker: Worker
    var renderer: MetalCatRenderer { worker.renderer }
    private var allocationFailed = false
    var failed: Bool { allocationFailed || renderer.failed }

    private final class Worker: @unchecked Sendable {
        let queue = DispatchQueue(label: "CatCursor.draw", qos: .userInteractive)
        let renderer: MetalCatRenderer

        init?(_ pipeline: MetalCatPipeline) {
            guard let renderer = MetalCatRenderer(pipeline) else { return nil }
            self.renderer = renderer
        }
    }

    // Only the worker writes to a reserved texture.
    private final class Slot: @unchecked Sendable {
        let texture: MTLTexture
        let surface: IOSurface
        @MainActor var busy = false

        init?(_ pipeline: MetalCatPipeline, width: Int, height: Int) {
            guard let texture = pipeline.displayTexture(width: width, height: height),
                  let surface = texture.iosurface else { return nil }
            self.texture = texture
            self.surface = surface
        }
    }

    private var slots = [Slot]()
    private var displayed: Slot?
    private var inFlight = 0
    private var submitted: UInt64 = 0
    private var presented: UInt64 = 0

    init?(_ pipeline: MetalCatPipeline, panel: TrackingPanel) {
        self.panel = panel
        guard let worker = Worker(pipeline) else { return nil }
        self.pipeline = pipeline
        self.worker = worker
    }

    // A CPU frame, a resize or a hidden window supersedes all earlier commands.
    func invalidate() {
        presented = submitted
        displayed = nil
    }

    func releaseBuffers() {
        invalidate()
        slots.removeAll()
        worker.queue.async { [worker] in worker.renderer.releaseBuffers() }
    }

    private func availableSlot(width: Int, height: Int) -> Slot? {
        if let first = slots.first, first.texture.width != width || first.texture.height != height {
            invalidate()
            slots.removeAll()
        }
        // The layer may retain its current image before the compositor takes
        // a use count. Older images may still be on screen after a commit.
        if let slot = slots.first(where: { !$0.busy && $0 !== displayed && !$0.surface.isInUse }) {
            return slot
        }
        guard slots.count < 4 else { return nil }
        guard let slot = Slot(pipeline, width: width, height: height) else {
            allocationFailed = true
            return nil
        }
        slots.append(slot)
        return slot
    }

    func draw(snapshot: CatFrameSnapshot, ppu: Double, scale: Double,
              options: CatRenderer.RenderOptions) -> Bool {
        guard !failed, inFlight < 3,
              let slot = availableSlot(width: Int(ceil(layer.bounds.width * scale)),
                                       height: Int(ceil(layer.bounds.height * scale))) else { return false }
        submitted += 1
        let serial = submitted
        slot.busy = true
        inFlight += 1
        let finish: @Sendable () -> Void = { [weak self] in
            DispatchQueue.main.async {
                guard let self else { return }
                slot.busy = false
                self.inFlight -= 1
                guard serial > self.presented, !self.failed else { return }
                self.presented = serial
                self.displayed = slot
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                self.panel.applyPosition()
                self.layer.contents = slot.surface
                CATransaction.commit()
            }
        }
        worker.queue.async { [worker] in
            autoreleasepool {
                if !worker.renderer.submit(slot.texture, pose: snapshot.pose, yaw: snapshot.yaw, ppu: ppu,
                                           scale: scale, options: options, completed: finish) {
                    finish()
                }
            }
        }
        return true
    }
}

/// Transparent, click-through floating NSPanel that tracks the cat across all Spaces and displays.
@MainActor
public final class CatOverlayWindow {
    public static let basePixelsPerUnit: Double = 46.0

    private let panel = TrackingPanel()
    private let surface = CatRenderer.LiveSurface()
    private var metal: MetalPresenter?
    private var lastFrame: CatFrameSnapshot?
    private var lastOptions = CatRenderer.RenderOptions()
    private var lastScale = 0.0
    public init() {
        Task.detached(priority: .utility) { [weak self] in
            guard let pipeline = MetalCatPipeline.preferred() else { return }
            await self?.enableMetal(pipeline)
        }
    }

    private func enableMetal(_ pipeline: MetalCatPipeline) {
        guard let presenter = MetalPresenter(pipeline, panel: panel) else { return }
        metal = presenter
        lastFrame = nil
    }

    private func clearFrame() {
        panel.cancelPosition()
        surface.releaseBuffers()
        metal?.releaseBuffers()
        lastFrame = nil
        panel.artwork.contents = nil
    }

    public func show() {
        panel.orderFrontRegardless()
    }

    public func hide() {
        clearFrame()
        panel.orderOut(nil)
    }

    public func update(
        snapshot: CatFrameSnapshot,
        settings: AppSettings
    ) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let sizeScale = settings.sizeScale
        let coat = settings.coat
        let bones = settings.showBones
        let side = ceil(260 * max(0.75, sizeScale))
        panel.place(at: snapshot.position, side: side, deferPosition: metal != nil)
        let scale = panel.backingScaleFactor

        // Moving the panel alone does not change the pixels in its backing layer.
        let options = CatRenderer.RenderOptions(coat: coat, showBones: bones)
        let layer = panel.artwork
        if metal?.failed != true, let previous = lastFrame, previous.yaw == snapshot.yaw, previous.pose == snapshot.pose,
           lastOptions == options, lastScale == sizeScale, layer.contentsScale == scale {
            panel.applyPosition()
            return
        }
        let ppu = CatOverlayWindow.basePixelsPerUnit * sizeScale
        if layer.contentsScale != scale { layer.contentsScale = scale }
        if let metal, metal.draw(snapshot: snapshot, ppu: ppu, scale: scale, options: options) {
            // Keep the previous image visible until the first GPU frame is ready.
            surface.releaseBuffers()
        } else {
            panel.applyPosition()
            metal?.invalidate()
            if metal?.failed == true { metal = nil }
            // The CPU also renders a single frame when all display surfaces are busy.
            layer.contents = surface.frame(size: layer.bounds.size, pose: snapshot.pose, yaw: snapshot.yaw,
                                           pixelsPerUnit: ppu, scale: scale, options: options)
        }
        lastFrame = snapshot
        lastOptions = options
        lastScale = sizeScale
    }
}
