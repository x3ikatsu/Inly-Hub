// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// SwiftData store for compact, non-sensitive session lessons. On this iPhone only.

import SwiftData
import SwiftUI

@Model
final class SessionLesson {
    @Attribute(.unique) var id: UUID
    var date: Date
    var intent: String
    var toolPlan: String
    var promptKey: String
    var success: Int
    var latencyMs: Double
    var useCount: Int
    var lastUsed: Date

    init(id: UUID = UUID(), date: Date = .now, intent: String, toolPlan: String, promptKey: String, success: Int, latencyMs: Double, useCount: Int = 1, lastUsed: Date = .now) {
        self.id = id
        self.date = date
        self.intent = intent
        self.toolPlan = toolPlan
        self.promptKey = promptKey
        self.success = success
        self.latencyMs = latencyMs
        self.useCount = useCount
        self.lastUsed = lastUsed
    }

    var asRecord: SessionLessonEngine.Record {
        .init(intent: intent, toolPlan: toolPlan, promptKey: promptKey, success: success, latencyMs: latencyMs, useCount: useCount, lastUsed: lastUsed, created: date, score: 0)
    }
}

enum SessionLessonStore {
    static func all(in context: ModelContext) -> [SessionLesson] {
        (try? context.fetch(FetchDescriptor<SessionLesson>(sortBy: [SortDescriptor(\.lastUsed, order: .reverse)]))) ?? []
    }

    static func count(in context: ModelContext) -> Int {
        (try? context.fetchCount(FetchDescriptor<SessionLesson>())) ?? 0
    }

    static func records(in context: ModelContext) -> [SessionLessonEngine.Record] {
        all(in: context).map(\.asRecord)
    }

    static func lookup(intent: String, in context: ModelContext) -> SessionLessonEngine.Record? {
        SessionLessonEngine.lookup(intent: intent, in: records(in: context))
    }

    /// Write or bump a lesson. No-ops when learning is paused, or on crisis / poem turns.
    static func record(intent: String, tools: [String], promptKey: String, success: Int, latencyMs: Double, crisis: Bool, poem: Bool, in context: ModelContext) {
        guard !NoteKeeper.isPaused, !crisis, !poem, !intent.isEmpty, intent != "crisis" else { return }
        let plan = tools.isEmpty ? "none" : tools.joined(separator: ",")
        let existing = all(in: context).first { $0.intent == intent && $0.toolPlan == plan && $0.promptKey == promptKey }
        if let existing {
            existing.useCount += 1
            existing.lastUsed = .now
            existing.latencyMs = (existing.latencyMs * 0.6) + (latencyMs * 0.4)
            if success < existing.success { existing.success = success }
            if success > 0, existing.success >= 0 { existing.success = 1 }
        } else {
            context.insert(SessionLesson(intent: intent, toolPlan: plan, promptKey: promptKey, success: success, latencyMs: latencyMs))
        }
        prune(in: context)
        try? context.save()
    }

    static func demote(intent: String, in context: ModelContext) {
        guard !NoteKeeper.isPaused else { return }
        for lesson in all(in: context) where lesson.intent == intent {
            lesson.success = -1
            lesson.lastUsed = .now
        }
        try? context.save()
    }

    static func prune(in context: ModelContext) {
        let ranked = SessionLessonEngine.capped(records(in: context))
        let keep = Set(ranked.map { "\($0.intent)|\($0.toolPlan)|\($0.promptKey)" })
        for lesson in all(in: context) {
            let key = "\(lesson.intent)|\(lesson.toolPlan)|\(lesson.promptKey)"
            if !keep.contains(key) || lesson.success < 0 && Date().timeIntervalSince(lesson.lastUsed) > 21 * 86_400 {
                context.delete(lesson)
            }
        }
    }

    static func clear(in context: ModelContext) {
        try? context.delete(model: SessionLesson.self)
        try? context.save()
    }
}

struct SessionLessonsView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \SessionLesson.lastUsed, order: .reverse) private var lessons: [SessionLesson]
    @State private var confirmClear = false

    var body: some View {
        List {
            if lessons.isEmpty {
                Text("Inly SI has not stored any lessons yet. When Learn from chats is on, it keeps compact notes about which tools and prompts worked, not your chat text.")
                    .font(.inly(16))
                    .foregroundStyle(HubTheme.muted)
                    .listRowBackground(Color.clear)
            } else {
                ForEach(lessons) { lesson in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(lesson.intent.replacingOccurrences(of: "_", with: " ").capitalized)
                            .font(.inly(16, weight: .medium))
                            .foregroundStyle(HubTheme.fg)
                        Text(lesson.success < 0 ? "Set aside" : (lesson.toolPlan == "none" ? "No tools needed" : "Plan reused \(lesson.useCount)×"))
                            .font(.inly(14))
                            .foregroundStyle(HubTheme.muted)
                    }
                    .listRowBackground(Inly.Color.surface(admin: Color.white.opacity(0.04)))
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(HubTheme.bg)
        .navigationTitle("What Inly SI has learned")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            if !lessons.isEmpty {
                ToolbarItem(placement: .bottomBar) {
                    Button("Clear lessons", role: .destructive) { confirmClear = true }
                        .foregroundStyle(HubTheme.mark)
                }
            }
        }
        .confirmationDialog("Clear what Inly SI has learned on this iPhone?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Clear lessons", role: .destructive) { HubHaptics.warning(); SessionLessonStore.clear(in: context) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This only removes the compact lessons. Your chats, journal, and What Inly SI remembers stay as they are.")
        }
    }
}
