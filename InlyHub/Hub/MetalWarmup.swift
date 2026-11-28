// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).

import Foundation
import Metal
import os
import QuartzCore

/// Compiles the field and Bloodbook pipelines off the main thread during the splash,
/// so the first hub / intro field frame does not hitch on shader compile.
/// Cache access is serialized by an unfair lock. The Bloodbook shader itself is unchanged.
nonisolated enum MetalWarmup {
    struct Warm {
        let device: MTLDevice
        let queue: MTLCommandQueue
        let pipeline: MTLRenderPipelineState
    }

    /// Metal types are not Sendable in the SDK; the lock serializes every read and write.
    private struct Cache: @unchecked Sendable {
        var started = false
        var field: Warm?
        var bloodbook: Warm?
    }

    private static let box = OSAllocatedUnfairLock(initialState: Cache())

    static func prewarm() {
        let already = box.withLock { state -> Bool in
            let already = state.started
            state.started = true
            return already
        }
        guard !already else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            let t0 = CACurrentMediaTime()
            #if !INLY_ADMIN
            _ = fieldPipeline()   // intro field: the Inly Admin build has no intro field, so it skips this compile
            #endif
            _ = bloodbookPipeline()
            let ms = (CACurrentMediaTime() - t0) * 1000
            LaunchClock.mark(String(format: "metal prewarm done %.0f", ms))
        }
        #if !INLY_ADMIN
        // Public Bloodbook sky: start its off-main compile and noise bake during the splash, so opening
        // the feed adopts a ready pipeline instead of waiting (cold compile is seconds in the simulator).
        #if DEBUG
        // Launch A/B only: `-inlyBBNoPrewarm YES` leaves the sky to warm when the feed opens.
        let skip = UserDefaults.standard.bool(forKey: "inlyBBNoPrewarm")
        #else
        let skip = false
        #endif
        if !skip {
            Task { @MainActor in
                await BBSIGPU.warm()
                LaunchClock.mark("bbsi sky ready")
            }
        }
        #endif
    }

    static func fieldPipeline() -> Warm? {
        if let existing = box.withLock({ $0.field }) { return existing }
        let made = compile(resource: "FieldShaders", vertex: "field_vertex", fragment: "field_fragment")
        return box.withLock { state in
            if state.field == nil { state.field = made }
            return state.field
        }
    }

    static func bloodbookPipeline() -> Warm? {
        if let existing = box.withLock({ $0.bloodbook }) { return existing }
        let made = compile(resource: "BloodbookShaders", vertex: "bloodbook_vertex", fragment: "bloodbook_fragment")
        return box.withLock { state in
            if state.bloodbook == nil { state.bloodbook = made }
            return state.bloodbook
        }
    }

    private static func compile(resource: String, vertex: String, fragment: String) -> Warm? {
        guard let device = MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue() else { return nil }
        let url = Bundle.main.url(forResource: resource, withExtension: "metal.txt")
            ?? Bundle.main.url(forResource: resource, withExtension: "txt")
        guard let url, let source = try? String(contentsOf: url, encoding: .utf8) else {
            #if DEBUG
            print("Inly: missing shader resource \(resource)")
            #endif
            return nil
        }
        do {
            let library = try device.makeLibrary(source: source, options: nil)
            guard let vs = library.makeFunction(name: vertex),
                  let fs = library.makeFunction(name: fragment) else {
                #if DEBUG
                print("Inly: shader functions missing \(resource)")
                #endif
                return nil
            }
            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = vs
            desc.fragmentFunction = fs
            desc.colorAttachments[0].pixelFormat = .bgra8Unorm
            desc.colorAttachments[0].isBlendingEnabled = false
            let pipeline = try device.makeRenderPipelineState(descriptor: desc)
            return Warm(device: device, queue: queue, pipeline: pipeline)
        } catch {
            #if DEBUG
            print("Inly: shader compile failed \(resource): \(error)")
            #endif
            return nil
        }
    }
}
