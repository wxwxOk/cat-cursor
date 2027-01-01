import XCTest
import Metal
import QuartzCore
@testable import CatCursorCore

final class MetalRenderingTests: XCTestCase {
    private func pipeline() throws -> MetalCatPipeline {
        guard let device = MTLCreateSystemDefaultDevice(), device.hasUnifiedMemory,
              device.supportsFamily(.apple4) else { throw XCTSkip("This test needs an Apple GPU.") }
        return try XCTUnwrap(MetalCatPipeline(device: device))
    }

    func testNoGPUStillRenders() throws {
        XCTAssertNil(MetalCatPipeline(device: nil))
        let surface = CatRenderer.LiveSurface()
        for clip: CatClip in [.run, .meow, .lieDown, .jump] {
            surface.releaseBuffers()
            let image = surface.frame(size: .init(width: 260, height: 260),
                                      pose: CatAnimations.evaluate(clip: clip, progress: 0.5),
                                      yaw: 0, pixelsPerUnit: 46, scale: 2, options: .init())
            XCTAssertNotNil(image)
        }
    }

    private func bitmap(_ w: Int, _ h: Int, scale: Double = 1) throws -> CGContext {
        let format = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        let result = try XCTUnwrap(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                             bytesPerRow: w*4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                             bitmapInfo: format))
        result.scaleBy(x: scale, y: scale)
        return result
    }

    /// Count only pixels touched by either renderer so transparent margins cannot
    /// hide a missing cat. Alpha mass also catches a shifted or enlarged shadow.
    private func compare(_ cpu: CGContext, _ gpu: CGContext, label: String) throws {
        let a = try XCTUnwrap(cpu.data).assumingMemoryBound(to: UInt8.self)
        let b = try XCTUnwrap(gpu.data).assumingMemoryBound(to: UInt8.self)
        var difference = 0, count = 0, area = 0, delta = 0
        for j in stride(from: 0, to: cpu.width*cpu.height*4, by: 4) where a[j+3] | b[j+3] != 0 {
            count += 1
            area += Int(a[j+3])
            delta += Int(b[j+3])-Int(a[j+3])
            for k in 0..<4 { difference += abs(Int(a[j+k])-Int(b[j+k])) }
        }
        XCTAssertGreaterThan(area, 0, label)
        XCTAssertLessThan(Double(abs(delta))/Double(area), 0.025, label)
        XCTAssertLessThan(Double(difference)/Double(count*4), cpu.width < 220 ? 6 : 2, label)
    }

    func testMetalClipsAcrossSizesAndCoats() throws {
        let program = try pipeline()
        let gpu = try XCTUnwrap(MetalCatRenderer(program))
        for (side, ppu, density) in [(260, 46.0, 2), (195, 27.6, 1), (416, 73.6, 2)] {
            let w = side*density, scale = Double(density)
            let rect = CGRect(x: 0, y: 0, width: side, height: side)
            let target = try XCTUnwrap(program.target(width: w, height: w, shared: true))
            let reference = try bitmap(w, w, scale: scale), result = try bitmap(w, w)
            for (index, coat) in CatCoat.allCases.enumerated() {
                gpu.releaseBuffers()
                for (step, clip) in CatClip.allCases.enumerated() {
                    let i = index*CatClip.allCases.count+step
                    let pose = CatAnimations.evaluate(clip: clip, progress: 0.06+Double(i%5)*0.186)
                    let yaw = Double(i)*0.53
                    let options = CatRenderer.RenderOptions(coat: coat, showBones: i%17 == 1,
                                                            showShadow: i%13 != 2, stickerOutlineScale: Double(i%2))
                    reference.clear(rect)
                    CatRenderer.draw(in: reference, rect: rect, pose: pose, yaw: yaw,
                                     pixelsPerUnit: ppu, options: options)
                    XCTAssertTrue(gpu.offscreen(target, pose: pose, yaw: yaw, ppu: ppu, scale: scale, options: options))
                    target.getBytes(try XCTUnwrap(result.data), bytesPerRow: w*4,
                                    from: MTLRegionMake2D(0, 0, w, w), mipmapLevel: 0)
                    try compare(reference, result, label: "\(w) px, \(clip), \(coat)")
                }
            }
        }
    }

    func testSharedDisplayTexturesMatchOffscreenPixels() throws {
        let program = try pipeline()
        let live = try XCTUnwrap(MetalCatRenderer(program))
        let reference = try XCTUnwrap(MetalCatRenderer(program))
        XCTAssertNil(program.displayTexture(width: 0, height: 195))
        let size = 195
        let rect = MTLRegionMake2D(0, 0, size, size)
        let target = try XCTUnwrap(program.target(width: size, height: size, shared: true))
        let surfaces = try (0..<3).map { _ in try XCTUnwrap(program.displayTexture(width: size, height: size)) }
        let clips: [CatClip] = [.walk, .meow, .jump]
        let options = CatRenderer.RenderOptions(stickerOutlineScale: 1)
        let done = DispatchGroup()
        for (i, texture) in surfaces.enumerated() {
            XCTAssertNotNil(texture.iosurface)
            let pose = CatAnimations.evaluate(clip: clips[i], progress: 0.32)
            done.enter()
            guard live.submit(texture, pose: pose, yaw: Double(i), ppu: 32, scale: 1, options: options,
                              completed: { done.leave() }) else {
                done.leave()
                XCTFail("Metal rejected frame \(i)")
                return
            }
        }
        // The window can disappear before any of the three callbacks.
        live.releaseBuffers()
        guard done.wait(timeout: .now() + 5) == .success else {
            XCTFail("Timed out waiting for the three shared textures")
            return
        }
        XCTAssertFalse(live.failed)
        XCTAssertEqual(live.completedFrames, 3)
        func pixels(_ image: MTLTexture) -> Data {
            var data = Data(count: size * size * 4)
            data.withUnsafeMutableBytes { bytes in
                image.getBytes(bytes.baseAddress!, bytesPerRow: size * 4, from: rect, mipmapLevel: 0)
            }
            return data
        }
        for (i, texture) in surfaces.enumerated() {
            let pose = CatAnimations.evaluate(clip: clips[i], progress: 0.32)
            XCTAssertTrue(reference.offscreen(target, pose: pose, yaw: Double(i), ppu: 32, scale: 1, options: options))
            XCTAssertEqual(pixels(texture), pixels(target))
        }
    }

    func testContourCommandsSurviveChangingGridSizes() throws {
        let program = try pipeline()
        let reused = try XCTUnwrap(MetalCatRenderer(program))
        let fresh = try XCTUnwrap(MetalCatRenderer(program))
        // Keep the largest grid on one renderer. Rebuild it on the other, so
        // incorrect indexing into a larger command grid changes the pixels.
        let cases: [(CatClip, Int, Double, Double, Double)] = [
            (.run, 832, 73.6, 2, 1.56), (.lieDown, 195, 27.6, 1, 0.02),
            (.meow, 520, 46, 2, -1.23), (.jump, 260, 46, 1, 3.1),
            (.walk, 520, 46, 2, 0.67), (.run, 832, 73.6, 2, -1.56)
        ]
        for (index, item) in cases.enumerated() {
            let (clip, size, ppu, scale, yaw) = item
            let target = try XCTUnwrap(program.displayTexture(width: size, height: size))
            let pose = CatAnimations.evaluate(clip: clip, progress: Double(index + 1) / 8)
            let options = CatRenderer.RenderOptions(showShadow: index != 2, stickerOutlineScale: Double(index % 2))
            func frame(_ gpu: MetalCatRenderer) throws -> Data {
                XCTAssertTrue(gpu.offscreen(target, pose: pose, yaw: yaw, ppu: ppu, scale: scale, options: options))
                let region = MTLRegionMake2D(0, 0, size, size)
                var data = Data(count: size * size * 4)
                data.withUnsafeMutableBytes {
                    target.getBytes($0.baseAddress!, bytesPerRow: size * 4, from: region, mipmapLevel: 0)
                }
                return data
            }
            fresh.releaseBuffers()
            let actual = try frame(reused)
            let expected = try frame(fresh)
            XCTAssertEqual(actual, expected, "\(clip) at \(size) pixels")
        }
    }

}
