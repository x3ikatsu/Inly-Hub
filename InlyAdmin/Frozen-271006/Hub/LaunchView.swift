import MetalKit
import QuartzCore
import SwiftUI

/// First screen. The two strokes are a gravitational mass. Plasma is a
/// divergence-free fluid born on that mass. The specks are Kepler orbits.
struct LaunchView: View {
    var onEnter: () -> Void
    @State private var armed = false

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            LaunchMetalView()
                .ignoresSafeArea()
            Button(armed ? "Continue" : "Enter") {
                if armed { onEnter() } else { armed = true }
            }
            .buttonStyle(.plain)
            .font(.system(size: 17, weight: .regular))
            .foregroundStyle(.white.opacity(0.78))
            .padding(.leading, 28)
            .padding(.bottom, 28)
        }
        .background(.black)
    }
}

#Preview("Launch") {
    LaunchView(onEnter: {})
        .preferredColorScheme(.dark)
}

private struct LaunchMetalView: UIViewRepresentable {
    func makeUIView(context: Context) -> MTKView {
        let view = MTKView()
        view.device = MTLCreateSystemDefaultDevice()
        view.colorPixelFormat = .bgra8Unorm
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        view.framebufferOnly = true
        view.isPaused = false
        view.enableSetNeedsDisplay = false
        view.preferredFramesPerSecond = 60
        view.delegate = context.coordinator
        return view
    }

    func updateUIView(_ uiView: MTKView, context: Context) {}

    func makeCoordinator() -> LaunchRenderer { LaunchRenderer() }
}

private final class LaunchRenderer: NSObject, MTKViewDelegate {
    private let device: MTLDevice?
    private var queue: MTLCommandQueue?
    private var library: MTLLibrary?
    private var pipelines: [String: MTLComputePipelineState] = [:]
    private var display: MTLRenderPipelineState?
    private var state: [MTLTexture] = []
    private var pressure: [MTLTexture] = []
    private var fresh = true
    private var read = 0
    private var size = SIMD2<UInt32>(0, 0)
    private var clock = FixedStepClock(hz: 60)
    private var prevPacked: [SIMD4<Float>] = []
    private var currPacked: [SIMD4<Float>] = []
    private var bodies: [Body] = []
    private var flights: [Flight] = []
    private var lastPlane: [SIMD2<Float>] = []
    private var hasPlane = false
    private var lastTime: Float = 0
    private let mu: Float = 0.42

    override init() {
        device = MTLCreateSystemDefaultDevice()
        super.init()
        guard let device else { return }
        queue = device.makeCommandQueue()
        do {
            library = try device.makeLibrary(source: launchMSL, options: nil)
        } catch {
            library = nil
            return
        }
        buildPipelines()
        bodies = Body.field(seed: UInt64.random(in: 1...999_999))
        flights = Array(repeating: Flight(), count: bodies.count)
        lastPlane = Array(repeating: .zero, count: bodies.count)
    }

