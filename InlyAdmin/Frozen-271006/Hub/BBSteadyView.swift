import MetalKit
import SwiftUI

/// One film per visit. A new visit mints another. No orbs.
struct BBSteadyView: View {
    var onClose: () -> Void
    @State private var seed = Float.random(in: 0.001..<1)

    var body: some View {
        BBSteadyMetal(seed: seed)
            .ignoresSafeArea()
            .background(.black)
            .onTapGesture(perform: onClose)
    }
}

private struct BBSteadyMetal: UIViewRepresentable {
    var seed: Float

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView()
        view.device = MTLCreateSystemDefaultDevice()
        view.colorPixelFormat = .bgra8Unorm
        view.clearColor = MTLClearColor(red: 0.02, green: 0, blue: 0, alpha: 1)
        view.framebufferOnly = true
        view.isPaused = false
        view.enableSetNeedsDisplay = false
        view.preferredFramesPerSecond = 60
        view.delegate = context.coordinator
        return view
    }

    func updateUIView(_ uiView: MTKView, context: Context) {
        context.coordinator.seed = seed
    }

    func makeCoordinator() -> BBSteadyRenderer { BBSteadyRenderer(seed: seed) }
}

private final class BBSteadyRenderer: NSObject, MTKViewDelegate {
    var seed: Float
    private let device: MTLDevice?
    private var queue: MTLCommandQueue?
    private var pipeline: MTLRenderPipelineState?
    private var clock = FixedStepClock(hz: 60)

    init(seed: Float) {
        self.seed = seed
        device = MTLCreateSystemDefaultDevice()
        super.init()
        guard let device else { return }
        queue = device.makeCommandQueue()
        guard let library = try? device.makeLibrary(source: bbSteadyMSL, options: nil),
              let vs = library.makeFunction(name: "bb_vs"),
              let fs = library.makeFunction(name: "bb_fs") else { return }
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = vs
        desc.fragmentFunction = fs
        desc.colorAttachments[0].pixelFormat = .bgra8Unorm
        pipeline = try? device.makeRenderPipelineState(descriptor: desc)
    }

    nonisolated func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    nonisolated func draw(in view: MTKView) {
        MainActor.assumeIsolated { self.frame(view) }
    }

    private func frame(_ view: MTKView) {
        guard let pipeline, let queue, let drawable = view.currentDrawable,
              let pass = view.currentRenderPassDescriptor,
              let cmd = queue.makeCommandBuffer(),
              let enc = cmd.makeRenderCommandEncoder(descriptor: pass) else { return }
        var res = SIMD2<Float>(Float(view.drawableSize.width), Float(view.drawableSize.height))
        // Fixed 1/60 s timestep, interpolated between steps for drawing.
        let tick = clock.advance()
        var time = Float(clock.renderTime(alpha: tick.alpha))
        var seed = seed
        enc.setRenderPipelineState(pipeline)
        enc.setFragmentBytes(&res, length: MemoryLayout<SIMD2<Float>>.stride, index: 0)
        enc.setFragmentBytes(&time, length: MemoryLayout<Float>.stride, index: 1)
        enc.setFragmentBytes(&seed, length: MemoryLayout<Float>.stride, index: 2)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        enc.endEncoding()
        cmd.present(drawable)
        cmd.commit()
    }
}

private let bbSteadyMSL = #"""
#include <metal_stdlib>
using namespace metal;

struct Out { float4 pos [[position]]; };

vertex Out bb_vs(uint id [[vertex_id]]) {
    float2 p = float2((id << 1) & 2, id & 2);
    Out o;
    o.pos = float4(p * 2.0 - 1.0, 0.0, 1.0);
    return o;
}

float bbHash(float2 p) {
    return fract(sin(dot(p, float2(127.1, 311.7))) * 43758.5453);
}

float bbNoise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    float2 u = f * f * (3.0 - 2.0 * f);
    return mix(mix(bbHash(i), bbHash(i + float2(1, 0)), u.x),
               mix(bbHash(i + float2(0, 1)), bbHash(i + float2(1, 1)), u.x), u.y);
}

fragment float4 bb_fs(Out in [[stage_in]],
                      constant float2 &res [[buffer(0)]],
                      constant float &time [[buffer(1)]],
                      constant float &seed [[buffer(2)]]) {
    float2 p = (in.pos.xy - 0.5 * res) / max(min(res.x, res.y), 1.0);
    float n = fract(sin(seed * 78.233) * 43758.5453);
    float sea = p.y + 0.06 + sin(p.x * 6.0 + time * (0.35 + n)) * 0.035;
    float burn = smoothstep(0.25, -0.45, p.y) * (0.35 + 0.65 * bbNoise(float2(p.x * 1.4 + time * 0.05, p.y)));
    float3 sky = float3(0.03, 0.008, 0.005) + float3(0.85, 0.09, 0.02) * burn;
    float3 wet = float3(0.012, 0.01, 0.01) + sky * 0.25;
    float3 storm = mix(sky, wet, smoothstep(0.03, -0.06, sea));
    float bands = 3.0 + floor(n * 6.0);
    float slat = smoothstep(0.05, 0.0, abs(fract(p.y * bands + time * 0.06) - 0.5) - 0.2);
    float3 room = float3(0.02, 0.006, 0.004) + float3(0.7, 0.06, 0.02) * slat;
    float edge = mix(-0.45, 0.45, n);
    float mask = n > 0.66 ? step(edge, p.y) : step(edge, p.x);
    if (n < 0.33) mask = step(n, fract(p.y * (2.0 + n * 8.0)));
    float3 col = mix(storm, room, mask);
    col = max(col, float3(0.015, 0.004, 0.003));
    return float4(col, 1.0);
}
"""#
