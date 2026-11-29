import Foundation

/// inly-bpe-v1. A trained bundle has 32,000 ids. Special ids are never produced from user text.
/// The chat template is fixed below. The file cannot replace it with Jinja.
public struct InlyTokenizer: Sendable {
    public let vocabSize: Int
    public let byteOffset: Int
    public let mergeOffset: Int
    public let defaultSystem: String
    public let bos: Int
    public let eos: Int
    public let pad: Int
    public let endOfTurn: Int
    public let systemID: Int
    public let userID: Int
    public let assistantID: Int

    private let merges: [(Int, Int)]
    private let rank: [Pair: Int]
    private let tokenBytes: [[UInt8]?]
    private let specialContent: [Int: String]

    public init(json: Data) throws {
        guard let root = try JSONSerialization.jsonObject(with: json) as? [String: Any],
              root["format"] as? String == "inly-bpe-v1",
              root["pretokenizer"] as? String == "inly-pretok-v1",
              let vocab = root["vocab_size"] as? Int,
              let byteOffset = root["byte_offset"] as? Int,
              let mergeOffset = root["merge_offset"] as? Int,
              let mergeRows = root["merges"] as? [Any],
              let specials = root["special_tokens"] as? [[String: Any]],
              let chat = root["chat"] as? [String: Any],
              let system = chat["default_system"] as? String else {
            throw InlyLoadError.configInvalid
        }
        var merges: [(Int, Int)] = []
        for row in mergeRows {
            guard let pair = row as? [Any], pair.count == 2,
                  let a = pair[0] as? Int ?? (pair[0] as? NSNumber)?.intValue,
                  let b = pair[1] as? Int ?? (pair[1] as? NSNumber)?.intValue else {
                throw InlyLoadError.configInvalid
            }
            merges.append((a, b))
        }
        guard mergeOffset + merges.count == vocab else { throw InlyLoadError.configInvalid }
        var rank: [Pair: Int] = [:]
        var bytes: [[UInt8]?] = Array(repeating: nil, count: vocab)
        for value in 0..<256 { bytes[byteOffset + value] = [UInt8(value)] }
        for (index, pair) in merges.enumerated() {
            let id = mergeOffset + index
            rank[Pair(pair.0, pair.1)] = id
            guard let left = bytes[pair.0], let right = bytes[pair.1] else { throw InlyLoadError.configInvalid }
            bytes[id] = left + right
        }
        var specialContent: [Int: String] = [:]
        for item in specials {
            guard let id = item["id"] as? Int ?? (item["id"] as? NSNumber)?.intValue,
                  let content = item["content"] as? String else { throw InlyLoadError.configInvalid }
            specialContent[id] = content
        }
        guard Self.fixed(chat["bos"], 1), Self.fixed(chat["eos"], 2), Self.fixed(chat["pad"], 0),
              Self.fixed(chat["end_of_turn"], 6), Self.fixed(chat["system"], 3),
              Self.fixed(chat["user"], 4), Self.fixed(chat["assistant"], 5) else {
            throw InlyLoadError.configInvalid
        }
        self.vocabSize = vocab
        self.byteOffset = byteOffset
        self.mergeOffset = mergeOffset
        self.defaultSystem = system
        self.bos = 1
        self.eos = 2
        self.pad = 0
        self.endOfTurn = 6
        self.systemID = 3
        self.userID = 4
        self.assistantID = 5
        self.merges = merges
        self.rank = rank
        self.tokenBytes = bytes
        self.specialContent = specialContent
    }