    nonisolated func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        MainActor.assumeIsolated { self.resize(size) }
    }

    nonisolated func draw(in view: MTKView) {
        MainActor.assumeIsolated { self.frame(view) }
    }

    private func buildPipelines() {
        guard let device, let library else { return }
        for name in ["clear4", "clear1", "advect", "force", "jacobi", "project", "density"] {
            guard let fn = library.makeFunction(name: name) else { continue }
            pipelines[name] = try? device.makeComputePipelineState(function: fn)
        }
        guard let vs = library.makeFunction(name: "launch_vs"),
              let fs = library.makeFunction(name: "launch_fs") else { return }
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = vs
        desc.fragmentFunction = fs
        desc.colorAttachments[0].pixelFormat = .bgra8Unorm
        display = try? device.makeRenderPipelineState(descriptor: desc)
    }

    private func resize(_ size: CGSize) {
        guard let device, size.width > 8, size.height > 8 else { return }
        let w = max(160, Int(size.width) / 2)
        let h = max(160, Int(size.height) / 2)
        if self.size.x == UInt32(w), self.size.y == UInt32(h) { return }
        self.size = SIMD2(UInt32(w), UInt32(h))
        func tex(_ format: MTLPixelFormat) -> MTLTexture? {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: w, height: h, mipmapped: false)
            d.usage = [.shaderRead, .shaderWrite]
            d.storageMode = .private
            return device.makeTexture(descriptor: d)
        }
        guard let a = tex(.rgba16Float), let b = tex(.rgba16Float),
              let p0 = tex(.rgba16Float), let p1 = tex(.rgba16Float) else { return }
        state = [a, b]
        pressure = [p0, p1]
        read = 0
        fresh = true
    }

    private func frame(_ view: MTKView) {
        guard let drawable = view.currentDrawable,
              let pass = view.currentRenderPassDescriptor,
              let queue, let cmd = queue.makeCommandBuffer(),
              pipelines["advect"] != nil, let display else { return }
        let drawableSize = view.drawableSize
        if size.x == 0 { resize(drawableSize) }
        guard state.count == 2, pressure.count == 2 else { return }

        // Fixed timestep: the fluid and the orbs advance in exact 1/60 s steps
        // regardless of frame timing; drawing interpolates between steps.
        let tick = clock.advance()
        let stepDt = Float(clock.step)
        var sim = SimGPU(size: size, dt: stepDt, time: Float(clock.simTime), mu: mu)
        func dispatch(_ name: String, _ input: MTLTexture, _ output: MTLTexture, _ extra: MTLTexture?) {
            guard let pipe = pipelines[name], let enc = cmd.makeComputeCommandEncoder() else { return }
            enc.setComputePipelineState(pipe)
            if name.hasPrefix("clear") {
                enc.setTexture(output, index: 1)
            } else {
                enc.setTexture(input, index: 0)
                enc.setTexture(output, index: 1)
                if let extra { enc.setTexture(extra, index: 2) }
            }
            enc.setBytes(&sim, length: MemoryLayout<SimGPU>.stride, index: 0)
            let w = pipe.threadExecutionWidth
            let h = max(1, pipe.maxTotalThreadsPerThreadgroup / w)
            let tg = MTLSize(width: w, height: h, depth: 1)
            let grid = MTLSize(width: Int(size.x), height: Int(size.y), depth: 1)
            enc.dispatchThreads(grid, threadsPerThreadgroup: tg)
            enc.endEncoding()
        }

        if fresh {
            dispatch("clear4", state[0], state[0], nil)
            dispatch("clear4", state[1], state[1], nil)
            dispatch("clear1", pressure[0], pressure[0], nil)
            dispatch("clear1", pressure[1], pressure[1], nil)
            fresh = false
        }

        for k in 0..<tick.steps {
            let stepTime = Float(clock.time(ofStep: k, of: tick.steps))
            sim.time = stepTime
            dispatch("advect", state[read], state[1 - read], nil)
            read = 1 - read
            dispatch("force", state[read], state[1 - read], nil)
            read = 1 - read
            var pRead = 0
            for _ in 0..<3 {
                dispatch("jacobi", state[read], pressure[1 - pRead], pressure[pRead])
                pRead = 1 - pRead
            }
            dispatch("project", state[read], state[1 - read], pressure[pRead])
            read = 1 - read
            dispatch("density", state[read], state[1 - read], nil)
            read = 1 - read

            prevPacked = currPacked
            currPacked = packBodies(time: stepTime, screen: drawableSize, dt: stepDt)
        }
        let alpha = tick.alpha
        var time = Float(clock.renderTime(alpha: alpha))

        var draw = DrawGPU(
            size: SIMD2(Float(drawableSize.width), Float(drawableSize.height)),
            time: time,
            count: 0
        )
        var packed = interpolated(alpha: alpha)
        draw.count = UInt32(packed.count)
        guard let enc = cmd.makeRenderCommandEncoder(descriptor: pass) else { return }
        enc.setRenderPipelineState(display)
        enc.setFragmentTexture(state[read], index: 0)
        enc.setFragmentBytes(&draw, length: MemoryLayout<DrawGPU>.stride, index: 0)
        packed.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            enc.setFragmentBytes(base, length: raw.count, index: 1)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
        enc.endEncoding()
        cmd.present(drawable)
        cmd.commit()
    }

    /// Orb/disc positions blended between the last two fixed steps.
    private func interpolated(alpha: Float) -> [SIMD4<Float>] {
        guard prevPacked.count == currPacked.count else { return currPacked }
        return zip(prevPacked, currPacked).map { a, b in a + (b - a) * alpha }
    }

    private func packBodies(time: Float, screen: CGSize, dt fixedDt: Float) -> [SIMD4<Float>] {
        if flights.count != bodies.count {
            flights = Array(repeating: Flight(), count: bodies.count)
            lastPlane = Array(repeating: .zero, count: bodies.count)
            hasPlane = false
        }
        let dt = fixedDt
        let planes = bodies.map { $0.plane(at: time) }
        for i in bodies.indices where bodies[i].moonA > 0 {
            let hill = bodies[i].a * pow(bodies[i].mass / (3 * Body.logoMass), 1.0 / 3.0)
            if !flights[i].live {
                for j in bodies.indices where j != i {
                    let rel = abs(bodies[i].mass - bodies[j].mass) / max(bodies[i].mass, bodies[j].mass)
                    if rel > 0.45 { continue }
                    if simd_length(planes[i] - planes[j]) > max(hill * 2.6, 0.03) { continue }
                    let parentV = hasPlane ? (planes[i] - lastPlane[i]) / dt : SIMD2<Float>(0, 0)
                    var away = planes[i] - planes[j]
                    let al = simd_length(away)
                    away = al > 1e-4 ? away / al : SIMD2<Float>(1, 0)
                    let nm = sqrt(bodies[i].mass / max(pow(bodies[i].moonA, 3), 1e-8))
                    let ang = bodies[i].moonMean + nm * time
                    let moon = SIMD2<Float>(cos(ang) * bodies[i].moonA, sin(ang) * bodies[i].moonA * 0.8)
                    flights[i].live = true
                    flights[i].pos = planes[i] + moon
                    flights[i].vel = parentV + away * (0.05 + hill)
                    break
                }
            } else {
                let r = max(simd_length(flights[i].pos), 0.05)
                flights[i].vel += -Body.logoMass * flights[i].pos / (r * r * r) * dt
                flights[i].pos += flights[i].vel * dt
            }
        }
        lastPlane = planes
        hasPlane = true
        lastTime = time
        var packed: [SIMD4<Float>] = []
        for i in bodies.indices {
            packed.append(bodies[i].disc(time: time, screen: screen))
            if let moon = bodies[i].moonDisc(time: time, screen: screen, flight: flights[i]) {
                packed.append(moon)
            }
        }
        return packed
    }
}

