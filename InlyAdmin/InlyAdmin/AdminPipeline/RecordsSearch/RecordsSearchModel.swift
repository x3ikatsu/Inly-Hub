// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Records search in Inly Admin (CONCEPT, Ry 13 Dec 2026). The model behind the screen.
// OFF by default: it only exists in DEBUG builds, and only when launched with -inlyAdminRecordsSearch YES.
// Everything runs on this device. No network, no outside model; Research's own model plugs in behind the protocols.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import Foundation
import Observation

enum RecordsSearchFlag {
    /// Launch flag: -inlyAdminRecordsSearch YES (DEBUG builds only). Release builds never show it.
    static var isOn: Bool {
        #if DEBUG
        return UserDefaults.standard.bool(forKey: "inlyAdminRecordsSearch")
        #else
        return false
        #endif
    }
}

@MainActor
@Observable
final class RecordsSearchModel {
    enum Phase {
        case idle
        case searching
        case answered(Answer)
        case unknown
        case refused(String)
    }

    static let shared = RecordsSearchModel()

    var question = ""
    var phase: Phase = .idle
    /// True when the screen is showing built-in example records (labeled as such).
    private(set) var usingExamples = false
    private var answerer: ExtractiveAnswerer?

    private init() {}

    /// Reads the records folder; in DEBUG with an empty folder, falls back to labeled example records.
    func loadIfNeeded() {
        guard answerer == nil else { return }
        var records = RecordsFolder.load(from: RecordsFolder.defaultURL())
        #if DEBUG
        if records.isEmpty { records = ExampleRecords.all; usingExamples = true }
        #endif
        answerer = ExtractiveAnswerer(index: LocalRecordsIndex(records: records))
        #if DEBUG
        // Simulator and screenshot runs: -inlyAdminRecordsQuestion "..." asks it on open.
        if let q = UserDefaults.standard.string(forKey: "inlyAdminRecordsQuestion"), !q.isEmpty {
            question = q
            ask()
        }
        #endif
    }

    func ask() {
        loadIfNeeded()
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, let answerer else { return }
        phase = .searching
        switch answerer.answer(q) {
        case .answered(let a): phase = .answered(a)
        case .unknown: phase = .unknown
        case .refused(let reason): phase = .refused(reason)
        }
    }

    func reset() {
        question = ""
        phase = .idle
    }

    var suggestions: [String] {
        usingExamples
            ? ["Where did I pay for my inlysi.us domain?", "When does my domain renew?", "What is my hosting token?", "Who is my dentist?"]
            : []
    }
}
