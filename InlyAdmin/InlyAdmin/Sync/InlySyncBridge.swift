// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Inly Admin only (pub-sync-nearby, pub-sync-web). Connects the app's screens to the shared sync state so Ry's
// devices act as one: where you are, Inly SI chats, the Bloodbook stay point and the Goals review.
// It also shows which device you're on (the chip under the Admin chip) and offers to follow another device.
//
// Rules: Inly SI only ever answers on this iPhone (messages typed on the web arrive as `si.ask.*` and are answered
// here, on-device). Remote changes never delete local chats. The Bloodbook stay file is backed up before it is
// replaced, and only while Bloodbook is closed.

import CryptoKit
import SwiftData
import SwiftUI
import UIKit

extension Notification.Name {
    static let inlySyncOpenDevices = Notification.Name("inlySyncOpenDevices")
}

struct InlySyncBridge: ViewModifier {
    let model: HubModel
    let chat: ChatPresenter
    let companion: CompanionSession
    /// Same rule as the Admin chip: only on the home feed with nothing covering it.
    var chipVisible: Bool

    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var phase
    @State private var sync = InlySyncService.shared
    @State private var banner: SyncFocus?
    @State private var toast: String?
    @State private var devicesShown = false
    @State private var goalsShown = false
    @State private var quietUntil = Date.distantPast
    @State private var answering: String?
    @State private var pendingStay: Data?

