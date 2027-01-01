// Run from the repository root. Use the same copy of this script in both builds.
// swiftc -O -whole-module-optimization -swift-version 6 -parse-as-library Sources/CatCursorCore/*/*.swift scripts/benchmark-render.swift -o /tmp/cat-cpu
// Add -D BENCHMARK_METAL on a revision with the Metal renderer to test that path.
// The replay includes animation and rendering. It does not open a window or read input.
import CoreGraphics
import Foundation
#if BENCHMARK_METAL
import Metal
#endif

@main
struct RenderBenchmark {
    static func usage() -> rusage_info_v6 {
        var metrics = rusage_info_v6()
        let code = withUnsafeMutablePointer(to: &metrics) { ptr in
            ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(getpid(), RUSAGE_INFO_V6, $0)
            }
        }
        precondition(code == 0)
        return metrics
    }

    static func main() {
        var base = mach_timebase_info_data_t()
        mach_timebase_info(&base)
        let unit = Double(base.numer) / Double(base.denom) * 1e-9
        let center = CGPoint(x: 750, y: 450)
        let options = CatRenderer.RenderOptions(coat: .black, stickerOutlineScale: 1)
        #if BENCHMARK_METAL
        guard let pipeline = MetalCatPipeline.preferred(), let gpu = MetalCatRenderer(pipeline) else {
            print("Startup selected Core Graphics. No Metal measurement.")
            exit(3)
        }
        let textures = (0..<3).map { _ in pipeline.displayTexture(width: 520, height: 520)! }
        let available = textures.map { _ in DispatchSemaphore(value: 1) }
        #else
        let bounds = CGRect(x: 0, y: 0, width: 260, height: 260)
        let format = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        let context = CGContext(data: nil, width: 520, height: 520, bitsPerComponent: 8,
                                bytesPerRow: 520 * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: format)!
        context.scaleBy(x: 2, y: 2)
        #endif

        for frames in [120, 360] {
            let model = CatStateMachine(initialPosition: center, followMode: .companion,
                                        pixelsPerUnit: 46, cornerSeed: 37)
            #if BENCHMARK_METAL
            let submitted = gpu.completedFrames
            let gpuStart = gpu.gpuSeconds
            #endif
            let before = usage()
            let start = mach_absolute_time()
            for i in 0..<frames {
                autoreleasepool {
                    let t = Double(i) / 60
                    let point = CGPoint(x: center.x + 380 * sin(1.71 * t), y: center.y + 220 * sin(3.42 * t))
                    model.updatePointerTarget(point)
                    let frame = model.tick(dt: 1.0 / 60)
                    #if BENCHMARK_METAL
                    let slot = i % textures.count
                    let semaphore = available[slot]
                    semaphore.wait()
                    let accepted = gpu.submit(textures[slot], pose: frame.pose, yaw: frame.yaw, ppu: 46,
                                              scale: 2, options: options, completed: { semaphore.signal() })
                    precondition(accepted)
                    #else
                    context.clear(bounds)
                    CatRenderer.draw(in: context, rect: bounds, pose: frame.pose, yaw: frame.yaw,
                                     pixelsPerUnit: 46, options: options)
                    #endif
                }
                mach_wait_until(start + UInt64(Double(i + 1) / 60 / unit))
            }
            #if BENCHMARK_METAL
            for semaphore in available {
                semaphore.wait()
                semaphore.signal()
            }
            precondition(!gpu.failed && gpu.completedFrames - submitted == frames)
            #endif
            let duration = Double(mach_absolute_time() - start) * unit
            let after = usage()
            guard frames == 360 else { continue }
            let cpuTime = (after.ri_user_time - before.ri_user_time) + (after.ri_system_time - before.ri_system_time)
            let cpu = Double(cpuTime) * unit / duration * 100
            print(String(format: "%d updates, %.2f Hz, %.3f%% process CPU", frames, Double(frames) / duration, cpu))
            #if BENCHMARK_METAL
            print(String(format: "%.3f ms GPU time per frame", (gpu.gpuSeconds - gpuStart) * 1000 / Double(frames)))
            #endif
        }
    }
}
