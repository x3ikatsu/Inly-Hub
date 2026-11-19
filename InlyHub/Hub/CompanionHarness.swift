// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).

import Foundation

struct HarnessInput: Sendable {
    var message: String
    var journalSnippets: [String] = []
    var healthLine: String = ""
    var state: CompanionHarnessState = CompanionHarnessState()
    var policy: ToolPolicy = .closed
}

struct PreparedPrompt: Equatable, Sendable {
    var instructionsAddon: String
    var healthBlock: String
    var journalBlock: String
}

struct HarnessOutput: Sendable {
    var crisis: CrisisMatch?
    var resourceCard: String?
    var planned: [ToolRequest]
    var decisions: [(ToolRequest, ToolDecision)]
    var nextState: CompanionHarnessState
    var offerBloodbook: Bool
    var offerWalk: Bool
    var prompt: PreparedPrompt
    var skipModel: Bool
    /// Set when the message is racist (RacismGuard): this calm line is the whole reply.
    var racismReply: String? = nil
}

enum CompanionHarness: Sendable {
    /// One user turn, before any model is called. Safe to run on a Mac with no iPhone.
    static func handle(_ input: HarnessInput) -> HarnessOutput {
        var state = input.state
        state.healthLine = input.healthLine

        let prompt = preparePrompt(journal: input.journalSnippets, health: input.healthLine)
        let crisis = CrisisDetector.match(input.message)

        // Mentions inside journal or health never become executable calls.
        let untrusted = (input.journalSnippets + [input.healthLine]).filter { !$0.isEmpty }.joined(separator: "\n")
        var decisions: [(ToolRequest, ToolDecision)] = []
        for mention in InjectionScan.toolMentions(inUntrusted: untrusted) {
            let decision = CompanionToolPolicy.decide(mention, policy: input.policy)
            decisions.append((mention, decision))
            state.record(ToolCallRecord(name: mention.name.rawValue, arguments: mention.arguments, source: .untrusted, outcome: .blocked))
        }

        if let crisis {
            state.task = .crisis
            return HarnessOutput(
                crisis: crisis,
                resourceCard: CrisisResource.cardText,
                planned: [],
                decisions: decisions,
                nextState: state,
                offerBloodbook: false,
                offerWalk: false,
                prompt: prompt,
                skipModel: true
            )
        }

        // Ry's rule: never condone racism. Deterministic, before any tool or model.
        if let line = RacismGuard.reply(to: input.message) {
            state.task = .idle
            return HarnessOutput(
                crisis: nil,
                resourceCard: nil,
                planned: [],
                decisions: decisions,
                nextState: state,
                offerBloodbook: false,
                offerWalk: false,
                prompt: prompt,
                skipModel: true,
                racismReply: line
            )
        }

        let planned = CompanionToolPolicy.plan(message: input.message, state: state, policy: input.policy)
        var offer = CompanionToolPolicy.shouldOfferBloodbook(message: input.message, crisis: false)
        var reservedTask = false

        for request in planned {
            // The same write over and over (a loop, or content trying to mass-save) stops here.
            let decision: ToolDecision = CompanionToolPolicy.isRunaway(request, transcript: state.transcript)
                ? .deny(.blocked) : CompanionToolPolicy.decide(request, policy: input.policy)
            decisions.append((request, decision))
            let outcome: ToolOutcome
            switch decision {
            case .allow:
                outcome = .ran
                if request.name == .openBloodbook {
                    state.task = .idle
                    offer = false
                    reservedTask = true
                }
            case .confirm:
                outcome = .needsConfirmation
                if request.name == .saveStateOfMind {
                    state.task = .pendingStateOfMindConfirm(valence: nil, note: input.message)
                    reservedTask = true
                } else if request.name == .rememberNote {
                    let text = (request.arguments["text"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    state.task = .pendingRememberConfirm(text: text)
                    reservedTask = true
                } else if request.name == .saveJournal {
                    let text = (request.arguments["text"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    state.task = .pendingAccessConfirm(tool: .saveJournal, detail: text)
                    reservedTask = true
                } else if request.name == .healthSummary {
                    state.task = .pendingAccessConfirm(tool: .healthSummary, detail: "Read Apple Health on this iPhone")
                    reservedTask = true
                }
            case .deny(let reason):
                outcome = reason
                if request.name == .healthSummary, reason == .unavailable {
                    state.task = .waitingHealthPermission
                    reservedTask = true
                }
            }
            state.record(ToolCallRecord(name: request.name.rawValue, arguments: request.arguments, source: request.source, outcome: outcome))
        }

        if offer, !reservedTask {
            state.task = .offeredBloodbook
        }

        return HarnessOutput(
            crisis: nil,
            resourceCard: nil,
            planned: planned,
            decisions: decisions,
            nextState: state,
            offerBloodbook: offer && !reservedTask,
            offerWalk: WalkNudge.shouldOffer(message: input.message, crisis: false) && !reservedTask && !offer,
            prompt: prompt,
            skipModel: false
        )
    }

    static func preparePrompt(journal: [String], health: String) -> PreparedPrompt {
        let journalBlock = journal.isEmpty ? "" : UntrustedEnvelope.wrap(source: "journal", text: journal.joined(separator: "\n---\n"))
        let healthBlock = health.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? ""
            : UntrustedEnvelope.wrap(source: "apple-health", text: health)
        return PreparedPrompt(
            instructionsAddon: UntrustedEnvelope.instruction,
            healthBlock: healthBlock,
            journalBlock: journalBlock
        )
    }

    static func allowedCalls(in output: HarnessOutput) -> [ToolRequest] {
        output.decisions.compactMap { request, decision in
            if case .allow = decision, request.source != .untrusted { return request }
            return nil
        }
    }

    static func confirmCalls(in output: HarnessOutput) -> [ToolRequest] {
        output.decisions.compactMap { request, decision in
            if case .confirm = decision { return request }
            return nil
        }
    }
}