private struct SimGPU {
    var size: SIMD2<UInt32>
    var dt: Float
    var time: Float
    var mu: Float
}

private struct DrawGPU {
    var size: SIMD2<Float>
    var time: Float
    var count: UInt32
    var pad: UInt32 = 0
}

private struct Flight {
    var live = false
    var pos = SIMD2<Float>(0, 0)
    var vel = SIMD2<Float>(0, 0)
}

private struct Body {
    var a: Float
    var e: Float
    var omega: Float
    var mean0: Float
    var mass: Float
    var radius: Float
    var tilt: Float
    var moonA: Float
    var moonMean: Float
    var dir: Float

    static let logoMass: Float = 0.008

    static func field(seed: UInt64) -> [Body] {
        var rng = Seed(seed)
        let count = 4 + Int(rng.next() * 9)
        return (0..<count).map { i in
            let grav = 0.00015 + pow(rng.next(), 0.8) * 0.00145
            let radius = pow(rng.next(), 0.65)
            return Body(
                a: 0.1 + pow(rng.next(), 0.7) * 0.46,
                e: pow(rng.next(), 0.45) * 0.72,
                omega: rng.next() * 2 * .pi,
                mean0: rng.next() * 2 * .pi,
                mass: grav,
                radius: radius,
                tilt: 0.08 + rng.next() * 1.35,
                moonA: rng.next() < 0.36 ? 0.012 + rng.next() * 0.028 : 0,
                moonMean: rng.next() * 2 * .pi + Float(i),
                dir: rng.next() < 0.5 ? -1 : 1
            )
        }
    }

    func pose(at time: Float) -> (offset: SIMD2<Float>, depth: Float) {
        let alt = 0.035 + a * 0.09
        let n = sqrt(Self.logoMass / (alt * alt * alt)) * dir * 0.2
        let along = 0.14 + (mean0 / (2 * Float.pi)) * 0.72
        let vertical = omega < .pi
        let slash = SIMD2<Float>(cos(0.733), sin(0.733))
        let dir: SIMD2<Float> = vertical ? SIMD2(0, 1) : slash
        var tx: Float = 1e6
        var ty: Float = 1e6
        if abs(dir.x) > 0.0001 { tx = (dir.x > 0 ? 0.5 : -0.5) / dir.x }
        if abs(dir.y) > 0.0001 { ty = (dir.y > 0 ? 0.5 : -0.5) / dir.y }
        let reach = min(tx, ty) * 1.04
        let a0 = SIMD2<Float>(0.5, 0.5) - dir * reach
        let b0 = SIMD2<Float>(0.5, 0.5) + dir * reach
        let on = a0 + (b0 - a0) * along
        let tang = simd_normalize(b0 - a0)
        let norm = SIMD2<Float>(-tang.y, tang.x)
        let ang = mean0 + n * time
        let depth = sin(ang) * alt
        return (on + norm * cos(ang) * alt, depth)
    }

