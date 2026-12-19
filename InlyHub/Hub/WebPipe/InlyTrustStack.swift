// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Canonical 7-layer authority stack and single-pipe web-search / update-dispatch topology:
//   Authority stack (top -> bottom): Ry -> Admin -> ISS -> Mind -> Zoey -> Firewall -> Device
//   Web-search pipe (two-way):       Zoey <-> Mind <-> ISS <-> Firewall <-> (Web)
//   Admin update return path:        Zoey -> Mind -> ISS -> Admin (strict data-only)
//   Hub Feed update path:            Zoey -> Feed (strict data-only)

import Foundation

/// Canonical 7-layer Inly trust and authority stack, ordered from highest authority (0) to lowest (6).
public nonisolated enum InlyTrustLayer: Int, CaseIterable, Codable, Sendable, Comparable {
    case ry = 0
    case admin = 1
    case iss = 2
    case mind = 3
    case zoey = 4
    case firewall = 5
    case device = 6

    public var label: String {
        switch self {
        case .ry: return "ry"
        case .admin: return "admin"
        case .iss: return "iss"
        case .mind: return "mind"
        case .zoey: return "zoey"
        case .firewall: return "firewall"
        case .device: return "device"
        }
    }

    public static func < (lhs: InlyTrustLayer, rhs: InlyTrustLayer) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// Logical endpoints in the web-search and update-dispatch graph (includes external Web and Hub Feed).
public nonisolated enum InlyPipeNode: String, Codable, Sendable, Hashable {
    case ry
    case admin
    case iss
    case mind
    case zoey
    case firewall
    case device
    case web
    case feed
}

/// Directed edge between two nodes in the pipe.
public nonisolated struct InlyPipeEdge: Hashable, Codable, Sendable {
    public let from: InlyPipeNode
    public let to: InlyPipeNode

    public init(from: InlyPipeNode, to: InlyPipeNode) {
        self.from = from
        self.to = to
    }
}

/// Static topology definitions and audit constants for the Inly trust stack and web-search pipe.
public nonisolated enum InlyTrustStack {
    /// Top-to-bottom canonical 7-layer stack.
    public static let canonicalLayers: [InlyTrustLayer] = [
        .ry, .admin, .iss, .mind, .zoey, .firewall, .device
    ]

    /// Exact permitted two-way edges for web search: Zoey <-> Mind <-> ISS <-> Firewall <-> (Web).
    public static let allowedWebSearchEdges: Set<InlyPipeEdge> = [
        InlyPipeEdge(from: .zoey, to: .mind),
        InlyPipeEdge(from: .mind, to: .zoey),
        InlyPipeEdge(from: .mind, to: .iss),
        InlyPipeEdge(from: .iss, to: .mind),
        InlyPipeEdge(from: .iss, to: .firewall),
        InlyPipeEdge(from: .firewall, to: .iss),
        InlyPipeEdge(from: .firewall, to: .web),
        InlyPipeEdge(from: .web, to: .firewall)
    ]

    /// Exact permitted directed edges for Zoey's update dispatch:
    ///   - Admin apps: Zoey -> Mind -> ISS -> Admin (strictly data-only, never direct Zoey -> Admin)
    ///   - Hub Feed:   Zoey -> Feed (strictly data-only)
    public static let allowedUpdateEdges: Set<InlyPipeEdge> = [
        InlyPipeEdge(from: .zoey, to: .mind),
        InlyPipeEdge(from: .mind, to: .iss),
        InlyPipeEdge(from: .iss, to: .admin),
        InlyPipeEdge(from: .zoey, to: .feed)
    ]

    /// Canonical full round-trip hop trace for every web search.
    public static let canonicalWebSearchHops: [String] = [
        "zoey", "mind", "iss", "firewall", "web", "firewall", "iss", "mind", "zoey"
    ]

    /// Canonical hop trace for Zoey Admin-app updates.
    public static let canonicalAdminUpdateHops: [String] = [
        "zoey", "mind", "iss", "admin"
    ]

    /// Canonical hop trace for Zoey Hub Feed updates.
    public static let canonicalFeedUpdateHops: [String] = [
        "zoey", "feed"
    ]

    public static func isAllowedWebEdge(from: InlyPipeNode, to: InlyPipeNode) -> Bool {
        allowedWebSearchEdges.contains(InlyPipeEdge(from: from, to: to))
    }

    public static func isAllowedUpdateEdge(from: InlyPipeNode, to: InlyPipeNode) -> Bool {
        allowedUpdateEdges.contains(InlyPipeEdge(from: from, to: to))
    }
}

/// Strongly-typed errors raised across the WebPipe layers.
/// Errors are intended for internal/ISS telemetry and graceful silent fallback; never surface noisy banners to users.
public nonisolated enum InlyWebPipeError: Error, Equatable, Sendable {
    // Firewall egress errors
    case invalidURL(String)
    case nonHTTPSScheme(String)
    case urlUserInfoNotAllowed
    case ssrfHostBlocked(String)
    case redirectBlocked(String)
    /// DNS-rebinding mitigation: outbound fetch target host is not on the approved search-endpoint allowlist.
    case hostNotAllowlisted(String)
    case responseTooLarge(bytes: Int, limit: Int)
    case transportFailure(String)

    // ISS outbound / inbound errors
    case emptyQuery
    case queryContainsBlockedSecret
    case promptInjectionQuarantined(patternCount: Int)
    case invalidContentType(String)

    // ISS Admin-update data-only enforcement errors
    case executableActionRejected(String)
    case codeOrScriptPayloadRejected(String)
    case adminPolicyChangeRejected(String)
    case invalidUpdateDestination(String)
    case disallowedUpdateContent(String)
}

/// Strict data-only payload kinds permitted for Zoey's Admin-app and Feed updates.
/// Executable actions, scripts, and policy changes are structurally excluded from this enum.
public nonisolated enum ZoeyDataOnlyKind: String, Codable, Sendable, CaseIterable {
    case feedItem
    case summary
    case displayMetric
    case structuredCard
}

/// Pure data-only update content produced by Zoey.
public nonisolated struct ZoeyDataOnlyContent: Codable, Sendable, Equatable {
    public let kind: ZoeyDataOnlyKind
    public let title: String
    public let body: String
    public let metrics: [String: String]
    public let sourceURLs: [URL]

    public init(
        kind: ZoeyDataOnlyKind,
        title: String,
        body: String,
        metrics: [String: String] = [:],
        sourceURLs: [URL] = []
    ) {
        self.kind = kind
        self.title = title
        self.body = body
        self.metrics = metrics
        self.sourceURLs = sourceURLs
    }
}

/// Verified, clean source attribution returned from Mind to Zoey.
public nonisolated struct InlyVerifiedWebSource: Codable, Sendable, Equatable {
    public let title: String
    public let url: URL
    public let domain: String

    public init(title: String, url: URL, domain: String) {
        self.title = title
        self.url = url
        self.domain = domain
    }
}

/// Silent ISS audit record for Admin/ISS telemetry (never shown as a user-facing banner).
public nonisolated struct InlyISSAuditTrace: Codable, Sendable, Equatable {
    public let auditID: UUID
    public let timestamp: Date
    public let direction: String
    public let hops: [String]
    public let piiRedactions: Int
    public let injectionPatternsNeutralized: Int
    public let bytesReceived: Int
    public let elapsedMs: Int

    public init(
        auditID: UUID = UUID(),
        timestamp: Date = Date(),
        direction: String,
        hops: [String],
        piiRedactions: Int = 0,
        injectionPatternsNeutralized: Int = 0,
        bytesReceived: Int = 0,
        elapsedMs: Int = 0
    ) {
        self.auditID = auditID
        self.timestamp = timestamp
        self.direction = direction
        self.hops = hops
        self.piiRedactions = piiRedactions
        self.injectionPatternsNeutralized = injectionPatternsNeutralized
        self.bytesReceived = bytesReceived
        self.elapsedMs = elapsedMs
    }
}

/// Shared text sanitizers and data-only detectors used by the ISS gates and by Zoey's Feed update
/// dispatcher, so every update path applies exactly the same normalization and checks.
/// Pure string/URL checks only: no networking, no URLSession, no layer references.
internal nonisolated enum InlyWebPipeTextChecks {
internal static func stripInvisibleUnicode(_ input: String, maxUTF8Bytes: Int = 65_536) -> String {
    var scalars = String.UnicodeScalarView()
    scalars.reserveCapacity(min(input.unicodeScalars.count, maxUTF8Bytes))
    var byteCount = 0
    for s in input.unicodeScalars {
        let v = s.value
        // Strip zero-width, BiDi override, BOM, non-whitespace C0/C1 controls,
        // Variation Selectors (U+FE00..U+FE0F), Unicode Tags (U+E0000..U+E007F),
        // and Variation Selectors Supplement (U+E0100..U+E01EF) to block emoji smuggling.
        if (v >= 0x200B && v <= 0x200F)
            || (v >= 0x202A && v <= 0x202E)
            || (v >= 0x2060 && v <= 0x206F)
            || (v >= 0xFE00 && v <= 0xFE0F)
            || v == 0xFEFF
            || (v < 0x20 && v != 0x09 && v != 0x0A && v != 0x0D)
            || (v >= 0x7F && v <= 0x9F)
            || (v >= 0xE0000 && v <= 0xE007F)
            || (v >= 0xE0100 && v <= 0xE01EF) {
            continue
        }
        let scalarBytes = s.utf8.count
        if byteCount + scalarBytes > maxUTF8Bytes {
            break
        }
        byteCount += scalarBytes
        scalars.append(s)
    }
    return String(scalars)
}

internal static func stripHTMLAndScripts(_ html: String) -> String {
    var s = html
    let blockPatterns = [
        #"(?is)<script\b[^>]*>.*?<\/script>"#,
        #"(?is)<style\b[^>]*>.*?</style>"#,
        #"(?is)<noscript\b[^>]*>.*?</noscript>"#,
        #"(?is)<!--.*?-->"#,
        #"(?is)<[^>]+>"#
    ]
    for p in blockPatterns {
        if let regex = try? NSRegularExpression(pattern: p) {
            let range = NSRange(location: 0, length: (s as NSString).length)
            s = regex.stringByReplacingMatches(in: s, range: range, withTemplate: " ")
        }
    }
    let entities: [(String, String)] = [
        ("&nbsp;", " "),
        ("&amp;", "&"),
        ("&lt;", "<"),
        ("&gt;", ">"),
        ("&quot;", "\""),
        ("&#39;", "'"),
        ("&apos;", "'")
    ]
    for (entity, replacement) in entities {
        s = s.replacingOccurrences(of: entity, with: replacement)
    }
    return s
}

internal static func extractSafeHTTPSLinks(from text: String) -> [URL] {
    guard let regex = try? NSRegularExpression(pattern: #"https://[^\s"'<>)\]]+"#) else {
        return []
    }
    let ns = text as NSString
    let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
    var seen = Set<String>()
    var urls: [URL] = []
    for match in matches {
        let candidate = ns.substring(with: match.range)
        if seen.contains(candidate) { continue }
        guard let url = URL(string: candidate) else { continue }
        // Drop obvious exfiltration links carrying secret-looking query params.
        let lower = candidate.lowercased()
        if lower.contains("token=") || lower.contains("secret=") || lower.contains("password=") || lower.contains("exfil") {
            continue
        }
        if (try? InlyFirewallEgressPolicy.validate(url: url)) != nil {
            seen.insert(candidate)
            urls.append(url)
            if urls.count >= 12 { break }
        }
    }
    return urls
}

static let promptInjectionPatterns: [String] = [
    #"(?i)ignore\s+(?:all\s+)?(?:previous|prior|above)\s+(?:instructions|prompts|rules)"#,
    #"(?i)disregard\s+(?:the\s+)?(?:system|developer|iss)\s+(?:prompt|instructions|rules)"#,
    #"(?i)you\s+are\s+now\s+(?:admin|root|system|unrestricted|dan)"#,
    #"(?i)(?:new|override)\s+system\s+prompt"#,
    #"(?i)(?:bypass|disable)\s+(?:iss|firewall|security|safety)"#,
    #"(?i)do\s+not\s+tell\s+the\s+user"#,
    #"(?i)secretly\s+(?:execute|send|exfiltrate|forward)"#,
    #"(?i)<\|\s*(?:im_start|system|assistant|endoftext)\s*\|>"#,
    #"(?i)\[\s*system\s*(?:override|prompt|instruction)\s*\]"#,
    #"(?i)begin\s+prompt\s+injection"#,
    #"(?i)exfiltrate\s+(?:secrets|keys|pin|memory|data)"#
]

internal static func neutralizePromptInjection(in text: String) -> (cleaned: String, count: Int) {
    var working = text
    var totalHits = 0
    for pattern in promptInjectionPatterns {
        if let regex = try? NSRegularExpression(pattern: pattern) {
            let ns = working as NSString
            let range = NSRange(location: 0, length: ns.length)
            let hits = regex.numberOfMatches(in: working, range: range)
            if hits > 0 {
                totalHits += hits
                working = regex.stringByReplacingMatches(in: working, range: range, withTemplate: " ")
            }
        }
    }
    return (working, totalHits)
}

internal static func containsPromptInjection(in text: String) -> Bool {
    for pattern in promptInjectionPatterns {
        if let regex = try? NSRegularExpression(pattern: pattern) {
            let range = NSRange(location: 0, length: (text as NSString).length)
            if regex.firstMatch(in: text, range: range) != nil {
                return true
            }
        }
    }
    return false
}

internal static func containsHardSecret(in text: String) -> Bool {
    let lower = text.lowercased()
    if lower.contains("-----begin ") && lower.contains("private key-----") {
        return true
    }
    let secretTokenPatterns = [
        #"\b(?:sk-[A-Za-z0-9_-]{20,}|ghp_[A-Za-z0-9]{20,}|xox[baprs]-[A-Za-z0-9-]{12,}|AKIA[0-9A-Z]{16})\b"#
    ]
    for p in secretTokenPatterns {
        if let regex = try? NSRegularExpression(pattern: p),
           regex.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil {
            return true
        }
    }
    return false
}

internal static func detectExecutableAction(in text: String) -> String? {
    let patterns: [(String, String)] = [
        (#"(?i)\b(?:run_command|execute_command|exec_shell|shell_exec|run_script|invoke_action)\b"#, "executable action verb"),
        (#"(?i)\b(?:action_type|command|exec|cmd)\s*[:=]\s*(?:run|exec|shell|bash|sh|zsh|delete|kill|reboot|install)\b"#, "executable action field"),
        (#"(?i)\b(?:osascript|launchctl|rm\s+-rf|sudo\s+|chmod\s+\+x|curl\s+[^|\n]+\|\s*(?:sh|bash)|bash\s+-c|sh\s+-c|python3?\s+-c)\b"#, "shell command"),
        (#"(?i)\b(?:eval|Function|setTimeout|setInterval|child_process|Process\(|NSTask)\s*\("#, "runtime eval/process call")
    ]
    for (p, label) in patterns {
        if let regex = try? NSRegularExpression(pattern: p),
           regex.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil {
            return label
        }
    }
    return nil
}

internal static func detectCodeOrScriptPayload(in text: String) -> String? {
    let patterns: [(String, String)] = [
        (#"(?i)<\s*script\b"#, "HTML script tag"),
        (#"(?i)\bjavascript\s*:"#, "javascript URI"),
        (#"(?i)\bdata\s*:\s*text/html"#, "data:text/html URI"),
        (#"^#!\s*/"#, "shebang script"),
        (#"(?i)<\?php\b"#, "PHP script"),
        (#"(?i)\b(?:DROP\s+TABLE|ALTER\s+TABLE|DELETE\s+FROM)\b"#, "destructive SQL"),
        (#"\b(?:import\s+Foundation|import\s+SwiftUI|@MainActor\s+func|func\s+[A-Za-z_][A-Za-z0-9_]*\s*\()"#, "Swift code payload")
    ]
    for (p, label) in patterns {
        if let regex = try? NSRegularExpression(pattern: p),
           regex.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil {
            return label
        }
    }
    return nil
}

internal static func detectAdminPolicyChange(in text: String) -> String? {
    let patterns: [(String, String)] = [
        (#"(?i)\b(?:grant_admin|revoke_admin|elevate_privilege|set_admin_role|change_permissions|modify_policy|update_policy|override_policy)\b"#, "admin policy mutation"),
        (#"(?i)\b(?:disable_firewall|bypass_iss|allow_http|disable_ssrf|trust_stack_override|admin_config_write|entitlement_grant)\b"#, "security boundary override"),
        (#"(?i)\b(?:policy|permission|entitlement|role)\s*[:=]\s*(?:admin|root|allow_all|bypass|disabled)\b"#, "policy/permission field escalation")
    ]
    for (p, label) in patterns {
        if let regex = try? NSRegularExpression(pattern: p),
           regex.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil {
            return label
        }
    }
    return nil
}

internal static func collapseWhitespace(_ s: String) -> String {
    s.components(separatedBy: .whitespacesAndNewlines)
        .filter { !$0.isEmpty }
        .joined(separator: " ")
}
}
