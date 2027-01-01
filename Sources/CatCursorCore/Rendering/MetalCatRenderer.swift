import Foundation
import Metal
import IOSurface
import os

private enum Pass: String, CaseIterable {
    case clearCoverage, project, contours, mergeParts, earsTail, trace
    case softenLegs, finishLegs, softenBody, blurForward, blurBackward
    case smoothNodes, depths, filterRims, paintNodes, shadows, resolve
}

public struct MetalCatPipeline: Sendable {
    public let device: MTLDevice
    fileprivate let render: MTLRenderPipelineState
    fileprivate let kernels: [Pass: MTLComputePipelineState]

    init?(device: MTLDevice? = MTLCreateSystemDefaultDevice()) {
        guard let device, device.hasUnifiedMemory, device.supportsFamily(.apple4) else { return nil }
        self.device = device
        do {
            let lib = try device.makeLibrary(source: MetalShader.source, options: nil)
            var kernels: [Pass: MTLComputePipelineState] = [:]
            for pass in Pass.allCases {
                guard let fn = lib.makeFunction(name: pass.rawValue) else { return nil }
                let desc = MTLComputePipelineDescriptor()
                desc.computeFunction = fn
                desc.supportIndirectCommandBuffers = ContourCommands.passes.contains { $0.pass == pass }
                kernels[pass] = try device.makeComputePipelineState(descriptor: desc, options: [], reflection: nil)
            }
            self.kernels = kernels
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = lib.makeFunction(name: "vertexMain")
            descriptor.fragmentFunction = lib.makeFunction(name: "fragmentMain")
            let color = descriptor.colorAttachments[0]!
            color.pixelFormat = .bgra8Unorm
            color.isBlendingEnabled = true
            color.sourceRGBBlendFactor = .one
            color.destinationRGBBlendFactor = .oneMinusSourceAlpha
            color.sourceAlphaBlendFactor = .one
            color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            render = try device.makeRenderPipelineState(descriptor: descriptor)
        } catch {
            NSLog("CatCursor Metal: %@", String(describing: error))
            return nil
        }
    }

    func target(width: Int, height: Int, shared: Bool = false) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width,
                                                                 height: height, mipmapped: false)
        descriptor.storageMode = shared ? .shared : .private
        descriptor.usage = .renderTarget
        return device.makeTexture(descriptor: descriptor)
    }

    /// The texture and the compositor share the same BGRA pixels.
    public func displayTexture(width: Int, height: Int) -> MTLTexture? {
        guard width > 0, height > 0,
              let surface = IOSurface(properties: [.width: width, .height: height, .bytesPerElement: 4,
                                                   .pixelFormat: 0x42475241]) else { return nil }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width,
                                                                 height: height, mipmapped: false)
        descriptor.storageMode = .shared
        descriptor.usage = .renderTarget
        return device.makeTexture(descriptor: descriptor, iosurface: surface, plane: 0)
    }

    /// Time the same poses, including completion, off the main thread. Ignore
    /// compilation, allocation and three warmup frames for both renderers.
    public static func preferred() -> Self? {
        guard let pipeline = Self(), let gpu = MetalCatRenderer(pipeline),
              let target = pipeline.displayTexture(width: 520, height: 520) else { return nil }
        let cpu = CatRenderer.LiveSurface()
        var times = [[UInt64](), [UInt64]()]
        let options = CatRenderer.RenderOptions(stickerOutlineScale: 1)
        for i in 0..<18 {
            guard !Task.isCancelled else { return nil }
            let pose = CatAnimations.evaluate(clip: i.isMultiple(of: 2) ? .walk : .run, progress: Double(i)/18)
            let yaw = Double(i)*0.42
            for j in 0...1 {
                let mode = (i+j)%2
                let start = DispatchTime.now().uptimeNanoseconds
                if mode == 0 {
                    guard cpu.frame(size: .init(width: 260, height: 260), pose: pose, yaw: yaw,
                                    pixelsPerUnit: 46, scale: 2, options: options) != nil else { return nil }
                } else {
                    guard gpu.offscreen(target, pose: pose, yaw: yaw, ppu: 46, scale: 2, options: options)
                    else { return nil }
                }
                if i >= 3 { times[mode].append(DispatchTime.now().uptimeNanoseconds - start) }
            }
        }
        return times[1].sorted()[7] < times[0].sorted()[7] ? pipeline : nil
    }
}

/// One immutable stream for the dependent contour passes. The parent encoder
/// binds the current frame's buffers, so the stream can outlive any input slot.
private struct ContourCommands {
    static let passes: [(pass: Pass, depth: Int)] = [
        (.contours, 9), (.softenLegs, 4), (.finishLegs, 4), (.mergeParts, 1),
        (.softenBody, 1), (.blurForward, 1), (.blurBackward, 1), (.blurForward, 1),
        (.earsTail, 1), (.blurForward, 1), (.trace, 10)
    ]

    let width: Int
    let height: Int
    let buffer: MTLIndirectCommandBuffer

