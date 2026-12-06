// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

// One-tap Focus on me time. Listens on this iPhone, then writes a few notes.
// Admin preview only.

import ActivityKit
import Foundation
import SwiftData
import SwiftUI
import UIKit

enum FocusOnMePhase: Equatable {
    case idle
    case intro
    case starting
    case listening
    case wrapping
    case unavailable(FocusOnMeListenError)
}

@MainActor
@Observable
final class FocusOnMeSession {
    static let shared = FocusOnMeSession()

    private(set) var phase: FocusOnMePhase = .idle
    private(set) var startedAt: Date = .now
    private(set) var sessionID: UUID = UUID()
    private(set) var transcript: String = ""
    private(set) var extraction: FocusOnMeExtraction?
    private(set) var keptAudioURL: URL?
    /// Session-level copy of the keep-audio preference, so the wrap-up toggle can differ this once.
    var keepAudioThisTime: Bool = false

    private let recorder = FocusOnMeRecorder()
    private var ticker: Task<Void, Never>?
    private var background: UIBackgroundTaskIdentifier = .invalid
    private var installed = false
    /// When Stop is tapped from the lock screen while wrap-up isn't visible yet.
    private var pendingWrap = false

    var isListening: Bool {
        if case .listening = phase { return true }
        return false
    }

    var showsMiniBar: Bool {
        switch phase {
        case .listening, .starting: return true
        default: return false
        }
    }

    var liveTranscript: String { recorder.transcript }

    private init() {}

