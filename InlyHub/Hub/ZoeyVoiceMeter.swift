// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Zoey's playback level, for the Home logo's voice reaction. Public InlyHub only.
//
// PLAYBACK ONLY. The one input is a tap on the output of Zoey's own AVAudioPlayerNode chains (Calm's voice line and
// Bloodbook's spatial voice line), both of which play bundled clips on this iPhone. This file never touches the
// microphone, an input node, a capture session, a recorder or a record permission, so hold-to-talk can't reach the logo.
// The tap only measures one number per buffer; no audio is copied, stored or sent anywhere.

#if !INLY_ADMIN
import AVFoundation
import Foundation

/// One float and a timestamp, written on the audio thread and read on the main thread.
nonisolated final class ZoeyLevelBox: @unchecked Sendable {
    private let lock = NSLock()
    private var level: Float = 0
    private var stamp = Date.distantPast

    func write(_ v: Float) {
        lock.lock(); level = v; stamp = Date(); lock.unlock()
    }
    /// The level, zero when stale (the player stopped or went quiet).
    func read(now: Date = Date()) -> Float {
        lock.lock(); defer { lock.unlock() }
        return ZoeyVoiceLevel.live(level: level, age: now.timeIntervalSince(stamp))
    }
}

enum ZoeyVoiceMeter {
    nonisolated static let box = ZoeyLevelBox()

    /// Current display level 0...1 of Zoey's playback right now.
    @MainActor static var level: Float { box.read() }
    @MainActor static var isLive: Bool { box.read() > 0.01 }

    /// Taps `node`'s output (playback side). Call once, after the node is attached and connected.
    @MainActor static func attach(to node: AVAudioNode) {
        node.removeTap(onBus: 0)
        node.installTap(onBus: 0, bufferSize: 1024, format: nil, block: tapBlock(box))
    }

    /// Built outside the main actor: the tap runs on the audio thread.
    nonisolated private static func tapBlock(_ box: ZoeyLevelBox) -> AVAudioNodeTapBlock {
        { buffer, _ in
            guard let ch = buffer.floatChannelData, buffer.frameLength > 0 else { return }
            let n = Int(buffer.frameLength)
            let r = ZoeyVoiceLevel.rms(UnsafeBufferPointer(start: ch[0], count: n))
            box.write(ZoeyVoiceLevel.normalized(rms: r))
        }
    }
}
#endif
