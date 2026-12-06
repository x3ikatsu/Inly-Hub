// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Public Bloodbook realism step 4: bodies in the scene (Marketing's SPEC §6). Inly's own geometry and shaders:
// signed-distance shapes written here, no meshes, scans, purchased or outside assets, no outside services.
// - Your body (the priority): first-person hands and forearms, really in the 3D scene, replacing the SwiftUI dot
//   sprites. PBR skin (wrapped Lambert for the soft scatter of skin, GGX, translucency at the thin fingers when the
//   flash is behind them), a rain-wet sheen (a thin water layer: low roughness, beads), lit by the same light as the
//   world: the sky (metered), the moon/sun, and the lightning strike, which the architecture can block (the hands
//   then sit in the form's shadow) and which makes the hands cast shadows onto each other and the forearms.
//   Subtle handheld sway and breath; none with Reduce Motion. Given at the first pin, then always there
//   (BBSIHunt.bodyVisible); it eases in once (instant with Reduce Motion).
// - Zoey: the pipeline only. A 3D figure slot placed where the hunt puts her (zoeyDirection, distance from her
//   tier), material slots for cloth and skin (PBR: sheen cloth, wrapped skin), lit by the strike with shadows from
//   the architecture and herself, sunk into the froxel fog at her depth, with the same tiers as before. The shape
//   is a neutral placeholder mannequin; her final look waits for Ry's approved concept.

import Foundation