    private static let lastLocalKey = "inlySync.lastLocalFocus"
    private static let lastHandoffKey = "inlySync.lastHandoff"
    private static let stayHashKey = "inlySync.stayHash"
    private static let red = Color(red: 0.88, green: 0.19, blue: 0.23)

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .topLeading) {
                if chipVisible { chip.transition(.opacity) }
            }
            .overlay(alignment: .top) { bannerView }
            .animation(.easeOut(duration: 0.2), value: chipVisible)
            .sheet(isPresented: $devicesShown) { InlySyncDevicesView() }
            .sheet(isPresented: $goalsShown) { AdminPipelineView() }
            .onAppear {
                sync.start()
                publishFocus()
                exportChats()
                readStay()
            }
            .onChange(of: model.tab) { _, _ in publishFocus(); if model.tab != .her { flushPendingStay() } ; readStay() }
            .onChange(of: model.herSplit) { _, _ in publishFocus() }
            .onChange(of: model.sheet) { _, _ in publishFocus() }
            .onChange(of: chat.isShown) { _, _ in publishFocus() }
            .onChange(of: companion.currentSessionID) { _, _ in publishFocus() }
            .onChange(of: companion.isReplying) { _, busy in
                guard !busy else { return }
                exportChats()
                finishAnswer()
                answerAsks()
            }
            .onChange(of: sync.revision) { _, _ in applied(sync.lastApplied) }
            .onChange(of: phase) { _, p in
                switch p {
                case .active:
                    sync.start()
                    follow(onReturn: true)
                    handoff()
                    answerAsks()
                    readStay()
                case .background:
                    readStay()
                    exportChats()
                default: break
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .inlySyncOpenDevices)) { _ in devicesShown = true }
    }

    // MARK: Which device you're on

    private var chip: some View {
        let others = sync.online.count
        return Button { devicesShown = true } label: {
            HStack(spacing: 6) {
                Circle().fill(Self.red).frame(width: 5, height: 5).shadow(color: Self.red, radius: 3)
                Text(others > 0 ? "\(shortName(sync.me.name)) · \(others) nearby" : shortName(sync.me.name))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
            }
            .padding(.horizontal, 9).padding(.vertical, 5)
            .background(Capsule().stroke(Self.red.opacity(0.75), lineWidth: 0.6).shadow(color: Self.red.opacity(0.6), radius: 4))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(others > 0 ? "You're on \(sync.me.name). \(others) other devices nearby. Devices" : "You're on \(sync.me.name). Devices")
        .padding(.leading, 16)
        .padding(.top, InlyHeaderLayout.rowTop + InlyHeaderLayout.markHeight + 8)
    }

    private func shortName(_ n: String) -> String { n.count > 22 ? String(n.prefix(21)) + "…" : n }

    @ViewBuilder private var bannerView: some View {
        if let t = toast {
            Text(t)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white)
                .padding(.horizontal, 14).padding(.vertical, 9)
                .background(Capsule().fill(.black.opacity(0.85)).overlay(Capsule().stroke(Self.red.opacity(0.8), lineWidth: 0.6)))
                .shadow(color: Self.red.opacity(0.5), radius: 8)
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
                .accessibilityAddTraits(.isStaticText)
        } else if let f = banner {
            HStack(spacing: 10) {
                Text("\(f.byName ?? sync.name(of: f.by)) is in \(Self.label(f.screen))")
                    .font(.system(size: 13)).foregroundStyle(.white.opacity(0.9)).lineLimit(1)
                Button("Follow") { banner = nil; applyFocus(f) }
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(Self.red)
                Button { banner = nil } label: { Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)) }
                    .foregroundStyle(.white.opacity(0.6)).accessibilityLabel("Dismiss")
            }
            .padding(.horizontal, 14).padding(.vertical, 9)
            .background(Capsule().fill(.black.opacity(0.88)).overlay(Capsule().stroke(Self.red.opacity(0.8), lineWidth: 0.6)))
            .shadow(color: Self.red.opacity(0.45), radius: 8)
            .padding(.top, 8)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    private func show(_ text: String) {
        withAnimation(.easeOut(duration: 0.2)) { toast = text }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.6))
            if toast == text { withAnimation(.easeIn(duration: 0.2)) { toast = nil } }
        }
    }

    static func label(_ screen: String) -> String {
        switch screen {
        case "si": "Inly SI"
        case "bloodbook": "Bloodbook"
        case "rr": "RR"
        case "goals": "Goals"
        case "luv": "LUV"
        case "settings": "Settings"
        default: "Home"
        }
    }

    // MARK: Publishing where you are

    private var screen: String {
        if chat.isShown { return "si" }
        if model.sheet == .settings { return "settings" }
        switch model.tab {
        case .her: return model.herSplit == .rr ? "rr" : "bloodbook"
        case .luv: return "luv"
        case .home: return "home"
        }
    }

    private func now() -> Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

    private func publishFocus() {
        sync.setScreen(screen)
        guard Date() > quietUntil else { return }
        let at = now()
        UserDefaults.standard.set(at, forKey: Self.lastLocalKey)
        let f = SyncFocus(screen: screen, tab: model.tab.rawValue, her: model.herSplit.rawValue, sheet: model.sheet?.rawValue,
                          chatOpen: chat.isShown, chat: chat.isShown ? companion.currentSessionID?.uuidString : nil,
                          by: sync.me.id, byName: sync.me.name, at: at)
        sync.set("nav.focus", SyncJSON.encode(f))
        banner = nil
    }

    // MARK: Following another device

    private func applied(_ entries: [SyncEntry]) {
        var chatsChanged = false
        for e in entries {
            if e.k == "nav.focus" { follow(onReturn: false) }
            else if e.k == "nav.handoff" { handoff() }
            else if e.k == "goals.review" { follow(onReturn: false) }
            else if e.k == "bb.stay" { receiveStay(e) }
            else if e.k.hasPrefix("si.chat.") || e.k.hasPrefix("si.msg.") { chatsChanged = true }
        }
        if chatsChanged { importChats() }
        if entries.contains(where: { $0.k.hasPrefix("si.ask.") }) { answerAsks() }
    }

    private func follow(onReturn: Bool) {
        guard let f = sync.json(SyncFocus.self, "nav.focus"), f.by != sync.me.id else { return }
        let lastLocal = Int64(UserDefaults.standard.integer(forKey: Self.lastLocalKey))
        guard f.at > lastLocal, f.screen != screen || f.chat != (chat.isShown ? companion.currentSessionID?.uuidString : nil) else { return }
        if onReturn {
            // Opening Inly within 30 minutes of using another device picks up where that one is.
            guard now() - f.at < 30 * 60 * 1000 else { return }
            applyFocus(f)
            show("Picked up from \(f.byName ?? sync.name(of: f.by))")
        } else if phase == .active {
            // While you're using this iPhone it only offers.
            withAnimation(.easeOut(duration: 0.2)) { banner = f }
        }
    }

    private func handoff() {
        struct Handoff: Codable { var screen: String; var chat: String?; var goal: String?; var to: String; var by: String; var byName: String?; var at: Int64 }
        guard let h = sync.json(Handoff.self, "nav.handoff"), h.to == sync.me.id else { return }
        let last = Int64(UserDefaults.standard.integer(forKey: Self.lastHandoffKey))
        guard h.at > last else { return }
        UserDefaults.standard.set(h.at, forKey: Self.lastHandoffKey)
        applyFocus(SyncFocus(screen: h.screen, chat: h.chat, by: h.by, byName: h.byName, at: h.at))
        show("Opened from \(h.byName ?? sync.name(of: h.by))")
    }

    private func applyFocus(_ f: SyncFocus) {
        quietUntil = Date().addingTimeInterval(1.2)
        UserDefaults.standard.set(max(f.at, Int64(UserDefaults.standard.integer(forKey: Self.lastLocalKey))), forKey: Self.lastLocalKey)
        switch f.screen {
        case "si":
            if let id = f.chat.flatMap(UUID.init(uuidString:)), let s = InlyStore.session(id, in: context) { companion.resume(s) }
            chat.open()
        case "bloodbook":
            if chat.isShown { chat.closeDown() }
            model.openBloodbook()
        case "rr":
            if chat.isShown { chat.closeDown() }
            model.select(.her)
            model.herSplit = .rr
        case "luv":
            if chat.isShown { chat.closeDown() }
            model.select(.luv)
        case "goals":
            if chat.isShown { chat.closeDown() }
            goalsShown = true
        case "settings":
            if chat.isShown { chat.closeDown() }
            model.showSettings()
        default:
            if chat.isShown { chat.closeDown() }
            model.select(.home)
        }
    }

    // MARK: Inly SI chats

    /// Shares the 30 most recent chats (last 80 messages each). Inly SI itself never leaves this iPhone.
    private func exportChats() {
        var d = FetchDescriptor<ChatSession>(sortBy: [SortDescriptor(\.lastAt, order: .reverse)])
        d.fetchLimit = 30
        guard let sessions = try? context.fetch(d) else { return }
        var out: [(String, String?)] = []
        for s in sessions {
            let ms = { (x: Date) in Int64(x.timeIntervalSince1970 * 1000) }
            let title = s.title.isEmpty ? "Chat" : String(s.title.prefix(120))
            out.append(("si.chat.\(s.id.uuidString)", SyncJSON.encode(SyncChat(id: s.id.uuidString, title: title, startedAt: ms(s.startedAt), lastAt: ms(s.lastAt)))))
            let sid: UUID? = s.id
            var md = FetchDescriptor<ChatMessage>(predicate: #Predicate { $0.sessionID == sid }, sortBy: [SortDescriptor(\.date, order: .reverse)])
            md.fetchLimit = 80
            for m in (try? context.fetch(md)) ?? [] {
                let v = SyncChatMessage(id: m.id.uuidString, chat: s.id.uuidString, role: m.role == .me ? "me" : "inly",
                                        text: String(m.text.prefix(16_000)), at: ms(m.date), notice: m.notice ? true : nil)
                out.append(("si.msg.\(m.id.uuidString)", SyncJSON.encode(v)))
            }
        }
        sync.set(out)
    }

    /// Chats from your other iPhone or iPad appear in History here. Nothing local is removed.
    private func importChats() {
        var added = false
        for k in sync.keys(prefix: "si.chat.") {
            guard let c = sync.json(SyncChat.self, k), let id = UUID(uuidString: c.id) else { continue }
            if InlyStore.session(id, in: context) == nil {
                context.insert(ChatSession(id: id, startedAt: Date(timeIntervalSince1970: Double(c.startedAt) / 1000),
                                           lastAt: Date(timeIntervalSince1970: Double(c.lastAt) / 1000), title: c.title))
                added = true
            }
        }
        for k in sync.keys(prefix: "si.msg.") {
            guard let m = sync.json(SyncChatMessage.self, k), let id = UUID(uuidString: m.id), let sid = UUID(uuidString: m.chat) else { continue }
            var d = FetchDescriptor<ChatMessage>(predicate: #Predicate { $0.id == id })
            d.fetchLimit = 1
            if ((try? context.fetchCount(d)) ?? 0) == 0 {
                context.insert(ChatMessage(id: id, date: Date(timeIntervalSince1970: Double(m.at) / 1000), role: m.role == "me" ? .me : .inly,
                                           text: m.text, notice: m.notice ?? false, session: sid))
                added = true
            }
        }
        if added { try? context.save() }
    }

    /// Messages typed in the browser. This iPhone answers them with Inly SI, on-device, while Inly is open.
    private func answerAsks() {
        guard phase == .active, answering == nil, !companion.isReplying else { return }
        // With more than one iPhone or iPad online, the one with the lowest id answers so nothing is answered twice.
        let answerers = [sync.me.id] + sync.online.values.filter { ["iphone", "ipad"].contains($0.device.kind) }.map(\.device.id)
        guard answerers.min() == sync.me.id else { return }
        let pending = sync.keys(prefix: "si.ask.").compactMap { sync.json(SyncAsk.self, $0) }.filter { $0.state == "pending" }.sorted { $0.at < $1.at }
        guard let ask = pending.first else { return }
        if let id = ask.chat.flatMap(UUID.init(uuidString:)), let s = InlyStore.session(id, in: context) {
            if companion.currentSessionID != id { companion.resume(s) }
        } else if ask.chat == nil, companion.currentSessionID != nil, !chat.isShown {
            companion.startNewChat()
        }
        answering = ask.id
        if companion.send(ask.text, in: context) == nil {
            // Inly SI couldn't take it right now (for example the model isn't ready). Leave it pending.
            answering = nil
        }
    }

    private func finishAnswer() {
        guard let id = answering, var ask = sync.json(SyncAsk.self, "si.ask.\(id)") else { answering = nil; return }
        answering = nil
        ask.state = "answered"
        ask.answeredBy = sync.me.id
        ask.chat = companion.currentSessionID?.uuidString ?? ask.chat
        sync.set("si.ask.\(id)", SyncJSON.encode(ask))
    }

    // MARK: Bloodbook stay point

    private struct Stay: Codable { var by: String; var savedAt: Int64; var data: String }

    private static func hash(_ d: Data) -> String { SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined() }

    /// When you choose Stay, the exact frame is shared so another iPhone resumes it.
    private func readStay() {
        let url = BBSIStore.standard.url
        guard let d = try? Data(contentsOf: url), d.count < 380_000 else { return }
        let h = Self.hash(d)
        guard UserDefaults.standard.string(forKey: Self.stayHashKey) != h else { return }
        UserDefaults.standard.set(h, forKey: Self.stayHashKey)
        let mtime = (try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date) ?? Date()
        sync.set("bb.stay", SyncJSON.encode(Stay(by: sync.me.id, savedAt: Int64(mtime.timeIntervalSince1970 * 1000), data: d.base64EncodedString())))
    }

    private func receiveStay(_ e: SyncEntry) {
        guard let s = SyncJSON.decode(Stay.self, e.v), s.by != sync.me.id, let d = Data(base64Encoded: s.data), !d.isEmpty else { return }
        UserDefaults.standard.set(Self.hash(d), forKey: Self.stayHashKey)
        pendingStay = d
        if model.tab != .her { flushPendingStay() }
    }

    /// Writes a stay point from another iPhone, only while Bloodbook is closed, after backing up this one.
    private func flushPendingStay() {
        guard let d = pendingStay else { return }
        pendingStay = nil
        let url = BBSIStore.standard.url
        if let old = try? Data(contentsOf: url) { InlySyncFiles.backup(old, name: "bbsi-stay.plist") }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? d.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