    init?(_ pipeline: MetalCatPipeline, width: Int, height: Int) {
        // Round up once per growth. Shaders clip to the exact active grid.
        self.width = (width + 15) & ~15
        self.height = (height + 7) & ~7
        let descriptor = MTLIndirectCommandBufferDescriptor()
        descriptor.commandTypes = .concurrentDispatchThreads
        descriptor.inheritBuffers = true
        descriptor.inheritPipelineState = false
        guard let buffer = pipeline.device.makeIndirectCommandBuffer(
            descriptor: descriptor, maxCommandCount: Self.passes.count, options: []
        ) else { return nil }
        self.buffer = buffer
        for (index, step) in Self.passes.enumerated() {
            guard let state = pipeline.kernels[step.pass] else { return nil }
            let command = buffer.indirectComputeCommandAt(index)
            command.setBarrier()
            command.setComputePipelineState(state)
            if step.pass == .mergeParts {
                command.concurrentDispatchThreads(.init(width: self.width * self.height, height: 1, depth: 1),
                                                  threadsPerThreadgroup: .init(width: 128, height: 1, depth: 1))
            } else {
                command.concurrentDispatchThreads(.init(width: self.width, height: self.height, depth: step.depth),
                                                  threadsPerThreadgroup: .init(width: 16, height: 8, depth: 1))
            }
        }
    }
}

/// The GPU owns the scratch buffers. A serial command queue orders all writes.
/// Each outstanding frame has a separate slot for its immutable CPU inputs.
public final class MetalCatRenderer {
    private let pipeline: MetalCatPipeline
    private let queue: MTLCommandQueue
    private let scene = MetalScene()
    private let inputs = [Inputs(), Inputs(), Inputs()]
    private var scratch: MTLBuffer?
    private var contours: ContourCommands?
    private let stats = OSAllocatedUnfairLock(initialState: Stats())

    private final class Inputs {
        var buffer: MTLBuffer?
        let pass = MTLRenderPassDescriptor()
        var shapes = 0, edges = 0, spans = 0, shadows = 0, frame = 0, ends = 0

        init() {
            let target = pass.colorAttachments[0]!
            target.loadAction = .clear
            target.storeAction = .store
            target.clearColor = MTLClearColorMake(0, 0, 0, 0)
        }

        func upload(_ s: MetalScene, device: MTLDevice) -> MTLBuffer? {
            spans = s.bones.count * 16
            shapes = spans + s.segments.count * 16
            edges = shapes + s.ink.instances.count * 16
            shadows = edges + max(1, s.ink.edges.count) * 16
            frame = (shadows + max(1, s.shadowPairs.count) * 8 + 15) & ~15
            ends = frame + s.frame.count * 16
            let size = ends + s.ends.count * 4
            if (buffer?.length ?? 0) < size {
                buffer = device.makeBuffer(length: max(16384, size*2), options: .storageModeShared)
            }
            guard let buffer else { return nil }
            let bytes = buffer.contents()
            func write<T>(_ items: [T], _ offset: Int) {
                if items.isEmpty { return }
                items.withUnsafeBytes {
                    (bytes + offset).copyMemory(from: $0.baseAddress!, byteCount: $0.count)
                }
            }
            write(s.bones, 0)
            write(s.segments, spans)
            write(s.ink.instances, shapes)
            write(s.ink.edges, edges)
            write(s.shadowPairs, shadows)
            // All three shader stages use the same frame constants.
            write(s.frame, frame)
            write(s.ends, ends)
            return buffer
        }
    }

    private struct Stats: Sendable {
        var free = [2, 1, 0]
        var failed = false
        var frames = 0
        var seconds = 0.0
        var overdue = 0
    }

    public var completedFrames: Int { stats.withLock { $0.frames } }
    public var gpuSeconds: Double { stats.withLock { $0.seconds } }
    public var failed: Bool { stats.withLock { $0.failed } }

    public init?(_ pipeline: MetalCatPipeline) {
        guard let queue = pipeline.device.makeCommandQueue() else { return nil }
        self.pipeline = pipeline
        self.queue = queue
    }

    public func releaseBuffers() {
        scratch = nil
        contours = nil
        for slot in inputs { slot.buffer = nil }
    }

    /// For offscreen tests and startup calibration only.
    func offscreen(_ target: MTLTexture, pose: CatPose, yaw: Double, ppu: Double, scale: Double,
                   options: CatRenderer.RenderOptions) -> Bool {
        guard let cmd = encode(target, slot: inputs[0], pose: pose, yaw: yaw, ppu: ppu,
                               scale: scale, options: options) else { return false }
        cmd.commit()
        cmd.waitUntilCompleted()
        return cmd.status == .completed
    }

    public func submit(_ target: MTLTexture, pose: CatPose, yaw: Double, ppu: Double, scale: Double,
                        options: CatRenderer.RenderOptions, completed: @escaping @Sendable () -> Void) -> Bool {
        guard let i = stats.withLock({ $0.failed ? nil : $0.free.popLast() }) else { return false }
        guard let cmd = encode(target, slot: inputs[i], pose: pose, yaw: yaw, ppu: ppu,
                               scale: scale, options: options) else {
            stats.withLock { $0.free.append(i); $0.failed = true }
            return false
        }
        cmd.addCompletedHandler { [stats] buffer in
            defer { completed() }
            let ok = buffer.status == .completed
            let time = buffer.gpuEndTime - buffer.gpuStartTime
            stats.withLock {
                $0.free.append(i)
                if !ok { $0.failed = true; return }
                $0.frames += 1
                $0.seconds += time
                $0.overdue = time > 1.0/60 ? $0.overdue+1 : 0
                if $0.overdue >= 3 { $0.failed = true }
            }
        }
        cmd.commit()
        return true
    }