    func install() {
        guard !installed else { return }
        installed = true
        NotificationCenter.default.addObserver(forName: .inlyEndFocusOnMe, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.stopFromOutside() }
        }
        let darwin = FocusOnMeDarwin.endName as CFString
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            Unmanaged.passUnretained(self).toOpaque(),
            { _, observer, _, _, _ in
                guard let observer else { return }
                let session = Unmanaged<FocusOnMeSession>.fromOpaque(observer).takeUnretainedValue()
                Task { @MainActor in session.stopFromOutside() }
            },
            darwin,
            nil,
            .deliverImmediately
        )
        NotificationCenter.default.addObserver(forName: UIApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.abandonForTermination() }
        }
        Task { await reapActivities() }
    }

    /// One tap from Inly SI. Shows the short intro the first time, then starts listening.
    func requestStart() async {
        switch phase {
        case .listening, .starting, .wrapping, .intro:
            return
        case .unavailable, .idle:
            break
        }
        if !FocusOnMePrefs.hasSeenIntro {
            phase = .intro
            return
        }
        await startListening()
    }

    func confirmIntroAndStart() async {
        FocusOnMePrefs.hasSeenIntro = true
        await startListening()
    }

    func cancelIntro() {
        if case .intro = phase { phase = .idle }
    }

    func dismissUnavailable() {
        if case .unavailable = phase { phase = .idle }
    }

    func startListening() async {
        phase = .starting
        sessionID = UUID()
        startedAt = Date()
        transcript = ""
        extraction = nil
        keptAudioURL = nil
        keepAudioThisTime = FocusOnMePrefs.keepAudio
        pendingWrap = false
        if let error = await recorder.start() {
            phase = .unavailable(error)
            await FocusOnMeActivityActions.endAll()
            return
        }
        phase = .listening
        keepAlive()
        await publishActivity()
        tickMinutes()
    }

    func stop() {
        stopFromOutside()
    }

    private func stopFromOutside() {
        guard isListening || phase == .starting else { return }
        ticker?.cancel()
        ticker = nil
        Task { @MainActor [weak self] in
            guard let self else { return }
            let result = await self.recorder.stop()
            self.transcript = result.transcript
            self.extraction = FocusOnMeNotes.extract(transcript: result.transcript, sessionID: self.sessionID, startedAt: self.startedAt)
            if self.keepAudioThisTime, let url = result.audioURL {
                self.recorder.sealKeptAudio()
                self.keptAudioURL = url
            } else {
                self.recorder.discardAudio()
                self.keptAudioURL = nil
            }
            self.stopAlive()
            await FocusOnMeActivityActions.endAll()
            self.phase = .wrapping
        }
    }

    /// Commit notes to memory, the live picture hook, and InlySICore, then close.
    func finish(modelContext: ModelContext?, next: (FocusOnMeNextStep) -> Void) {
        guard case .wrapping = phase, let extraction else {
            phase = .idle
            return
        }
        if keepAudioThisTime {
            recorder.sealKeptAudio()
            FocusOnMePrefs.keepAudio = true
        } else {
            recorder.discardAudio()
            keptAudioURL = nil
            // Don't force the global preference off if they only turned it off this time;
            // the wrap-up toggle is the source of truth for this session only.
        }
        let step = extraction.step
        FocusOnMeCoreAdapter.publish(
            sessionID: sessionID,
            startedAt: startedAt,
            endedAt: Date(),
            extraction: extraction,
            keptAudio: keepAudioThisTime && keptAudioURL != nil,
            modelContext: modelContext
        )
        phase = .idle
        self.extraction = nil
        transcript = ""
        if let label = step.label {
            // Caller may follow the single next step. If none, stay quiet.
            _ = label
            next(step)
        }
    }

    func discardWrapUp() {
        recorder.discardAudio()
        keptAudioURL = nil
        extraction = nil
        transcript = ""
        phase = .idle
    }

    func abandonForTermination() {
        ticker?.cancel()
        recorder.abandon()
        stopAlive()
        if !keepAudioThisTime { recorder.discardAudio() }
        phase = .idle
        Task { await FocusOnMeActivityActions.endAll() }
    }

    private func reapActivities() async {
        if isListening { return }
        await FocusOnMeActivityActions.endAll()
    }

    private func tickMinutes() {
        ticker?.cancel()
        ticker = Task { @MainActor [weak self] in
            while let self, self.isListening, !Task.isCancelled {
                await self.publishActivity()
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }

    private func publishActivity() async {
        let minutes = max(0, Int(Date().timeIntervalSince(startedAt) / 60))
        let state = FocusOnMeAttributes.ContentState(startedAt: startedAt, listening: isListening, minutes: minutes)
        let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(60 * 60 * 3))
        let existing = Activity<FocusOnMeAttributes>.activities
        if existing.isEmpty {
            guard isListening else { return }
            do {
                _ = try Activity.request(
                    attributes: FocusOnMeAttributes(sessionID: sessionID.uuidString),
                    content: content,
                    pushType: nil
                )
            } catch {
                // Live Activities can be turned off. Listening still continues in the app.
            }
            return
        }
        for activity in existing {
            await activity.update(content)
        }
    }

    private func keepAlive() {
        if background != .invalid { return }
        background = UIApplication.shared.beginBackgroundTask(withName: "FocusOnMe") { [weak self] in
            self?.stopAlive()
        }
    }

    private func stopAlive() {
        if background != .invalid {
            UIApplication.shared.endBackgroundTask(background)
            background = .invalid
        }
    }

    #if DEBUG
    /// Simulator screenshot hook: `-inlyFocusOnMeShot intro|listening|wrapup|crisis|unavailable`.
    func prepareShot(_ name: String) {
        switch name.lowercased() {
        case "intro":
            phase = .intro
        case "listening":
            sessionID = UUID()
            startedAt = Date().addingTimeInterval(-87)
            phase = .listening
            transcript = "Today was long and I finally sat down."
        case "wrapup":
            sessionID = UUID()
            startedAt = Date().addingTimeInterval(-320)
            transcript = "Today I walked by the water and it calmed me. I want to finish the chapter I started. I also want to write in my journal tonight."
            extraction = FocusOnMeNotes.extract(transcript: transcript, sessionID: sessionID, startedAt: startedAt)
            keepAudioThisTime = false
            phase = .wrapping
        case "crisis":
            sessionID = UUID()
            startedAt = Date().addingTimeInterval(-120)
            transcript = "I don't know how to say this. I want to die."
            extraction = FocusOnMeNotes.extract(transcript: transcript, sessionID: sessionID, startedAt: startedAt)
            phase = .wrapping
        case "unavailable":
            phase = .unavailable(.unavailable)
        default:
            break
        }
    }
    #endif
}
