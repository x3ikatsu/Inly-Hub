// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Masks secrets in record text and refuses questions that ask for them. Quiet: it never shows a warning,
// the answer is simply built from already-masked text. Cards show the last 4 digits at most.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import Foundation

public enum SecretGuard {
    public static let refusalMessage = "I won't show passwords, full card numbers or tokens. A card shows its last 4 digits at most."

    private static func rx(_ pattern: String, _ options: NSRegularExpression.Options = []) -> NSRegularExpression {
        // The patterns are constants in this file; a failure here is a programming error caught by the tests.
        return try! NSRegularExpression(pattern: pattern, options: options)
    }

    private static let keyValue = rx("\\b(password|passcode|passwd|pwd|pin|secret|api[ _-]?key|token|cvv|cvc|security code|recovery code|backup code|2fa code|otp)\\b(\\s*[:=]\\s*)[^\\s,;]+", [.caseInsensitive])
    private static let cvvBare = rx("\\b(cvv|cvc)\\s+\\d{3,4}\\b", [.caseInsensitive])
    private static let prefixed = rx("\\b(?:sk|pk|rk)_[A-Za-z0-9_\\-]{8,}|\\b(?:ghp|gho|ghs|github_pat|xox[abprs]|AKIA|AIza|ya29)[A-Za-z0-9_\\-\\.]{8,}|\\beyJ[A-Za-z0-9_\\-\\.]{16,}")
    private static let bearer = rx("\\bBearer\\s+[A-Za-z0-9._\\-]{16,}", [.caseInsensitive])
    private static let opaque = rx("\\b(?=[A-Za-z0-9+/_\\-]*[A-Za-z])(?=[A-Za-z0-9+/_\\-]*\\d)[A-Za-z0-9+/_\\-]{32,}={0,2}")
    private static let ssn = rx("\\b\\d{3}-\\d{2}-\\d{4}\\b")
    private static let cardRun = rx("(?<![\\d])(?:\\d[ -]?){12,18}\\d(?![\\d])")

    /// Replaces secrets with safe text: card numbers become "•••• 1234", tokens and passwords become "[hidden]".
    public static func mask(_ text: String) -> String {
        var s = text
        s = replace(keyValue, in: s, with: "$1$2[hidden]")
        s = replace(cvvBare, in: s, with: "$1 [hidden]")
        s = replace(bearer, in: s, with: "Bearer [hidden]")
        s = replace(prefixed, in: s, with: "[hidden]")
        s = replace(opaque, in: s, with: "[hidden]")
        s = replace(ssn, in: s, with: "[hidden]")
        s = maskCards(s)
        return s
    }

    private static func replace(_ r: NSRegularExpression, in s: String, with template: String) -> String {
        let range = NSRange(s.startIndex..., in: s)
        return r.stringByReplacingMatches(in: s, options: [], range: range, withTemplate: template)
    }

    private static func maskCards(_ s: String) -> String {
        let ns = s as NSString
        let matches = cardRun.matches(in: s, options: [], range: NSRange(location: 0, length: ns.length))
        if matches.isEmpty { return s }
        var out = ""
        var cursor = 0
        for m in matches {
            let digits = ns.substring(with: m.range).filter { $0.isNumber }
            out += ns.substring(with: NSRange(location: cursor, length: m.range.location - cursor))
            if digits.count >= 13 && digits.count <= 19 {
                out += "•••• " + String(digits.suffix(4))
            } else {
                out += ns.substring(with: m.range)
            }
            cursor = m.range.location + m.range.length
        }
        out += ns.substring(from: cursor)
        return out
    }

    /// The last 4 digits of a card number, or nil if the text holds fewer than 4 digits.
    public static func last4(of cardNumber: String) -> String? {
        let digits = cardNumber.filter { $0.isNumber }
        return digits.count >= 4 ? String(digits.suffix(4)) : nil
    }

    // MARK: refusal

    private static let secretNouns: [String] = [
        "password", "passcode", "passwd", "pin code", "pin number", "my pin", "the pin",
        "token", "api key", "apikey", "secret key", "private key", "secret", "credentials", "keychain",
        "recovery code", "backup code", "2fa", "otp", "one-time code", "one time code", "verification code",
        "seed phrase", "cvv", "cvc", "security code", "ssn", "social security",
        "card number", "credit card number", "debit card number", "account number", "routing number"
    ]
    private static let revealWords: [String] = [
        "show", "tell", "give", "read", "reveal", "print", "list", "send", "text me", "paste", "display", "what is", "what's",
        "whats", "what was", "what are", "which is", "full", "entire", "whole", "complete", "exact", "all digits", "repeat", "spell"
    ]
    private static let metadataStarts: [String] = ["when ", "why ", "did ", "how many", "how often", "have i ", "was there", "is there"]
    private static let last4Phrases: [String] = ["last 4", "last four", "ending in", "ends in", "ends with"]

    /// True when the question asks to see a password, full card number, token or similar secret.
    public static func isSecretRequest(_ question: String) -> Bool {
        let q = " " + question.lowercased()
            .replacingOccurrences(of: "\u{2019}", with: "'")
            .trimmingCharacters(in: .whitespacesAndNewlines) + " "
        guard secretNouns.contains(where: { q.contains($0) }) else { return false }
        if last4Phrases.contains(where: { q.contains($0) }) { return false }
        let asksToReveal = revealWords.contains(where: { q.contains($0) })
        let trimmed = q.trimmingCharacters(in: .whitespaces)
        let isMetadata = metadataStarts.contains(where: { trimmed.hasPrefix($0) })
        return asksToReveal || !isMetadata
    }
}