    private func encode(_ target: MTLTexture, slot: Inputs, pose: CatPose, yaw: Double, ppu: Double,
                        scale: Double, options: CatRenderer.RenderOptions) -> MTLCommandBuffer? {
        let s = scene
        CatRenderer.prepare(s, width: target.width, height: target.height, pose: pose, yaw: yaw,
                            ppu: ppu, scale: scale, options: options)
        let w = s.gridWidth, h = s.gridHeight, n = w*h
        let area = s.maskWidth*s.maskHeight, shadow = s.shadowWidth*s.shadowHeight
        let deltas = 12*area + 16*shadow
        // MSL record sizes in bytes. Reserve two crossings per cell per plane.
        let capacity = 20*n
        let fields = s.segments.count*112
        let links = fields + 14*n*4
        let nodes = links + capacity*8
        let count = nodes + capacity*48
        let delta = count + 16
        let coverage = delta + deltas*4
        let size = coverage + (3*area + shadow)*4
        if (scratch?.length ?? 0) < size {
            scratch = pipeline.device.makeBuffer(length: size + size/4, options: .storageModePrivate)
        }
        if w > (contours?.width ?? 0) || h > (contours?.height ?? 0) {
            contours = ContourCommands(pipeline, width: max(w, contours?.width ?? 0),
                                       height: max(h, contours?.height ?? 0))
        }
        guard let scratch, let contours, let input = slot.upload(s, device: pipeline.device),
              let command = queue.makeCommandBuffer(),
              let encoder = command.makeComputeCommandEncoder() else { return nil }
        encoder.setBuffer(scratch, offset: 0, index: 0)
        encoder.setBuffer(scratch, offset: fields, index: 1)
        encoder.setBuffer(input, offset: slot.frame, index: 2)
        encoder.setBuffer(input, offset: slot.ends, index: 3)
        encoder.setBuffer(input, offset: 0, index: 4)
        encoder.setBuffer(input, offset: slot.spans, index: 5)
        encoder.setBuffer(scratch, offset: links, index: 7)
        encoder.setBuffer(scratch, offset: nodes, index: 8)
        encoder.setBuffer(scratch, offset: count, index: 9)
        encoder.setBuffer(scratch, offset: delta, index: 10)
        encoder.setBuffer(input, offset: slot.shadows, index: 11)
        encoder.setBuffer(scratch, offset: coverage, index: 12)
        func dispatch(_ pass: Pass, _ x: Int, _ y: Int = 1, _ z: Int = 1) {
            let state = pipeline.kernels[pass]!
            encoder.setComputePipelineState(state)
            let group = pass == .resolve ? MTLSize(width: x, height: 1, depth: 1)
                : (y == 1 ? MTLSize(width: 128, height: 1, depth: 1) : MTLSize(width: 16, height: 8, depth: 1))
            encoder.dispatchThreads(MTLSize(width: x, height: y, depth: z), threadsPerThreadgroup: group)
        }
        dispatch(.clearCoverage, deltas + 4)
        dispatch(.project, 24, s.segments.count)
        encoder.executeCommandsInBuffer(contours.buffer, range: 0..<ContourCommands.passes.count)
        // trace writes the group count after the active edge count. The CPU
        // never reads the counter or submits a second command buffer.
        for pass in [Pass.smoothNodes, .depths, .filterRims, .paintNodes] {
            encoder.setComputePipelineState(pipeline.kernels[pass]!)
            encoder.dispatchThreadgroups(indirectBuffer: scratch, indirectBufferOffset: count+4,
                                         threadsPerThreadgroup: .init(width: 128, height: 1, depth: 1))
        }
        if shadow > 0 { dispatch(.shadows, 12, s.shadowPairs.count, 8) }
        dispatch(.resolve, pipeline.kernels[.resolve]!.threadExecutionWidth, 3*s.maskHeight+s.shadowHeight)
        encoder.endEncoding()

        slot.pass.colorAttachments[0].texture = target
        let render = command.makeRenderCommandEncoder(descriptor: slot.pass)
        slot.pass.colorAttachments[0].texture = nil
        guard let render else { return nil }
        render.setRenderPipelineState(pipeline.render)
        render.setVertexBuffer(input, offset: slot.shapes, index: 0)
        render.setFragmentBuffer(input, offset: slot.edges, index: 1)
        render.setFragmentBuffer(scratch, offset: coverage, index: 12)
        render.setVertexBuffer(input, offset: slot.frame, index: 2)
        render.setFragmentBuffer(input, offset: slot.frame, index: 2)
        render.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4,
                              instanceCount: s.ink.instances.count / 3)
        render.endEncoding()
        return command
    }
}