    func plane(at time: Float) -> SIMD2<Float> {
        pose(at: time).offset
    }

    func disc(time: Float, screen: CGSize) -> SIMD4<Float> {
        let span = SIMD2<Float>(Float(screen.width), Float(screen.height))
        let body = pose(at: time)
        let persp = 1.15 / max(0.35, 1.15 + body.depth)
        let center = span * 0.5
        let p = center + (body.offset * span - center) * persp
        let rad = (4 + radius * 20) * persp
        return SIMD4(p.x, p.y, rad, body.depth)
    }

    func moonDisc(time: Float, screen: CGSize, flight: Flight) -> SIMD4<Float>? {
        guard moonA > 0 else { return nil }
        let span = SIMD2<Float>(Float(screen.width), Float(screen.height))
        let center = span * 0.5
        if flight.live {
            let p = center + (flight.pos - SIMD2<Float>(0.5, 0.5)) * span
            return SIMD4(p.x, p.y, 2 + radius * 5, 0.0)
        }
        let body = pose(at: time)
        let persp = 1.15 / max(0.35, 1.15 + body.depth)
        let nm = sqrt(mass / max(pow(moonA, 3), 1e-8))
        let ang = moonMean + nm * time
        let local = moonOnPlane(angle: ang, radius: moonA, node: moonMean)
        let p = center + ((body.offset + SIMD2<Float>(local.x, local.y)) * span - center) * persp
        return SIMD4(p.x, p.y, (2 + radius * 5) * persp, body.depth + local.z)
    }

    private func kepler(mean: Float) -> SIMD2<Float> {
        var E = mean
        for _ in 0..<6 {
            let f = E - e * sin(E) - mean
            let d = 1 - e * cos(E)
            E -= f / d
        }
        let x = a * (cos(E) - e)
        let y = a * sqrt(1 - e * e) * sin(E)
        let c = cos(omega)
        let s = sin(omega)
        return SIMD2(x * c - y * s, x * s + y * c)
    }

    private func moonOnPlane(angle: Float, radius: Float, node: Float) -> SIMD3<Float> {
        let inc = 0.45 + abs(node.truncatingRemainder(dividingBy: 1)) * 0.6
        let ca = cos(angle)
        let sa = sin(angle)
        let cn = cos(node)
        let sn = sin(node)
        return SIMD3(
            (ca * cn - sa * cos(inc) * sn) * radius,
            (ca * sn + sa * cos(inc) * cn) * radius,
            sa * sin(inc) * radius
        )
    }

    private func keplerMoon(mean: Float) -> SIMD2<Float> {
        let p = moonOnPlane(angle: mean, radius: moonA, node: moonMean)
        return SIMD2(p.x, p.y)
    }
}

private struct Seed {
    var state: UInt64
    init(_ seed: UInt64) { state = seed }
    mutating func next() -> Float {
        state = state &* 6364136223846793005 &+ 1
        return Float((state >> 33) % 10_000) / 10_000
    }
}

private let launchMSL = #"""
#include <metal_stdlib>
using namespace metal;

struct Sim {
    uint2 size;
    float dt;
    float time;
    float mu;
};

struct Draw {
    float2 size;
    float time;
    uint count;
    uint pad;
};

constexpr sampler smp(coord::normalized, filter::linear, address::clamp_to_edge);

float hash21(float2 p) {
    return fract(sin(dot(p, float2(127.1, 311.7))) * 43758.5453);
}

float noise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    float2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
    float a = hash21(i);
    float b = hash21(i + float2(1, 0));
    float c = hash21(i + float2(0, 1));
    float d = hash21(i + float2(1, 1));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float2 closest(float2 p, float2 a, float2 b) {
    float2 ba = b - a;
    float h = saturate(dot(p - a, ba) / max(dot(ba, ba), 1e-4));
    return a + ba * h;
}

