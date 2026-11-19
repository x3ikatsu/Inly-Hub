// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Starts, updates and ends the Calm Session Live Activity. Local ActivityKit only. No push.

import ActivityKit
import Foundation
import UIKit

@MainActor
@Observable
final class CalmSession {
    static let shared = CalmSession()

    private(set) var isActive = false
    private(set) var kind: CalmSessionKind = .breathing
    private(set) var phase: CalmBreathPhase = .inhale
    private(set) var phaseStart = Date()
    private(set) var phaseEnd = Date()
    private(set) var sessionStart = Date()
    private(set) var sessionEnd = Date()

    private var ticker: Task<Void, Never>?
    private var background: UIBackgroundTaskIdentifier = .invalid
    /// Breath length scale. 1 unless the user lets Calm follow the music (0.9 ... 1.25).
    private(set) var pace: Double = 1
    /// Breath cycles completed (each inhale starts one).
    private(set) var cycle = 0
    /// What Inly SI last whispered, shown as a caption. Nil when quiet.
    private(set) var whisperLine: String?
    private(set) var speakingUntil = Date.distantPast
    var isSpeaking: Bool { speakingUntil > Date() }

    static let breathingDuration: TimeInterval = 2 * 60
    static let bloodbookDuration: TimeInterval = 5 * 60
    static let windDownDuration: TimeInterval = 5 * 60

    private init() {
        NotificationCenter.default.addObserver(forName: .inlyEndCalmSession, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.end() }
        }
    }

    var phaseRange: ClosedRange<Date> { phaseStart...max(phaseEnd, phaseStart.addingTimeInterval(0.1)) }
    var sessionRange: ClosedRange<Date> { sessionStart...max(sessionEnd, sessionStart.addingTimeInterval(0.1)) }

    var state: CalmSessionAttributes.ContentState {
        .init(phase: phase, phaseStart: phaseStart, phaseEnd: phaseEnd, sessionStart: sessionStart, sessionEnd: sessionEnd,
              line: whisperLine, ambience: CalmWhisperScript.speaks(in: kind) ? CalmAudioPrefs.ambienceLabel : nil,
              minutesLeft: max(0, Int((sessionEnd.timeIntervalSinceNow / 60).rounded(.up))), speaking: isSpeaking)
    }

    /// Drop leftovers from a previous process. The previous session ended when the app was killed.
    func reap() async {
        if isActive { return }
        await CalmSessionActions.endAll()
    }

    func start(kind: CalmSessionKind, duration: TimeInterval? = nil) {
        // Weekly check-in has its own Live Activity starter and must not run as a breath session.
        guard kind.isBreathSession else { return }
        ticker?.cancel()
        ticker = nil
        let length = duration ?? Self.duration(for: kind)
        let now = Date()
        self.kind = kind
        sessionStart = now
        sessionEnd = now.addingTimeInterval(max(12, length))
        phase = .inhale
        phaseStart = now
        pace = kind == .bloodbook ? 1 : InlyMusic.shared.calmPace
        phaseEnd = now.addingTimeInterval(CalmBreathPhase.inhale.duration * pace)
        isActive = true
        cycle = 0
        whisperLine = nil
        speakingUntil = .distantPast
        if CalmWhisperScript.speaks(in: kind) {
            CalmWhisperAudio.shared.start()
            whisper()
        }
        keepAlive()
        tick()
    }

    func end() {
        let elapsed = Date().timeIntervalSince(sessionStart)
        let loggedKind = kind
        ticker?.cancel()
        ticker = nil
        isActive = false
        CalmWhisperAudio.shared.stop()
        whisperLine = nil
        stopAlive()
        if elapsed >= 4 {
            let mapped: InlySessionKind = loggedKind == .bloodbook ? .bloodbook : .calm
            InlySessionLog.append(kind: mapped, start: sessionStart, duration: elapsed)
        }
        Task { @MainActor in
            await CalmSessionActions.endAll()
        }
    }

    private func tick() {
        ticker?.cancel()
        ticker = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.publish()
            while !Task.isCancelled, self.isActive {
                let wait = self.phaseEnd.timeIntervalSinceNow
                if wait > 0 {
                    try? await Task.sleep(for: .seconds(wait))
                }
                guard !Task.isCancelled, self.isActive else { return }
                if Date() >= self.sessionEnd {
                    self.end()
                    return
                }
                let now = Date()
                self.phase = self.phase.next
                self.phaseStart = now
                self.phaseEnd = now.addingTimeInterval(self.phase.duration * self.pace)
                if self.phaseEnd > self.sessionEnd { self.phaseEnd = self.sessionEnd }
                if self.phase == .inhale { self.cycle += 1 }
                if CalmWhisperScript.speaks(in: self.kind) { self.whisper() }
                await self.publish()
            }
        }
    }

    /// Look up the live Activity in-place so it is never sent across isolation domains.
    private func publish() async {
        let content = ActivityContent(state: state, staleDate: sessionEnd)
        let existing = Activity<CalmSessionAttributes>.activities
        if existing.isEmpty {
            do {
                let enabled = ActivityAuthorizationInfo().areActivitiesEnabled
                #if DEBUG
                print("Inly LA: request kind=\(kind) enabled=\(enabled) freq=\(ActivityAuthorizationInfo().frequentPushesEnabled)")
                #endif
                let activity = try Activity.request(
                    attributes: CalmSessionAttributes(kind: kind),
                    content: content,
                    pushType: nil
                )
                #if DEBUG
                print("Inly LA: started \(activity.id) state=\(activity.activityState)")
                #endif
            } catch {
                // Live Activities can be turned off in Settings. The in-app session still runs.
                #if DEBUG
                print("Inly LA: request failed \(error)")
                #endif
            }
            return
        }
        for activity in existing {
            await activity.update(content)
        }
    }

    /// Whisper this phase's line, if the script has one and the voice is on.
    private func whisper() {
        let isLast = sessionEnd.timeIntervalSince(phaseEnd) < 0.5
        guard let id = CalmWhisperScript.lineID(phase: phase, cycle: cycle, isLast: isLast),
              let text = CalmWhisperScript.lines[id] else {
            if !isSpeaking { whisperLine = nil }
            return
        }
        guard let seconds = CalmWhisperAudio.shared.say(id) else {
            whisperLine = nil
            return
        }
        whisperLine = text
        speakingUntil = Date().addingTimeInterval(seconds)
    }

    /// Sound settings changed mid-session.
    func audioChanged() {
        guard isActive, CalmWhisperScript.speaks(in: kind) else { return }
        if CalmAudioPrefs.silence || (!CalmAudioPrefs.voiceAudible && !CalmAudioPrefs.weatherAudible) {
            CalmWhisperAudio.shared.stop()
            whisperLine = nil
        } else {
            CalmWhisperAudio.shared.start()
            CalmWhisperAudio.shared.applyLevels()
        }
        Task { await publish() }
    }

    private func keepAlive() {
        if background != .invalid { return }
        background = UIApplication.shared.beginBackgroundTask(withName: "CalmSession") { [weak self] in
            self?.stopAlive()
        }
    }

    private func stopAlive() {
        if background != .invalid {
            UIApplication.shared.endBackgroundTask(background)
            background = .invalid
        }
    }

    static func duration(for kind: CalmSessionKind) -> TimeInterval {
        switch kind {
        case .breathing: return breathingDuration
        case .bloodbook: return bloodbookDuration
        case .windDown: return windDownDuration
        case .weeklyCheckIn: return bloodbookDuration
        }
    }
}
