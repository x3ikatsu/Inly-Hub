import BBSI
import SwiftUI

/// Debug-only standalone host for the Bloodbook SI feed. Not part of InlyHub.
/// Launch args: -bbsiSeed <n> (fixed seed), -bbsiFresh (ignore Stay),
/// -bbsiEnoughAfter <s> (auto-tap Enough), -bbsiStayAfter <s> (auto-tap Stay), -bbsiDemoSpeed <x> (sped-up
/// Enough for previews), -bbsiStats (fps overlay), -bbsiMute, -bbsiHour <h>.
@main
struct BBSIPreviewApp: App {
    var body: some Scene {
        WindowGroup { PreviewRoot() }
    }
}

struct PreviewRoot: View {
    @State private var engine: BBSIFeedEngine
    @State private var closed = false
    private let stats: Bool
    private let enoughAfter: Double?
    private let stayAfter: Double?

    init() {
        let d = UserDefaults.standard
        let args = ProcessInfo.processInfo.arguments
        let store = BBSIStore.standard
        if args.contains("-bbsiFresh") { store.clear() }
        let seed = d.object(forKey: "bbsiSeed") != nil ? UInt64(d.integer(forKey: "bbsiSeed")) : nil
        // Localized from the device clock and calendar only: no location, no network.
        var bias = BBSIBias.local()
        if d.object(forKey: "bbsiHour") != nil { bias.hour = d.integer(forKey: "bbsiHour") }
        let e = BBSIFeedEngine(store: store, bias: bias, seed: seed, audio: !args.contains("-bbsiMute"))
        if d.double(forKey: "bbsiDemoSpeed") > 0 { e.demoSpeed = d.double(forKey: "bbsiDemoSpeed") }
        _engine = State(initialValue: e)
        stats = args.contains("-bbsiStats")
        stayAfter = d.object(forKey: "bbsiStayAfter") != nil ? d.double(forKey: "bbsiStayAfter") : nil
        enoughAfter = d.object(forKey: "bbsiEnoughAfter") != nil ? d.double(forKey: "bbsiEnoughAfter") : nil
    }

    var body: some View {
        ZStack {
            if closed {
                Color.black.ignoresSafeArea()
                Text("Bloodbook closed").foregroundStyle(.white.opacity(0.3)).font(.footnote)
            } else {
                BBSIFeedView(engine: engine, showStats: stats) { closed = true }
            }
        }
        .task {
            if let s = stayAfter {
                try? await Task.sleep(for: .seconds(s))
                engine.stay()
            }
            if let s = enoughAfter {
                try? await Task.sleep(for: .seconds(s))
                engine.enough()
            }
        }
    }
}