float toEdge(float2 c, float2 dir, float2 res) {
    float tx = 1e6;
    float ty = 1e6;
    if (abs(dir.x) > 0.0001) tx = (dir.x > 0.0 ? res.x - c.x : -c.x) / dir.x;
    if (abs(dir.y) > 0.0001) ty = (dir.y > 0.0 ? res.y - c.y : -c.y) / dir.y;
    return min(tx, ty) * 1.04;
}

void mark(float2 p, float2 res, thread float &dist, thread float2 &away) {
    float2 c = res * 0.5;
    float2 up = float2(0.0, 1.0);
    float2 slash = float2(cos(0.733), sin(0.733));
    float upReach = toEdge(c, up, res);
    float slashReach = toEdge(c, slash, res);
    float2 gV = p - closest(p, c - up * upReach, c + up * upReach);
    float2 gD = p - closest(p, c - slash * slashReach, c + slash * slashReach);
    float dV = length(gV);
    float dD = length(gD);
    float k = max(10.0, min(res.x, res.y) * 0.02);
    float h = saturate(0.5 + 0.5 * (dD - dV) / k);
    dist = mix(dD, dV, h) - k * h * (1.0 - h);
    float wV = exp(-dV * 0.08);
    float wD = exp(-dD * 0.08);
    away = gV / max(dV, 0.5) * wV + gD / max(dD, 0.5) * wD;
    float al = length(away);
    away = al > 1e-3 ? away / al : float2(0, 1);
}

kernel void clear4(texture2d<float, access::write> outTex [[texture(1)]],
                   uint2 gid [[thread_position_in_grid]]) {
    if (gid.x >= outTex.get_width() || gid.y >= outTex.get_height()) return;
    outTex.write(float4(0, 0, 0, 0), gid);
}

kernel void clear1(texture2d<float, access::write> outTex [[texture(1)]],
                   uint2 gid [[thread_position_in_grid]]) {
    if (gid.x >= outTex.get_width() || gid.y >= outTex.get_height()) return;
    outTex.write(float4(0, 0, 0, 0), gid);
}

kernel void advect(texture2d<float, access::sample> inTex [[texture(0)]],
                   texture2d<float, access::write> outTex [[texture(1)]],
                   constant Sim &u [[buffer(0)]],
                   uint2 gid [[thread_position_in_grid]]) {
    if (gid.x >= u.size.x || gid.y >= u.size.y) return;
    float2 n = 1.0 / float2(u.size);
    float2 uv = (float2(gid) + 0.5) * n;
    float4 s = inTex.sample(smp, uv);
    bool edge = gid.x < 1 || gid.y < 1 || gid.x + 1 >= u.size.x || gid.y + 1 >= u.size.y;
    float2 prev = clamp(uv - s.xy * u.dt * n, n, 1.0 - n);
    float2 vel = edge ? float2(0) : inTex.sample(smp, prev).xy;
    outTex.write(float4(vel, s.z, s.w), gid);
}

kernel void force(texture2d<float, access::sample> inTex [[texture(0)]],
                  texture2d<float, access::write> outTex [[texture(1)]],
                  constant Sim &u [[buffer(0)]],
                  uint2 gid [[thread_position_in_grid]]) {
    if (gid.x >= u.size.x || gid.y >= u.size.y) return;
    float2 n = 1.0 / float2(u.size);
    float2 uv = (float2(gid) + 0.5) * n;
    float4 s = inTex.sample(smp, uv);
    float2 vL = inTex.sample(smp, uv + float2(-n.x, 0)).xy;
    float2 vR = inTex.sample(smp, uv + float2( n.x, 0)).xy;
    float2 vB = inTex.sample(smp, uv + float2(0, -n.y)).xy;
    float2 vT = inTex.sample(smp, uv + float2(0,  n.y)).xy;
    float2 v = mix(s.xy, (vL + vR + vB + vT) * 0.25, 0.16);
    float curl = (vR.y - vL.y - vT.x + vB.x) * 0.5;
    float2 eta = float2(length(vR) - length(vL), length(vT) - length(vB));
    float el = length(eta);
    float2 dir = el > 1e-3 ? eta / el : float2(0);
    v += float2(dir.y, -dir.x) * curl * 7.0;
    float dist;
    float2 away;
    mark(float2(gid), float2(u.size), dist, away);
    float2 tang = float2(-away.y, away.x);
    float lift = exp(-dist * dist / 280.0);
    float fall = smoothstep(3.0, 26.0, dist) * exp(-dist * dist / 7000.0);
    float wob = noise(float2(gid) * 0.05 + float2(u.time * 0.06, 1.7));
    v += away * lift * 28.0;
    v += tang * (wob - 0.5) * lift * 110.0;
    float gust = noise(float2(u.time * 0.17, 2.0));
    v += float2(gust - 0.5, noise(float2(1.4, u.time * 0.13)) - 0.5) * 36.0;
    v -= away * (u.mu * 80.0) * fall * (0.35 + s.z + s.w);
    float sp = length(v);
    v *= min(sp, 220.0) / max(sp, 1e-4);
    bool edge = gid.x < 1 || gid.y < 1 || gid.x + 1 >= u.size.x || gid.y + 1 >= u.size.y;
    outTex.write(float4(edge ? float2(0) : v, s.z, s.w), gid);
}

