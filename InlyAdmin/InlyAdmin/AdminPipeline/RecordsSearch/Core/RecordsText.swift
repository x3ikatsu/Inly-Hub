// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Plain-text analysis for the records index: tokens, light stemming, small synonym groups.
// Deterministic and on-device. No language model, no outside service.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import Foundation

enum RecordsText {
    static let stopwords: Set<String> = [
        "a", "an", "the", "and", "or", "of", "to", "in", "on", "at", "for", "from", "with", "about", "by", "as", "into",
        "i", "me", "my", "mine", "we", "our", "you", "your", "it", "its", "that", "this", "these", "those",
        "is", "are", "was", "were", "be", "been", "am", "do", "does", "did", "done", "have", "has", "had",
        "what", "which", "who", "whom", "where", "when", "why", "how", "much", "many", "any", "some",
        "tell", "told", "say", "said", "says", "show", "find", "get", "got", "give", "use", "used", "using", "please", "can", "could", "would", "should", "will",
        "there", "here", "then", "than", "so", "if", "not", "no", "yes", "up", "out", "last", "ago", "again"
    ]

    /// Groups of words that mean the same thing for a question about records. Words are stemmed before comparing.
    private static let synonymGroups: [[String]] = [
        ["pay", "paid", "payment", "charge", "charged", "billed", "bill", "billing", "purchase", "purchased", "bought", "buy", "cost", "price", "spent", "spend", "receipt", "invoice"],
        ["domain", "registrar", "registration", "register", "registered"],
        ["renew", "renewal", "renewed", "renews"],
        ["card", "visa", "mastercard", "amex"],
        ["email", "mail", "message"]
    ]

    private static let synonymIndex: [String: Set<String>] = {
        var map: [String: Set<String>] = [:]
        for group in synonymGroups {
            let stems = Set(group.map { stem($0) })
            for s in stems { map[s, default: []].formUnion(stems) }
        }
        return map
    }()

    private static let connectors: Set<Character> = [".", "@", "-", "_", "'"]

    /// Lowercased word-like pieces. Keeps inner dots, @, hyphens and apostrophes ("inlysi.us", "ry@inlysi.us", "state-of-the-art").
    static func rawTokens(_ text: String) -> [String] {
        let chars = Array(text.lowercased())
        var tokens: [String] = []
        var cur = ""
        var i = 0
        func flush() { if !cur.isEmpty { tokens.append(cur); cur = "" } }
        while i < chars.count {
            let c = chars[i]
            if c.isLetter || c.isNumber {
                cur.append(c)
            } else if connectors.contains(c), !cur.isEmpty, i + 1 < chars.count, (chars[i + 1].isLetter || chars[i + 1].isNumber) {
                cur.append(c)
            } else {
                flush()
            }
            i += 1
        }
        flush()
        return tokens
    }

    /// Crude but consistent suffix stripping, applied to both records and questions.
    static func stem(_ word: String) -> String {
        var w = word
        if w.contains(where: { $0.isNumber }) { return w }
        if w.hasSuffix("'s") { w.removeLast(2) }
        if w.count > 4 {
            if w.hasSuffix("ies") { w.removeLast(3); w += "y" }
            else if w.hasSuffix("ing") && w.count > 5 { w.removeLast(3) }
            else if w.hasSuffix("ed") { w.removeLast(2) }
            else if w.hasSuffix("es") { w.removeLast(2) }
            else if w.hasSuffix("s") && !w.hasSuffix("ss") { w.removeLast(1) }
        }
        if w.count > 3 && w.hasSuffix("e") { w.removeLast(1) }
        return w
    }

    /// Index tokens for a piece of text: stemmed words, whole dotted names ("inlysi.us"), pieces of hyphenated words.
    static func indexTokens(_ text: String) -> [String] {
        var out: [String] = []
        for raw in rawTokens(text) {
            if raw.contains("@") {
                out.append(raw)
                let halves = raw.split(separator: "@", maxSplits: 1).map(String.init)
                if halves.count == 2 {
                    if halves[1].count >= 3 { out.append(halves[1]) }
                    for p in halves[0].split(whereSeparator: { ".-_".contains($0) }) where p.count >= 3 { out.append(stem(String(p))) }
                }
            } else if raw.contains(".") {
                out.append(raw)
            } else {
                let pieces = raw.split(whereSeparator: { "-_'".contains($0) }).map(String.init)
                let whole = pieces.count > 1 ? raw : stem(raw)
                if !stopwords.contains(raw) { out.append(whole) }
                if pieces.count > 1 {
                    for p in pieces where p.count >= 3 && !stopwords.contains(p) { out.append(stem(p)) }
                }
            }
        }
        return out
    }

    /// One thing the question asks about. Any alternative appearing in a passage satisfies it.
    struct QueryTerm: Hashable {
        var primary: String
        var alternatives: Set<String>
    }

    static func queryTerms(_ question: String) -> [QueryTerm] {
        var terms: [QueryTerm] = []
        var seen = Set<String>()
        for raw in rawTokens(question) {
            if stopwords.contains(raw) { continue }
            if raw.count < 2 { continue }
            var alts: Set<String>
            let primary: String
            if raw.contains("@") || raw.contains(".") {
                primary = raw
                alts = [raw]
            } else {
                let pieces = raw.split(whereSeparator: { "-_'".contains($0) }).map(String.init)
                primary = pieces.count > 1 ? raw : stem(raw)
                alts = [primary]
                if pieces.count > 1 { for p in pieces where p.count >= 3 && !stopwords.contains(p) { alts.insert(stem(p)) } }
                if let syn = synonymIndex[stem(raw)] { alts.formUnion(syn) }
            }
            if seen.contains(primary) { continue }
            seen.insert(primary)
            terms.append(QueryTerm(primary: primary, alternatives: alts))
        }
        return terms
    }

    static func intent(_ question: String) -> QueryIntent {
        let q = question.lowercased()
        let amount = ["how much", "cost", "price", "total", "amount", "charged", "paid", "pay "].contains { q.contains($0) }
        let date = ["when", "what date", "what day", "date"].contains { q.contains($0) }
        let place = q.contains("where") || q.contains("which store") || q.contains("which company") || q.contains("who did i pay")
        return QueryIntent(wantsAmount: amount, wantsDate: date, wantsPlace: place)
    }

    /// Splits a block of text into display lines. Very long lines are split into sentences so a claim stays one sentence.
    static func lines(of text: String) -> [String] {
        var out: [String] = []
        for raw in text.split(whereSeparator: { $0 == "\n" || $0 == "\r" }) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if line.count <= 200 { out.append(line); continue }
            var sentence = ""
            var prev: Character = " "
            for ch in line {
                sentence.append(ch)
                if prev == "." || prev == "!" || prev == "?", ch == " " {
                    let s = sentence.trimmingCharacters(in: .whitespaces)
                    if !s.isEmpty { out.append(s) }
                    sentence = ""
                }
                prev = ch
            }
            let tail = sentence.trimmingCharacters(in: .whitespaces)
            if !tail.isEmpty { out.append(tail) }
        }
        return out
    }
}
