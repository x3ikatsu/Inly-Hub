import AVFoundation
import Foundation

/// Optional authored stems (e.g. made offline in a studio, never generated at
/// runtime). Ships empty: with no `BBSIStems.json` in the bundle the feed is
/// procedural-only. See README "Stem format".
public nonisolated struct BBSIStem: Codable, Equatable, Sendable {
    public enum Role: String, Codable, Sendable { case bed, texture, pulse, cue, rain, wind, thunder }
    /// Which weather value drives this stem's level (nil = constant).
    public enum Follow: String, Codable, Sendable { case rain, wind, storm, clear }
    public var id: String
    /// File name in the bundle, e.g. "bed_ember_a.caf".
    public var file: String
    public var role: Role
    /// Loop points in sample frames (nil = whole file).
    public var loopStart: Int64?
    public var loopEnd: Int64?
    /// Trim applied on top of the -23 LUFS authored level.
    public var gainDB: Float
    public var follows: Follow?
    public var tags: [String]

    public init(id: String, file: String, role: Role, loopStart: Int64? = nil, loopEnd: Int64? = nil, gainDB: Float = 0, follows: Follow? = nil, tags: [String] = []) {
        self.id = id
        self.file = file
        self.role = role
        self.loopStart = loopStart
        self.loopEnd = loopEnd
        self.gainDB = gainDB
        self.follows = follows
        self.tags = tags
    }
}

public nonisolated struct BBSIStemManifest: Codable, Equatable, Sendable {
    public var version: Int
    public var stems: [BBSIStem]

    public static let empty = BBSIStemManifest(version: 1, stems: [])

    public static func load(from bundle: Bundle) -> BBSIStemManifest {
        guard let url = bundle.url(forResource: "BBSIStems", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let m = try? JSONDecoder().decode(BBSIStemManifest.self, from: data)
        else { return .empty }
        return m
    }

    /// Seeded per session: one bed, up to two textures, one pulse, and one
    /// each of rain, wind and thunder beds.
    /// Same seed, same picks.
    public func pick(seed: UInt64) -> [BBSIStem] {
        var r = BBSIRNG(seed: seed ^ 0x5745_4D53)
        func choose(_ role: BBSIStem.Role, _ n: Int) -> [BBSIStem] {
            var pool = stems.filter { $0.role == role }.sorted { $0.id < $1.id }
            var out: [BBSIStem] = []
            while out.count < n, !pool.isEmpty {
                out.append(pool.remove(at: Int(r.next() % UInt64(pool.count))))
            }
            return out
        }
        return choose(.bed, 1) + choose(.texture, 2) + choose(.pulse, 1) + choose(.rain, 1) + choose(.wind, 1) + choose(.thunder, 1)
    }
}

nonisolated enum BBSIStemDSP {
    /// Sample-exact reversed copy (Enough plays stems backward).
    static func reversed(_ b: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let out = AVAudioPCMBuffer(pcmFormat: b.format, frameCapacity: b.frameLength),
              let src = b.floatChannelData, let dst = out.floatChannelData else { return nil }
        let n = Int(b.frameLength)
        out.frameLength = b.frameLength
        for c in 0..<Int(b.format.channelCount) {
            for i in 0..<n { dst[c][i] = src[c][n - 1 - i] }
        }
        return out
    }

    static func slice(_ b: AVAudioPCMBuffer, from start: Int, to end: Int) -> AVAudioPCMBuffer? {
        let s = max(0, min(start, Int(b.frameLength))), e = max(s, min(end, Int(b.frameLength)))
        guard e > s, let out = AVAudioPCMBuffer(pcmFormat: b.format, frameCapacity: AVAudioFrameCount(e - s)),
              let src = b.floatChannelData, let dst = out.floatChannelData else { return nil }
        out.frameLength = AVAudioFrameCount(e - s)
        for c in 0..<Int(b.format.channelCount) { dst[c].update(from: src[c] + s, count: e - s) }
        return out
    }
}

/// One stem: forward and reversed loops through a TimePitch unit, with
/// crossfades driven from the frame loop.
final class BBSIStemLayer {
    let stem: BBSIStem
    private let fwd = AVAudioPlayerNode()
    private let rev = AVAudioPlayerNode()
    private let fwdTP = AVAudioUnitTimePitch()
    private let revTP = AVAudioUnitTimePitch()
    private let loop: AVAudioPCMBuffer
    private let loopRev: AVAudioPCMBuffer
    private var fade: Float = 0
    private var fadeTarget: Float = 0
    private var fadeRate: Float = 1
    private var reverse = false
    private var xf: Float = 0
    private let base: Float

    init?(stem: BBSIStem, bundle: Bundle, engine: AVAudioEngine) {
        let name = (stem.file as NSString).deletingPathExtension, ext = (stem.file as NSString).pathExtension
        guard let url = bundle.url(forResource: name, withExtension: ext),
              let file = try? AVAudioFile(forReading: url),
              let all = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: all)) != nil
        else { return nil }
        let s = Int(stem.loopStart ?? 0), e = Int(stem.loopEnd ?? Int64(all.frameLength))
        guard let l = BBSIStemDSP.slice(all, from: s, to: e), let r = BBSIStemDSP.reversed(l) else { return nil }
        self.stem = stem
        loop = l
        loopRev = r
        base = powf(10, stem.gainDB / 20)
        for (p, tp) in [(fwd, fwdTP), (rev, revTP)] {
            engine.attach(p)
            engine.attach(tp)
            engine.connect(p, to: tp, format: l.format)
            engine.connect(tp, to: engine.mainMixerNode, format: l.format)
            p.volume = 0
        }
    }

    func playForward() {
        fwd.scheduleBuffer(loop, at: nil, options: .loops)
        fwd.play()
        fadeTarget = 1
        fadeRate = 1 / 6
    }

    /// Start the reversed loop at the mirrored point and crossfade over.
    func crossfadeToReverse(duration: Float) {
        guard !reverse else { return }
        reverse = true
        let n = Int(loop.frameLength)
        var pos = 0
        if let nt = fwd.lastRenderTime, let pt = fwd.playerTime(forNodeTime: nt) { pos = Int(pt.sampleTime) % max(n, 1) }
        let mirrored = n - pos
        if let head = BBSIStemDSP.slice(loopRev, from: mirrored, to: n) { rev.scheduleBuffer(head, at: nil) }
        rev.scheduleBuffer(loopRev, at: nil, options: .loops)
        rev.play()
        fadeRate = 1 / max(duration, 0.1)
    }

    /// Called every frame. Time-stretch follows the picture's speed; pitch
    /// sinks up to 3 semitones as Enough nears the first frame.
    func update(rate: Double, unravel: Float, weather: [BBSIStem.Follow: Float], dt: Double) {
        let follow = stem.follows.map { weather[$0] ?? 1 } ?? 1
        let r = Float(min(max(abs(rate), 0.25), 2))
        let cents = -300 * unravel
        for tp in [fwdTP, revTP] {
            tp.rate = r
            tp.pitch = cents
        }
        let step = fadeRate * Float(dt)
        fade += max(-step, min(step, fadeTarget - fade))
        let tail = (unravel > 0 ? powf(max(1 - unravel, 0), 1.6) : 1) * follow
        if reverse { xf = min(1, xf + step) }
        fwd.volume = fade * (1 - xf) * base * tail
        rev.volume = xf * base * tail
    }
}