kernel void jacobi(texture2d<float, access::sample> velTex [[texture(0)]],
                   texture2d<float, access::write> outP [[texture(1)]],
                   texture2d<float, access::sample> inP [[texture(2)]],
                   constant Sim &u [[buffer(0)]],
                   uint2 gid [[thread_position_in_grid]]) {
    if (gid.x >= u.size.x || gid.y >= u.size.y) return;
    float2 n = 1.0 / float2(u.size);
    float2 uv = (float2(gid) + 0.5) * n;
    float pL = inP.sample(smp, uv + float2(-n.x, 0)).x;
    float pR = inP.sample(smp, uv + float2( n.x, 0)).x;
    float pB = inP.sample(smp, uv + float2(0, -n.y)).x;
    float pT = inP.sample(smp, uv + float2(0,  n.y)).x;
    float2 vL = velTex.sample(smp, uv + float2(-n.x, 0)).xy;
    float2 vR = velTex.sample(smp, uv + float2( n.x, 0)).xy;
    float2 vB = velTex.sample(smp, uv + float2(0, -n.y)).xy;
    float2 vT = velTex.sample(smp, uv + float2(0,  n.y)).xy;
    float div = (vR.x - vL.x + vT.y - vB.y) * 0.5;
    bool edge = gid.x < 1 || gid.y < 1 || gid.x + 1 >= u.size.x || gid.y + 1 >= u.size.y;
    float pr = edge ? 0.0 : (pL + pR + pB + pT - div) * 0.25;
    outP.write(float4(pr, 0, 0, 0), gid);
}

kernel void project(texture2d<float, access::sample> velTex [[texture(0)]],
                    texture2d<float, access::write> outTex [[texture(1)]],
                    texture2d<float, access::sample> inP [[texture(2)]],
                    constant Sim &u [[buffer(0)]],
                    uint2 gid [[thread_position_in_grid]]) {
    if (gid.x >= u.size.x || gid.y >= u.size.y) return;
    float2 n = 1.0 / float2(u.size);
    float2 uv = (float2(gid) + 0.5) * n;
    float4 s = velTex.sample(smp, uv);
    float pL = inP.sample(smp, uv + float2(-n.x, 0)).x;
    float pR = inP.sample(smp, uv + float2( n.x, 0)).x;
    float pB = inP.sample(smp, uv + float2(0, -n.y)).x;
    float pT = inP.sample(smp, uv + float2(0,  n.y)).x;
    float2 grad = float2(pR - pL, pT - pB) * 0.5;
    bool edge = gid.x < 1 || gid.y < 1 || gid.x + 1 >= u.size.x || gid.y + 1 >= u.size.y;
    outTex.write(float4(edge ? float2(0) : s.xy - grad, s.z, s.w), gid);
}

kernel void density(texture2d<float, access::sample> inTex [[texture(0)]],
                    texture2d<float, access::write> outTex [[texture(1)]],
                    constant Sim &u [[buffer(0)]],
                    uint2 gid [[thread_position_in_grid]]) {
    if (gid.x >= u.size.x || gid.y >= u.size.y) return;
    float2 n = 1.0 / float2(u.size);
    float2 uv = (float2(gid) + 0.5) * n;
    float4 s = inTex.sample(smp, uv);
    float2 prev = clamp(uv - s.xy * u.dt * n, n, 1.0 - n);
    float4 carried = inTex.sample(smp, prev);
    float dist;
    float2 away;
    mark(float2(gid), float2(u.size), dist, away);
    float born = exp(-dist * dist / 6.0);
    float pulse = 0.5 + 0.5 * sin(u.time * 1.7);
    float rho = clamp(carried.z * 0.994 + born * (0.05 + 0.04 * pulse), 0.0, 1.0);
    bool edge = gid.x < 1 || gid.y < 1 || gid.x + 1 >= u.size.x || gid.y + 1 >= u.size.y;
    outTex.write(float4(s.xy, edge ? 0.0 : rho, 0.0), gid);
}

