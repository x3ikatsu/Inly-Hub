import XCTest
@testable import InlySIRuntime

final class ConformanceTests: XCTestCase {
    private var vectors: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("TESTING/inly-si-runtime/vectors")
    }

    func testMatchingHash() throws {
        let bundle = vectors.appendingPathComponent("InlySIModel-toy-int4.bundle")
        let expected = try String(contentsOf: vectors.appendingPathComponent("expected_log_line.toy-int4.txt"), encoding: .utf8)
        let sha = String(expected.split(separator: "=").last ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let verdict = InlyBundleCheck.verify(bundle: bundle, expectedSHA256: sha)
        XCTAssertEqual(verdict.logLine, expected.trimmingCharacters(in: .whitespacesAndNewlines))
        XCTAssertTrue(verdict.loads)
    }

    func testFlippedByteRefuses() throws {
        for name in ["fp32", "int8", "int4"] {
            let source = vectors.appendingPathComponent("InlySIModel-toy-\(name).bundle")
            let copy = FileManager.default.temporaryDirectory.appendingPathComponent("inly-flip-\(name)-\(UUID().uuidString)")
            try FileManager.default.copyItem(at: source, to: copy)
            defer { try? FileManager.default.removeItem(at: copy) }
            let weights = copy.appendingPathComponent("model.safetensors")
            var bytes = try Data(contentsOf: weights)
            bytes[bytes.count / 2] ^= 0xFF
            try bytes.write(to: weights)
            let line = try String(contentsOf: vectors.appendingPathComponent("expected_log_line.toy-\(name).txt"), encoding: .utf8)
            let sha = String(line.split(separator: "=").last ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let verdict = InlyBundleCheck.verify(bundle: copy, expectedSHA256: sha)
            XCTAssertEqual(verdict, .refused(.checksumMismatch), name)
            XCTAssertEqual(verdict.logLine, "model=basic reason=checksum-mismatch", name)
        }
    }

    func testMismatchedHashRefuses() {
        let bundle = vectors.appendingPathComponent("InlySIModel-toy-int4.bundle")
        let verdict = InlyBundleCheck.verify(bundle: bundle, expectedSHA256: String(repeating: "ab", count: 32))
        XCTAssertEqual(verdict, .refused(.checksumMismatch))
        XCTAssertEqual(verdict.logLine, "model=basic reason=checksum-mismatch")
    }

    func testMissingHashRefuses() {
        let bundle = vectors.appendingPathComponent("InlySIModel-toy-int4.bundle")
        let verdict = InlyBundleCheck.verify(bundle: bundle, expectedSHA256: "")
        XCTAssertEqual(verdict, .refused(.missingHash))
        XCTAssertEqual(verdict.logLine, "model=basic reason=missing-hash")
        XCTAssertFalse(verdict.loads)
    }

    func testMissingBundleRefuses() {
        let verdict = InlyBundleCheck.verify(bundle: nil, expectedSHA256: String(repeating: "cd", count: 32))
        XCTAssertEqual(verdict, .refused(.bundleMissing))
        XCTAssertEqual(verdict.logLine, "model=basic reason=bundle-missing")
        let gone = vectors.appendingPathComponent("no-such-bundle")
        XCTAssertEqual(InlyBundleCheck.verify(bundle: gone, expectedSHA256: String(repeating: "cd", count: 32)), .refused(.bundleMissing))
    }

    func testRequiredFilesMustBeListed() throws {
        let source = vectors.appendingPathComponent("InlySIModel-toy-int4.bundle")
        for missing in ["config.json", "tokenizer.json", "model.safetensors"] {
            let copy = FileManager.default.temporaryDirectory.appendingPathComponent("inly-list-\(UUID().uuidString)")
            try FileManager.default.copyItem(at: source, to: copy)
            defer { try? FileManager.default.removeItem(at: copy) }
            let text = try String(contentsOf: copy.appendingPathComponent("CHECKSUMS.sha256"), encoding: .utf8)
            let kept = text.split(separator: "\n", omittingEmptySubsequences: false).filter { line in
                line.split(separator: " ", omittingEmptySubsequences: true).last.map(String.init) != missing
            }
            let body = kept.joined(separator: "\n")
            try body.write(to: copy.appendingPathComponent("CHECKSUMS.sha256"), atomically: true, encoding: .utf8)
            let sha = InlySHA256.hex(Data(body.utf8))
            XCTAssertEqual(InlyBundleCheck.verify(bundle: copy, expectedSHA256: sha), .refused(.checksumMismatch), missing)
        }
    }

    func testTokenizerMatchesVectors() throws {
        let tokenizer = try InlyTokenizer(json: Data(contentsOf: vectors.appendingPathComponent("toy_tokenizer.json")))
        let raw = try JSONSerialization.jsonObject(with: Data(contentsOf: vectors.appendingPathComponent("tokenizer_vectors.json"))) as! [String: Any]
        let encodes = raw["encode"] as! [[String: Any]]
        for item in encodes {
            let text = item["text"] as! String
            let pretokens = item["pretokens"] as! [String]
            let ids = (item["ids"] as! [NSNumber]).map(\.intValue)
            XCTAssertEqual(tokenizer.pretokenize(text), pretokens, text)
            XCTAssertEqual(tokenizer.encode(text), ids, text)
            let round = tokenizer.decode(ids)
            XCTAssertEqual(round, text)
        }
        let chats = raw["chat"] as! [[String: Any]]
        for chat in chats {
            let system = chat["system"] as? String
            let messages = (chat["messages"] as! [[Any]]).map { ($0[0] as! String, $0[1] as! String) }
            let ids = (chat["ids"] as! [NSNumber]).map(\.intValue)
            XCTAssertEqual(tokenizer.renderChat(messages: messages, system: system), ids)
        }
    }

    func testSamplingMatchesVectors() throws {
        let raw = try JSONSerialization.jsonObject(with: Data(contentsOf: vectors.appendingPathComponent("sampling_vectors.json"))) as! [String: Any]
        var rng = InlySplitMix64(seed: UInt64((raw["splitmix64_seed"] as! NSNumber).uint64Value))
        let expectedU64 = (raw["next_u64"] as! [String]).map { UInt64($0)! }
        for value in expectedU64 { XCTAssertEqual(rng.nextU64(), value) }
        rng = InlySplitMix64(seed: 1234)
        let expectedF = (raw["next_f64_first4"] as! [NSNumber]).map(\.doubleValue)
        for value in expectedF { XCTAssertEqual(rng.nextUnit(), value, accuracy: 1e-15) }
        let logits = (raw["logits"] as! [NSNumber]).map { Float(truncating: $0) }
        for item in raw["cases"] as! [[String: Any]] {
            let token = InlySampler.token(
                logits: logits,
                temperature: (item["temperature"] as! NSNumber).doubleValue,
                topP: (item["top_p"] as! NSNumber).doubleValue,
                u: (item["u"] as! NSNumber).doubleValue
            )
            XCTAssertEqual(token, (item["token"] as! NSNumber).intValue)
        }
    }

    func testDequantAndLogits() throws {
        let expected = try JSONSerialization.jsonObject(with: Data(contentsOf: vectors.appendingPathComponent("toy.expected.json"))) as! [String: Any]
        let ids = (expected["input_ids"] as! [NSNumber]).map(\.intValue)
        let hashes = expected["dequant_sha256_of_le_f32"] as! [String: [String: String]]
        let generations = expected["generations"] as! [String: [String: Any]]
        for name in ["fp32", "int8", "int4"] {
            let model = try load(name, ids: ids)
            if let table = hashes[name] {
                for (tensor, digest) in table {
                    XCTAssertEqual(model.dequantHex()[tensor], digest, "\(name) \(tensor)")
                }
            }
            var cache = InlyModel.Cache(model.config)
            let logits = try model.forward(ids, cache: &cache)
            let reference = try referenceLogits(name)
            XCTAssertEqual(logits.count, reference.count)
            var worst: Float = 0
            for (row, expectedRow) in zip(logits, reference) {
                for (got, want) in zip(row, expectedRow) { worst = max(worst, abs(got - want)) }
            }
            XCTAssertLessThanOrEqual(worst, 1e-4, "\(name) logits \(worst)")
            let greedy = generations[name]!["greedy"] as! [NSNumber]
            XCTAssertEqual(try model.greedy(prompt: ids, count: 16), greedy.map(\.intValue), name)
            for key in ["sampled_T0.8_p0.9", "sampled_T1.0_p1.0"] {
                let seed = (generations[name]![key + "_seed"] as! NSNumber).uint64Value
                let want = (generations[name]![key] as! [NSNumber]).map(\.intValue)
                let temperature = key.contains("0.8") ? 0.8 : 1.0
                let topP = key.contains("0.9") ? 0.9 : 1.0
                XCTAssertEqual(try model.sample(prompt: ids, count: 16, temperature: temperature, topP: topP, seed: seed), want, "\(name) \(key)")
            }
        }
    }

    private func load(_ name: String, ids: [Int]) throws -> InlyModel {
        let bundle = vectors.appendingPathComponent("InlySIModel-toy-\(name).bundle")
        let line = try String(contentsOf: vectors.appendingPathComponent("expected_log_line.toy-\(name).txt"), encoding: .utf8)
        let sha = String(line.split(separator: "=").last!).trimmingCharacters(in: .whitespacesAndNewlines)
        let verdict = InlyBundleCheck.verify(bundle: bundle, expectedSHA256: sha)
        guard case .verified(let verified) = verdict else {
            XCTFail(verdict.logLine)
            throw InlyLoadError.loadFailed
        }
        return try InlyModel(verified: verified)
    }

    private func referenceLogits(_ name: String) throws -> [[Float]] {
        let file = try InlySafetensors.read(Data(contentsOf: vectors.appendingPathComponent("toy.expected.safetensors")))
        let key = name == "fp32" ? "fp32.logits" : "\(name).logits"
        guard let tensor = file.tensors[key] else { throw InlyLoadError.tensorInvalid }
        let flat = try InlySafetensors.f32(tensor)
        let cols = tensor.shape[1]
        return stride(from: 0, to: flat.count, by: cols).map { Array(flat[$0..<($0 + cols)]) }
    }
}