#if !INLY_ADMIN
nonisolated enum BBSIFigures {
    // MARK: Your body
    /// Seconds the body takes to ease in once it is given (instant with Reduce Motion).
    static let bodyFadeIn: Float = 0.9
    /// Sway amplitude per unit of look speed, metres, and its cap.
    static let swayPerSpeed: Float = 0.006
    static let swayMax: Float = 0.014
    /// Breath: vertical travel (m) and rate (rad/s).
    static let breathAmp: Float = 0.0035
    static let breathRate: Float = 0.8
    // Skin (luminance; the one-red grade colours it like everything else).
    static let skinAlbedo: Float = 0.42
    static let skinRoughness: Float = 0.48
    static let wetRoughness: Float = 0.10

    // MARK: Zoey slot (placeholder shape; materials are the slots her final look fills)
    static let zoeyHeight: Float = 1.7   // m
    /// The long black dress (near black, a soft sheen at the folds' edges), long dark hair, skin.
    static let clothAlbedo: Float = 0.035
    static let clothSheen: Float = 0.30
    static let clothRoughness: Float = 0.75
    static let hairAlbedo: Float = 0.03
    static let hairRoughness: Float = 0.32
    static let hairSheen: Float = 0.22

    /// Distance (m) at which Zoey stands for each of the four tiers: far, close and super close keep the old figure's
    /// on-screen size (0.09 / 0.24 / 0.55 of the screen height), in your ear is beside you. Now a real 1.7 m figure.
    static func zoeyDistance(_ tier: BBSIZoeyTier) -> Float {
        let frac: Float
        switch tier {
        case .far: frac = 0.09
        case .close: frac = 0.24
        case .superClose: frac = 0.55
        case .inYourEar: frac = 1.10   // beside you: her head and shoulders fill the frame
        default: return 0
        }
        // Screen height spans 2 / 1.7 of the focal length (BBSIHuntRules.project uses forward * 1.7).
        return zoeyHeight / (frac * 2 / 1.7)
    }

    /// Body presence: eases toward 1 once unlocked (instant with Reduce Motion); 0 before the first pin.
    static func bodyPresence(current: Float, unlocked: Bool, dt: Float, reduceMotion: Bool) -> Float {
        guard unlocked else { return 0 }
        if reduceMotion { return 1 }
        return min(1, max(0, current) + max(dt, 0) / bodyFadeIn)
    }

    /// (presence, sway x, sway y, breath) for the renderer. Sway and breath are zero with Reduce Motion.
    static func bodyUniform(presence: Float, time: Double, lookSpeed: Float, reduceMotion: Bool) -> SIMD4<Float> {
        guard presence > 0 else { return .zero }
        guard !reduceMotion else { return SIMD4(presence, 0, 0, 0) }
        let s = min(max(lookSpeed, 0) * swayPerSpeed, swayMax)
        let t = Float(time.truncatingRemainder(dividingBy: 10_000))
        let sx = s * sin(t * 1.3) + 0.0012 * sin(t * 0.37 + 1.1)
        let sy = s * 0.5 * sin(t * 2.1 + 0.6) + 0.0008 * sin(t * 0.53)
        return SIMD4(presence, sx, sy, breathAmp * sin(t * breathRate))
    }

    /// (direction x, y, z, distance m) for Zoey's slot; distance 0 = not drawn.
    static func zoeyUniform(tier: BBSIZoeyTier, direction: SIMD3<Float>, forward: Bool) -> SIMD4<Float> {
        let d = forward ? zoeyDistance(tier) : 0
        guard d > 0 else { return .zero }
        let l = max((direction.x * direction.x + direction.y * direction.y + direction.z * direction.z).squareRoot(), 1e-6)
        return SIMD4(direction.x / l, direction.y / l, direction.z / l, d)
    }

    /// Your hands' rig for one frame, camera space (m): 21 float4 per hand (left, then right), in the order
    /// figHandRig reads them. `offset` is the sway + breath (+ the rise while the body eases in).
    static let rigCount = 42
    static func rig(offset o: SIMD3<Float>) -> [SIMD4<Float>] {
        func n(_ v: SIMD3<Float>) -> SIMD3<Float> { v / max((v * v).sum().squareRoot(), 1e-9) }
        func cross(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> SIMD3<Float> {
            SIMD3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
        }
        var out: [SIMD4<Float>] = []
        out.reserveCapacity(rigCount)
        for h in 0..<2 {
            let side: Float = h == 0 ? -1 : 1
            let E = SIMD3<Float>(side * 0.19, -0.47, 0.10) + o * 0.6
            let W = SIMD3<Float>(side * 0.098, -0.252, 0.47) + o
            let fw = n(W - E)
            let hd = n(fw + SIMD3(side * 0.10, 0.16, 0.12))       // the hand lifts a little at the wrist, turned out
            let sx = n(cross(SIMD3(0, 1, 0), hd)) * side           // away from the body on both hands
            let nr = n(cross(hd, sx)) * side                       // back of the hand
            let pc = W + hd * 0.046
            var pts: [SIMD3<Float>] = [E, W, pc, sx, nr, hd]
            for i in 0..<4 {   // index (inner) to little finger (outer), curled down
                let fi = Float(i)
                let len1: Float = i == 0 ? 0.038 : (i == 1 ? 0.043 : (i == 2 ? 0.040 : 0.031))
                let b0 = pc + sx * (-0.023 + 0.0155 * fi) + hd * (0.038 - 0.004 * abs(fi - 1.2))
                let d1 = n(hd - nr * 0.35 + sx * ((fi - 1.5) * 0.05))
                let b1 = b0 + d1 * len1
                let d2 = n(d1 - nr * 0.85)
                pts += [b0, b1, b1 + d2 * (len1 * 0.68)]
            }
            let t0 = pc - sx * 0.026 - hd * 0.014 - nr * 0.010   // thumb, tucked
            let t1 = t0 + n(hd * 0.9 - sx * 0.30 - nr * 0.55) * 0.036
            pts += [t0, t1, t1 + n(hd * 0.6 - nr * 0.8) * 0.024]
            out += pts.map { SIMD4($0, 0) }
        }
        return out
    }

    // MARK: Metal (included before the composite)
    static var msl: String {
        func f(_ v: Float) -> String { String(format: "%.9g", Double(v)) }
        return """
        // ---- Realism step 4: figures (BBSIFigures; Inly's own SDF geometry) ----
        #define BBSI_FIGURES 1
        constant float FIG_SKIN_ALBEDO = \(f(skinAlbedo)), FIG_SKIN_ROUGH = \(f(skinRoughness)), FIG_WET_ROUGH = \(f(wetRoughness));
        constant float FIG_CLOTH_ALBEDO = \(f(clothAlbedo)), FIG_CLOTH_SHEEN = \(f(clothSheen)), FIG_CLOTH_ROUGH = \(f(clothRoughness));
        constant float FIG_ZOEY_H = \(f(zoeyHeight));
        constant float FIG_HAIR_ALBEDO = \(f(hairAlbedo)), FIG_HAIR_ROUGH = \(f(hairRoughness)), FIG_HAIR_SHEEN = \(f(hairSheen));
        static float figSmin(float a, float b, float k) { float h = saturate(0.5 + 0.5 * (b - a) / k); return mix(b, a, h) - k * h * (1.0 - h); }
        static float figCap(float3 p, float3 a, float3 b, float ra, float rb) {
            float3 pa = p - a, ba = b - a;
            float h = saturate(dot(pa, ba) / dot(ba, ba));
            return length(pa - ba * h) - mix(ra, rb, h);
        }
        static float figRoundBox(float3 p, float3 b, float r) { float3 q = abs(p) - b; return length(max(q, 0.0)) + min(max(q.x, max(q.y, q.z)), 0.0) - r; }

        // Your hands and forearms in camera space (m; x right, y up, z ahead). The rig (BBSIFigures.rig: joints and
        // hand frames, 21 float4 per hand) is built once per frame on the CPU; the distance function only measures
        // capsules and a rounded box against it. [0 E, 1 W, 2 palm centre, 3 out, 4 back, 5 along, 6-17 fingers, 18-20 thumb]
        static float figHandRig(float3 p, constant float4* r, int h) {
            int b = h * 21;
            float d = figCap(p, r[b].xyz, r[b + 1].xyz, 0.036, 0.025);   // forearm
            // Far from the hand, a bounding sphere stands in for it (a safe lower bound: the march only pays for the
            // fingers where they are).
            float bound = length(p - (r[b + 2].xyz + r[b + 5].xyz * 0.035)) - 0.088;
            if (bound > 0.012) return min(d, bound);
            float3 q = p - r[b + 2].xyz;
            float3 lq = float3(dot(q, r[b + 3].xyz), dot(q, r[b + 4].xyz), dot(q, r[b + 5].xyz));
            d = figSmin(d, figRoundBox(lq - float3(0.0, 0.0, -0.004), float3(0.028, 0.005, 0.032), 0.011), 0.018);
            float fd = 1e5;
            for (int i = 0; i < 4; i++) {
                int k = b + 6 + i * 3;
                fd = min(fd, figCap(p, r[k].xyz, r[k + 1].xyz, 0.0085, 0.0076));
                fd = min(fd, figCap(p, r[k + 1].xyz, r[k + 2].xyz, 0.0076, 0.0064));
            }
            d = figSmin(d, fd, 0.007);
            float th = min(figCap(p, r[b + 18].xyz, r[b + 19].xyz, 0.0105, 0.009), figCap(p, r[b + 19].xyz, r[b + 20].xyz, 0.009, 0.0075));
            return figSmin(d, th, 0.008);
        }

        // Zoey's stand-in (her local frame: metres, feet at y = 0, facing -z toward you). Human proportions (1.7 m,
        // about 7.5 heads), a long black dress to the floor with soft folds, long dark hair down her back and over
        // her shoulders, bare forearms and hands, still and composed. mat: 0 dress, 1 skin, 2 hair.
        // A stand-in for the pipeline: her final likeness waits on Ry's approved concept.
        static float figEll(float3 p, float3 r) { float k0 = length(p / r), k1 = length(p / (r * r)); return k0 * (k0 - 1.0) / max(k1, 1e-5); }
        // Zoey (Ry, Dec 1: "use her official screenshots"): modelled from her official references (the cast portrait
        // and the Bloodbook gown look) with Inly's own geometry. She is about 25, slim, 1.70 m; long straight
        // dark-brown hair with a centre part, falling in front of her shoulders and down her back; natural features
        // (soft brows, straight nose, full lips, a defined jaw); the floor-length black high-neck column gown with
        // long sleeves and a narrow #690008 inset panel at the side seam from hip to hem.
        // Materials: 0 gown, 1 skin, 2 hair, 3 the inset panel, 4 eyes, 5 lips.
        // hp = (head tilt, head turn, wrongness, 0) from the engine (BBSIZoeyMind): a head a beat behind, and a body
        // that is almost right (neck a touch long, one shoulder a touch high). Her face itself is never distorted.
        // Local frame: feet at the origin, she faces -z (the camera).
        static float3 figRotYZ(float3 v, float tilt, float turn) {
            float ct = cos(turn), st = sin(turn), cz = cos(tilt), sz = sin(tilt);
            v = float3(ct * v.x + st * v.z, v.y, -st * v.x + ct * v.z);
            return float3(cz * v.x - sz * v.y, sz * v.x + cz * v.y, v.z);
        }
        static float figZoeyFace(float3 h, thread float &fm) {
            // h: head-local (origin at the head centre, face toward -z). Only evaluated near the head.
            // An oval face, narrower at the jaw, soft cheekbones, a small defined chin.
            float skull = figEll(h - float3(0.0, 0.014, 0.006), float3(0.070, 0.096, 0.088));
            float jaw = figEll(h - float3(0.0, -0.046, -0.018), float3(0.049, 0.056, 0.062));
            float chin = figEll(h - float3(0.0, -0.088, -0.046), float3(0.017, 0.014, 0.015));
            float cheeks = min(figEll(h - float3(-0.039, -0.008, -0.052), float3(0.020, 0.016, 0.018)),
                               figEll(h - float3(0.039, -0.008, -0.052), float3(0.020, 0.016, 0.018)));
            float d = figSmin(figSmin(skull, jaw, 0.032), figSmin(chin, cheeks, 0.02), 0.022);
            // Soft brow ridge; eye sockets carved under it (almond, not round).
            float ridge = figCap(h, float3(-0.044, 0.028, -0.071), float3(0.044, 0.028, -0.071), 0.008, 0.008);
            d = figSmin(d, ridge, 0.014);
            float sockets = min(figEll(h - float3(-0.031, 0.010, -0.083), float3(0.017, 0.0085, 0.010)),
                                figEll(h - float3(0.031, 0.010, -0.083), float3(0.017, 0.0085, 0.010)));
            d = -figSmin(-d, sockets, 0.005);
            float eyes = min(length(h - float3(-0.031, 0.009, -0.070)) - 0.0115, length(h - float3(0.031, 0.009, -0.070)) - 0.0115);
            // Upper lids: a thin fold over the top of each eye (the eyes are never fully round).
            float lids = min(figEll(h - float3(-0.031, 0.0150, -0.0795), float3(0.0135, 0.0045, 0.0045)),
                             figEll(h - float3(0.031, 0.0150, -0.0795), float3(0.0135, 0.0045, 0.0045)));
            d = figSmin(d, lids, 0.003);
            // Nose: a straight, narrow bridge to a soft tip with small wings.
            float nose = figCap(h, float3(0.0, 0.012, -0.083), float3(0.0, -0.028, -0.097), 0.0055, 0.0085);
            nose = figSmin(nose, length(h - float3(0.0, -0.032, -0.095)) - 0.0095, 0.005);
            float wings = min(length(h - float3(-0.010, -0.035, -0.087)) - 0.0065, length(h - float3(0.010, -0.035, -0.087)) - 0.0065);
            nose = figSmin(nose, wings, 0.004);
            d = figSmin(d, nose, 0.007);
            // Lips: full, closed, neutral (a slight bow on the upper lip).
            float lipU = min(figEll(h - float3(-0.0075, -0.0535, -0.0835), float3(0.0115, 0.0045, 0.0065)),
                             figEll(h - float3(0.0075, -0.0535, -0.0835), float3(0.0115, 0.0045, 0.0065)));
            float lipL = figEll(h - float3(0.0, -0.0615, -0.0815), float3(0.0160, 0.0055, 0.0070));
            float lips = min(lipU, lipL);
            // Brows: thin, softly arched, lying on the skin.
            float browHair = min(min(figCap(h, float3(-0.014, 0.034, -0.0800), float3(-0.036, 0.0395, -0.0775), 0.0024, 0.0026),
                                     figCap(h, float3(-0.036, 0.0395, -0.0775), float3(-0.053, 0.0345, -0.0700), 0.0026, 0.0016)),
                                 min(figCap(h, float3(0.014, 0.034, -0.0800), float3(0.036, 0.0395, -0.0775), 0.0024, 0.0026),
                                     figCap(h, float3(0.036, 0.0395, -0.0775), float3(0.053, 0.0345, -0.0700), 0.0026, 0.0016)));
            float face = figSmin(d, lips, 0.003);
            fm = eyes < face && eyes < browHair ? 4.0 : (browHair < face ? 2.0 : (lips < d + 0.0006 ? 5.0 : 1.0));
            return min(min(face, eyes), browHair);
        }
        static float figZoey(float3 p, thread float &mat, float4 hp) {
            float3 q = p;
            float wrong = hp.z;
            float neckTop = 1.505 + 0.022 * wrong;
            float3 hc = float3(0.0, neckTop + 0.085, 0.0);            // head centre
            float3 hl = figRotYZ(q - float3(0.0, neckTop, 0.0), hp.x + 0.05 * wrong, hp.y) + float3(0.0, neckTop, 0.0) - hc;
            float fm = 1.0;
            float head = length(hl) < 0.16 ? figZoeyFace(hl, fm) : length(hl) - 0.12;
            float neck = figCap(q, float3(0.0, 1.36, 0.006), float3(0.0, neckTop + 0.01, 0.0), 0.036, 0.032);
            // Torso (slim): shoulders (her left a touch high when she is "wrong"), chest, waist, hips.
            float3 tq = q * float3(1.0, 1.0, 1.38);
            float chest = figCap(tq, float3(0.0, 1.15, 0.0), float3(0.0, 1.30, 0.0), 0.112, 0.120) * 0.72;
            float waist = figCap(tq, float3(0.0, 0.98, 0.0), float3(0.0, 1.12, 0.0), 0.090, 0.100) * 0.72;
            float hips = figCap(tq, float3(0.0, 0.86, 0.0), float3(0.0, 0.97, 0.0), 0.118, 0.100) * 0.72;
            float shl = 1.368 + 0.012 * wrong;
            float shoulders = figCap(q, float3(-0.152, 1.362, 0.004), float3(0.152, shl, 0.004), 0.046, 0.046);
            float body = figSmin(figSmin(figSmin(chest, waist, 0.05), hips, 0.05), shoulders, 0.05);
            // High neck: the gown rises to the base of the neck.
            float collar = figCap(q, float3(0.0, 1.37, 0.004), float3(0.0, 1.43, 0.002), 0.040, 0.037);
            body = figSmin(body, collar, 0.02);
            // Column skirt from the hips to the floor, barely flared at the hem, soft vertical folds and a train.
            float sy = saturate((0.95 - q.y) / 0.95);
            float ang = atan2(q.x, -q.z);
            float fold = 0.006 * sy * (sin(ang * 7.0 + q.y * 1.3) + 0.6 * sin(ang * 13.0 - q.y * 2.1));
            float skirtR = mix(0.128, 0.200, pow(sy, 2.2)) + fold;
            float2 sq = float2(length(q.xz * float2(1.0, 1.25)), q.y);
            float skirt = max(sq.x - skirtR, max(q.y - 0.96, 0.010 - q.y)) * 0.8;
            float gown = figSmin(body, skirt, 0.05);
            // Long sleeves to the wrist; arms hang still at her sides (a touch long when she is "wrong").
            float hy = 0.770 - 0.025 * wrong;
            float upper = min(figCap(q, float3(-0.176, 1.350, 0.010), float3(-0.205, 1.080, 0.020), 0.036, 0.031),
                              figCap(q, float3(0.176, shl - 0.012, 0.010), float3(0.205, 1.080, 0.020), 0.036, 0.031));
            float fore = min(figCap(q, float3(-0.205, 1.080, 0.020), float3(-0.196, hy + 0.065, 0.034), 0.030, 0.024),
                             figCap(q, float3(0.205, 1.080, 0.020), float3(0.196, hy + 0.065, 0.034), 0.030, 0.024));
            gown = figSmin(gown, min(upper, fore), 0.02);
            float hands = min(figEll(q - float3(-0.194, hy, 0.038), float3(0.021, 0.060, 0.032)),
                              figEll(q - float3(0.194, hy, 0.038), float3(0.021, 0.060, 0.032)));
            float skin = min(figSmin(head, neck, 0.02), hands);
            // Hair: long, straight, dark brown, centre part. A cap over the crown (a shallow groove down the middle),
            // a curtain each side of the face falling in front of the shoulders to the chest, and the length down
            // the back. Hair follows the head's turn near the crown.
            float3 hh = hl;
            float shell = figEll(hh - float3(0.0, 0.016, 0.010), float3(0.084, 0.108, 0.098));
            float part = 0.004 * exp(-hh.x * hh.x / 0.00012) * step(0.0, hh.y);
            float cap = max(shell + part, -(hh.z + 0.040) + 0.05 * saturate(-hh.y * 8.0));
            cap = max(cap, -(hh.y + 0.030) - 0.08 * saturate(hh.z * 10.0));
            // Two curtains: from under the cap beside each ear, over the front of the shoulders, down onto the chest.
            float yc = clamp(q.y, 1.06, 1.67);
            float sw = smoothstep(1.64, 1.30, yc), sf = smoothstep(1.52, 1.10, yc);
            float3 cL = float3(-(0.066 + 0.064 * sw), yc, -0.006 - 0.078 * sf);
            float3 cR = float3(0.066 + 0.064 * sw, yc, -0.006 - 0.078 * sf);
            float3 hw = float3((0.024 + 0.010 * sf) * smoothstep(1.68, 1.52, yc), 0.0, 0.010 * smoothstep(1.70, 1.56, yc));
            float sideL = (length(max(abs(q - cL) - hw, 0.0)) - 0.008) * 0.8;
            float sideR = (length(max(abs(q - cR) - hw, 0.0)) - 0.008) * 0.8;
            float yb = saturate((1.62 - q.y) / 0.62);
            float backH = figRoundBox(q - float3(0.0, 1.29, 0.066 + 0.03 * yb), float3(0.100 + 0.02 * yb, 0.28, 0.020), 0.020);
            // Strand ridges along the fall (straight hair catches the strike in fine lines).
            float strands = 0.0012 * sin(q.x * 420.0 + sin(q.y * 9.0) * 2.0) * saturate((1.58 - q.y) * 12.0);
            float hair = figSmin(cap, min(min(sideL, sideR), backH) + strands, 0.035);
            // Keep the face open: the curtains never cross in front of it.
            hair = max(hair, -(figEll(hl - float3(0.0, -0.012, -0.090), float3(0.062, 0.120, 0.060))));
            // The #690008 inset: a narrow panel on the skirt's side seam (her right, the viewer's left) from the hip.
            float inset = (ang < -0.72 && ang > -1.02 && q.y < 0.95) ? 1.0 : 0.0;
            float d = min(min(gown, skin), hair);
            mat = d == hair ? 2.0 : (d == skin ? (head <= hands && head <= neck ? fm : 1.0) : (inset > 0.5 ? 3.0 : 0.0));
            return figSmin(figSmin(gown, skin, 0.010), hair, 0.006);
        }
        // Soft shadow from her own shape toward a light (local frame), for herself and the ground she stands on.
        static float figZoeyShadow(float3 p, float3 l, float4 hp) {
            float sh = 1.0, st = 0.015, m;
            for (int j = 0; j < 24; j++) {
                float hd = figZoey(p + l * st, m, hp);
                sh = min(sh, 9.0 * hd / st);
                st += clamp(hd, 0.01, 0.15);
                if (sh < 0.02 || st > 2.0) break;
            }
            return saturate(sh);
        }
        """
    }
}
#endif
