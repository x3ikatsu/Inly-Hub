import QuartzCore
import SwiftUI

/// The launch screen stays at 60. The rest of the app asks for 60 while
/// something is moving, and drops to 1 Hz once the screen is still.
final class FramePace: NSObject {
    static let shared = FramePace()
    private var link: CADisplayLink?
    private var quiet: Timer?
    private var hooked = false

    func attach(_ window: UIWindow) {
        guard !hooked else { return }
        hooked = true
        let probe = PaceProbe(frame: window.bounds)
        probe.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        window.addSubview(probe)
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 1, maximum: 60, preferred: 1)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func note() {
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: 1, maximum: 60, preferred: 60)
        quiet?.invalidate()
        quiet = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: false) { _ in
            Task { @MainActor in
                FramePace.shared.settle()
            }
        }
    }

    private func settle() {
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: 1, maximum: 60, preferred: 1)
    }

    @objc private func tick() {}
}

private final class PaceProbe: UIView {
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if let window { FramePace.shared.attach(window) }
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        FramePace.shared.note()
        return nil
    }
}

struct PaceAnchor: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        DispatchQueue.main.async {
            if let window = view.window { FramePace.shared.attach(window) }
        }
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}
