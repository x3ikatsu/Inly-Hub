// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Answers a question only from excerpts the index retrieved. Extractive: every line of an answer is copied from a
// record (already masked) and carries the number of the source it came from. Below the confidence threshold it
// says "I don't know". Questions asking for a secret are refused before anything is searched.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import Foundation

public struct ExtractiveAnswerer: RecordsAnswerer {
    public let index: any RecordsIndex
    /// Below this coverage of the question, the answer is "I don't know".
    public let threshold: Double
    public let maxSources: Int
    public let maxLinesPerSource: Int

    public init(index: any RecordsIndex, threshold: Double = 0.6, maxSources: Int = 3, maxLinesPerSource: Int = 4) {
        self.index = index
        self.threshold = threshold
        self.maxSources = maxSources
        self.maxLinesPerSource = maxLinesPerSource
    }

    public func answer(_ question: String) -> AnswerOutcome {
        let q = question.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return .unknown }
        if SecretGuard.isSecretRequest(q) { return .refused(reason: SecretGuard.refusalMessage) }

        let hits = index.search(q, limit: 8).filter { $0.confidence >= threshold }
            .filter { !pickLines($0).isEmpty }
        guard let top = hits.first else { return .unknown }

        // Keep the best record, plus others that are nearly as relevant and just as well covered.
        var chosen: [Retrieval] = [top]
        for h in hits.dropFirst() where chosen.count < maxSources && h.rank >= top.rank * 0.6 {
            chosen.append(h)
        }

        var claims: [AnswerClaim] = []
        var sources: [RecordSource] = []
        for (i, h) in chosen.enumerated() {
            let number = i + 1
            let picked = pickLines(h)
            if picked.isEmpty { continue }
            let rec = h.record
            let lead = "From the \(rec.kind.phrase) \u{201C}\(rec.title)\u{201D}, \(rec.dateText):"
            claims.append(AnswerClaim(text: lead, sourceNumber: number, isLead: true))
            for line in picked { claims.append(AnswerClaim(text: line, sourceNumber: number, isLead: false)) }
            sources.append(RecordSource(
                number: number, recordID: rec.id, kind: rec.kind, dateText: rec.dateText, title: rec.title,
                excerpt: h.lines.joined(separator: "\n"), highlights: picked, isExample: rec.isExample))
        }
        if sources.isEmpty { return .unknown }
        // Renumber if a candidate was dropped, so [n] always matches a chip.
        return .answered(Answer(claims: claims, sources: sources, confidence: top.confidence))
    }

    /// The lines of the excerpt that answer the question, in their original order.
    private func pickLines(_ h: Retrieval) -> [String] {
        var order = h.lines.indices.filter { h.lineScores[$0] > 0 && !isRule(h.lines[$0]) && !isLabel(h.lines[$0]) }
        order.sort { h.lineScores[$0] > h.lineScores[$1] || (h.lineScores[$0] == h.lineScores[$1] && $0 < $1) }
        var keep = Array(order.prefix(maxLinesPerSource))
        if h.intent.wantsAmount, !keep.contains(where: { hasAmount(h.lines[$0]) }),
           let amountLine = h.lines.indices.first(where: { hasAmount(h.lines[$0]) && !isRule(h.lines[$0]) }) {
            if keep.count >= maxLinesPerSource { keep.removeLast() }
            keep.append(amountLine)
        }
        if h.intent.wantsPlace,
           let place = h.lines.indices.first(where: { isPlaceLine(h.lines[$0]) }), !keep.contains(place) {
            if keep.count >= maxLinesPerSource { keep.removeLast() }
            keep.append(place)
        }
        let picked = keep.sorted().map { h.lines[$0] }
        // If every line that matched is blank or undecided, the record has no answer.
        if picked.allSatisfy({ isPlaceholder($0) }) { return [] }
        return picked
    }

    private func hasAmount(_ s: String) -> Bool {
        s.contains("$") || s.contains("USD") || s.contains("EUR") || s.contains("£") || s.contains("€")
    }

    /// "Merchant: ..." style lines say where something was bought.
    private func isPlaceLine(_ s: String) -> Bool {
        let l = s.lowercased()
        return ["merchant:", "vendor:", "store:", "seller:", "paid to:", "from:"].contains { l.hasPrefix($0) }
    }

    /// Banner lines such as "EXAMPLE DATA, not a real receipt" are labels, not claims.
    private func isLabel(_ s: String) -> Bool { s.uppercased().hasPrefix("EXAMPLE DATA") }

    /// A line whose value is blank or undecided ("Registered agent: ____", "TBD") says nothing yet.
    private func isPlaceholder(_ s: String) -> Bool {
        let l = s.lowercased()
        if l.contains("___") || l.contains("tbd") || l.contains("[blank]") || l.contains("to be decided") || l.contains("not yet decided") || l.contains("todo") { return true }
        return l.trimmingCharacters(in: .whitespaces).hasSuffix(":")
    }

    /// Markdown rules and table separators carry no claim.
    private func isRule(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespaces)
        return t.allSatisfy { "|-:+= ".contains($0) }
    }
}