    public func pretokenize(_ text: String) -> [String] {
        let chars = Array(text.unicodeScalars)
        let n = chars.count
        var out: [String] = []
        var i = 0
        while i < n {
            let j = (chars[i] == " ") ? i + 1 : i
            if j < n, isLetter(chars[j]) {
                var k = j
                while k < n, isLetter(chars[k]) { k += 1 }
                out.append(String(String.UnicodeScalarView(chars[i..<k])))
                i = k
                continue
            }
            if j < n, isNumber(chars[j]) {
                out.append(String(String.UnicodeScalarView(chars[i..<(j + 1)])))
                i = j + 1
                continue
            }
            if j < n, !isSpace(chars[j]) {
                var k = j
                while k < n, !isSpace(chars[k]), !isLetter(chars[k]), !isNumber(chars[k]) { k += 1 }
                out.append(String(String.UnicodeScalarView(chars[i..<k])))
                i = k
                continue
            }
            var k = i
            while k < n, isSpace(chars[k]) { k += 1 }
            if k == n {
                out.append(String(String.UnicodeScalarView(chars[i..<k])))
                i = k
            } else if k - i > 1 {
                out.append(String(String.UnicodeScalarView(chars[i..<(k - 1)])))
                i = k - 1
            } else {
                out.append(String(String.UnicodeScalarView(chars[i..<k])))
                i = k
            }
        }
        return out
    }

    /// Plain text. Never emits a special id.
    public func encode(_ text: String) -> [Int] {
        var ids: [Int] = []
        for piece in pretokenize(text) {
            let raw = Array(piece.utf8).map { byteOffset + Int($0) }
            ids.append(contentsOf: bpe(raw))
        }
        return ids
    }

    public func decode(_ ids: [Int], skipSpecial: Bool = true) -> String {
        var bytes = [UInt8]()
        for id in ids {
            if specialContent[id] != nil {
                if !skipSpecial, let content = specialContent[id] {
                    bytes.append(contentsOf: Array(content.utf8))
                }
            } else if id >= 0, id < tokenBytes.count, let piece = tokenBytes[id] {
                bytes.append(contentsOf: piece)
            }
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    /// `<bos><system>\n{system}<end>\n<user>\n…<end>\n<assistant>\n…<end>`. Special ids: bos 1, eos 2, pad 0, end 6.
    public func renderChat(messages: [(String, String)], system: String? = nil, addGenerationPrompt: Bool = true) -> [Int] {
        let systemText = (system?.isEmpty == false) ? system! : defaultSystem
        var ids = [bos, systemID] + encode("\n" + systemText) + [endOfTurn] + encode("\n")
        for (role, text) in messages {
            let header = role == "user" ? userID : assistantID
            ids += [header] + encode("\n" + text) + [endOfTurn] + encode("\n")
        }
        if addGenerationPrompt {
            ids += [assistantID] + encode("\n")
        }
        return ids
    }

    private func bpe(_ start: [Int]) -> [Int] {
        var ids = start
        while ids.count > 1 {
            var best = Int.max
            for index in 0..<(ids.count - 1) {
                if let id = rank[Pair(ids[index], ids[index + 1])] { best = min(best, id) }
            }
            if best == Int.max { break }
            let pair = merges[best - mergeOffset]
            var out: [Int] = []
            var index = 0
            while index < ids.count {
                if index + 1 < ids.count, ids[index] == pair.0, ids[index + 1] == pair.1 {
                    out.append(best)
                    index += 2
                } else {
                    out.append(ids[index])
                    index += 1
                }
            }
            ids = out
        }
        return ids
    }

    /// Missing means the id fixed in code. A different id is refused.
    private static func fixed(_ value: Any?, _ id: Int) -> Bool {
        guard let value else { return true }
        if let n = value as? Int { return n == id }
        if let n = value as? NSNumber { return n.intValue == id }
        return false
    }

    private func isLetter(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
             .nonspacingMark, .spacingMark, .enclosingMark:
            return true
        default:
            return false
        }
    }

    private func isNumber(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .decimalNumber, .letterNumber, .otherNumber:
            return true
        default:
            return false
        }
    }

    private func isSpace(_ scalar: Unicode.Scalar) -> Bool {
        let value = scalar.value
        if (0x09...0x0D).contains(value) || value == 0x20 || value == 0x85 || value == 0xA0 || value == 0x1680 {
            return true
        }
        if (0x2000...0x200A).contains(value) { return true }
        return value == 0x2028 || value == 0x2029 || value == 0x202F || value == 0x205F || value == 0x3000
    }
}

private struct Pair: Hashable {
    var a: Int
    var b: Int
    init(_ a: Int, _ b: Int) { self.a = a; self.b = b }
}