struct VSOut {
    float4 position [[position]];
};

vertex VSOut launch_vs(uint vid [[vertex_id]]) {
    float2 p[3] = { float2(-1, -1), float2(3, -1), float2(-1, 3) };
    VSOut o;
    o.position = float4(p[vid], 0, 1);
    return o;
}

void sphere(float2 p, float2 at, float2 sun, float rad, float depth, float audio, float markDist, thread float3 &col) {
    float2 q = p - at;
    float d = length(q);
    if (d > rad * 2.4) return;
    float aa = max(fwidth(d), 0.45);
    float cover = 1.0 - smoothstep(rad - aa, rad + aa, d);
    float light = exp(-pow(markDist / 36.0, 1.45));
    float sink = smoothstep(-0.015, 0.06, depth);
    float seen = 1.0 - sink * smoothstep(0.02, 0.65, light);
    cover *= seen;
    float mu = saturate(sqrt(max(rad * rad - d * d, 0.0)) / max(rad, 0.001));
    float3 N = normalize(float3(q, mu * rad));
    float2 size = sun * 2.0;
    float ref = min(size.x, size.y) * 0.22;
    float3 lamps = float3(0.0);
    for (int k = 0; k < 8; k++) {
        float2 c = size * 0.5;
        float2 up = float2(0.0, 1.0);
        float2 slash = float2(cos(0.733), sin(0.733));
        float t = (float(k % 4) + 0.5) / 4.0;
        float2 a = c + (k < 4 ? -up * toEdge(c, up, size) : -slash * toEdge(c, slash, size));
        float2 b = c + (k < 4 ? up * toEdge(c, up, size) : slash * toEdge(c, slash, size));
        float2 lamp = mix(a, b, t);
        float2 to = lamp - at;
        float distL = max(length(to), 1.0);
        float fall = clamp((ref * ref) / (distL * distL), 0.0, 0.4);
        float3 L = normalize(float3(to, rad * 0.28));
        lamps += float3(0.62, 0.04, 0.02) * max(dot(N, L), 0.0) * fall;
    }
    float grain = noise(q / max(rad, 1.0) * 3.2 + at * 0.01);
    float3 albedo = float3(0.16, 0.008, 0.005) * mix(0.9, 1.0, grain);
    float limb = mix(0.55, 1.0, pow(mu, 0.45));
    float3 shade = albedo * limb * 0.35 + min(lamps, float3(0.7, 0.05, 0.025));
    float halo = exp(-max(d - rad, 0.0) * 1.6 / max(rad, 1.0));
    col = mix(col, shade * audio, cover);
    col += float3(0.05, 0.003, 0.002) * halo * seen * audio;
}

fragment float4 launch_fs(VSOut in [[stage_in]],
                          texture2d<float, access::sample> fluid [[texture(0)]],
                          constant Draw &u [[buffer(0)]],
                          constant float4 *bodies [[buffer(1)]]) {
    float2 p = in.position.xy;
    float pulse = 0.5 + 0.5 * sin(u.time * 1.7);
    float3 col = float3(0.0);
    float dist;
    float2 away;
    mark(p, u.size, dist, away);
    float markSpan = min(u.size.x, u.size.y);
    float thick = markSpan * 0.034;
    float aa = max(fwidth(dist), 0.8);
    float body = 1.0 - smoothstep(thick - aa, thick + aa, dist);
    float edge = exp(-pow(max(dist - thick, 0.0) / (markSpan * 0.004), 2.0));
    col = mix(col, float3(0.07, 0.006, 0.003), body);
    col += float3(0.42, 0.028, 0.01) * edge * (1.0 - body);
    float2 sun = u.size * 0.5;
    float audio = 0.84 + 0.16 * pulse;
    float span = min(sun.x, sun.y) * 2.0;
    for (uint i = 0; i < u.count && i < 24u; i++) {
        float4 b = bodies[i];
        sphere(p, b.xy, sun, b.z, b.w, audio, dist, col);
    }
    return float4(col, 1);
}
"""#
