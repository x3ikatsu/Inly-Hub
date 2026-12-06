// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Full-screen Bloodbook intro tape. Plays the version `BloodbookTapeVersion.resolved()` picks, then cuts to the
// sky. A tap skips. No on-screen chrome. If the asset is missing, it finishes immediately so Bloodbook still opens.

import AVKit
import SwiftUI

struct BloodbookTapeScreen: View {
    var onFinished: () -> Void
    @State private var player: AVPlayer?
    @State private var didFinish = false

    var body: some View {
        Color.black
            .ignoresSafeArea()
            .overlay {
                BloodbookTapeSurface(player: player)
                    .ignoresSafeArea()
            }
            .contentShape(Rectangle())
            .onTapGesture { finish() }
            .accessibilityLabel("Bloodbook intro. Tap to skip.")
            .accessibilityAddTraits(.startsMediaSession)
            .accessibilityIdentifier("bloodbook.tape")
            .onAppear { start() }
            .onDisappear { player?.pause() }
            .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime)) { note in
                guard note.object as? AVPlayerItem === player?.currentItem else { return }
                finish()
            }
    }

    private func start() {
        let version = BloodbookTapeVersion.resolved()
        guard let url = version.url() else {
            finish()
            return
        }
        let item = AVPlayerItem(url: url)
        let p = AVPlayer(playerItem: item)
        p.preventsDisplaySleepDuringVideoPlayback = true
        player = p
        p.play()
    }

    private func finish() {
        guard !didFinish else { return }
        didFinish = true
        player?.pause()
        onFinished()
    }
}

/// The tape filling the screen (aspect fill), or black before a frame exists. No controls.
struct BloodbookTapeSurface: UIViewRepresentable {
    var player: AVPlayer?

    final class LayerView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    func makeUIView(context: Context) -> LayerView {
        let v = LayerView()
        v.backgroundColor = .black
        v.playerLayer.videoGravity = .resizeAspectFill
        v.playerLayer.player = player
        v.isAccessibilityElement = false
        return v
    }

    func updateUIView(_ v: LayerView, context: Context) {
        if v.playerLayer.player !== player { v.playerLayer.player = player }
    }
}
