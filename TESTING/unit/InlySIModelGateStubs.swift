// Stand-ins so the Hub gate can be compiled without the rest of the app.
// The real Hub types are what InlyHub builds. This file is only for the unit script.
import Foundation
#if canImport(os)
import os
#endif

enum ChatRole: String, Sendable { case me, inly }

struct CompanionTurn: Sendable {
    var role: ChatRole
    var text: String
}

struct CompanionContext: Sendable {
    var summary: String
    var recent: [CompanionTurn]
    var known: [String] = []
    var health: String = ""
    var journal: [String] = []
    var system: String = ""
}

enum CompanionReadiness: Equatable { case ready }

enum CompanionBackend: Equatable, Sendable { case rules, inly }

enum CompanionFailure { case contextFull, declined, other }

@MainActor
protocol CompanionModel: AnyObject {
    var readiness: CompanionReadiness { get }
    var backend: CompanionBackend { get }
    var contextTokens: Int { get }
    func prewarm()
    func estimateTokens(_ text: String) async -> Int
    func reply(to message: String, context: CompanionContext) -> AsyncThrowingStream<String, Error>
    func summarize(_ turns: [CompanionTurn], into previous: String) async throws -> String
    func classify(_ error: Error) -> CompanionFailure
}

enum InlySIEngine {
    #if canImport(os)
    nonisolated static let log = Logger(subsystem: "com.inly.hub", category: "test")
    #endif
    nonisolated static func note(_ line: String) {}
}
