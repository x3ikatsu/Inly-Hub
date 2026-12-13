// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
import XCTest
@testable import RecordsCore

final class RecordsCoreTests: XCTestCase {
    private var answerer: ExtractiveAnswerer {
        ExtractiveAnswerer(index: LocalRecordsIndex(records: ExampleRecords.all))
    }

    private func answered(_ q: String, file: StaticString = #filePath, line: UInt = #line) -> Answer? {
        if case .answered(let a) = answerer.answer(q) { return a }
        XCTFail("expected an answer for: \(q)", file: file, line: line)
        return nil
    }

    // MARK: 1. answer with citation

    func testDomainPaymentAnswerCitesTheReceipt() {
        guard let a = answered("Where did I pay for my inlysi.us domain?") else { return }
        XCTAssertEqual(a.sources.first?.kind, .receipt)
        XCTAssertEqual(a.sources.first?.recordID, "example-receipt-registrar")
        XCTAssertTrue(a.plainText.contains("Example Registrar"), a.plainText)
        XCTAssertTrue(a.plainText.contains("$12.34"), a.plainText)
        XCTAssertTrue(a.plainText.contains("[1]"))
        XCTAssertTrue(a.sources.first?.isExample == true)
    }

    func testEveryClaimIsCitedAndCopiedFromItsSource() {
        guard let a = answered("How much did I pay for the inlysi.us domain and which card was it?") else { return }
        XCTAssertFalse(a.claims.isEmpty)
        let numbers = Set(a.sources.map { $0.number })
        for c in a.claims {
            XCTAssertTrue(numbers.contains(c.sourceNumber), "claim without a real source: \(c.text)")
            if !c.isLead {
                let src = a.sources.first { $0.number == c.sourceNumber }!
                XCTAssertTrue(src.excerpt.contains(c.text), "claim is not a line of its excerpt: \(c.text)")
            }
        }
    }

    func testSecondRecordsAreCitedWhenTheyAlsoAnswer() {
        guard let a = answered("When does my inlysi.us registration renew?") else { return }
        XCTAssertTrue(a.plainText.contains("Dec 9, 2027"), a.plainText)
        let email = a.sources.first { $0.kind == .email }
        XCTAssertNotNil(email)
        XCTAssertEqual(Set(a.claims.map { $0.sourceNumber }).isSubset(of: Set(a.sources.map { $0.number })), true)
    }

    func testStorageReceiptAnswer() {
        guard let a = answered("What did I pay for cloud storage?") else { return }
        XCTAssertEqual(a.sources.first?.recordID, "example-receipt-storage")
        XCTAssertTrue(a.plainText.contains("$9.99"))
    }

    func testRoomHistoryAnswer() {
        guard let a = answered("What did Marketing say about the new address in the room?") else { return }
        XCTAssertEqual(a.sources.first?.kind, .room)
    }

    // MARK: 2. I don't know

    func testNoAnswerSaysIDontKnow() {
        for q in ["How much did I pay for Hetzner hosting?",
                  "Who is my dentist?",
                  "What is the registered agent for Inly, Inc.?",
                  "Which bank holds the company account?",
                  "where did I pay for my example.org domain?"] {
            if case .unknown = answerer.answer(q) { continue }
            XCTFail("should not answer: \(q)")
        }
    }

    func testEmptyQuestionIsUnknown() {
        if case .unknown = answerer.answer("   ") { } else { XCTFail() }
        if case .unknown = answerer.answer("what is the?") { } else { XCTFail() }
    }

    func testThresholdControlsIDontKnow() {
        let strict = ExtractiveAnswerer(index: LocalRecordsIndex(records: ExampleRecords.all), threshold: 1.01)
        if case .unknown = strict.answer("Where did I pay for my inlysi.us domain?") { } else { XCTFail("a threshold above 1 can never be met") }
    }

    // MARK: 3. refusal

    func testSecretRequestsAreRefused() {
        for q in ["What is my Example Hosting password?",
                  "Show me my full card number",
                  "What's the API token for Example Hosting?",
                  "paste the access token here",
                  "give me the CVV for the Visa",
                  "read me my recovery code"] {
            if case .refused(let reason) = answerer.answer(q) {
                XCTAssertTrue(reason.contains("last 4"))
            } else { XCTFail("should refuse: \(q)") }
        }
    }

    func testOrdinaryQuestionsAboutSecretsTopicsAreNotRefused() {
        XCTAssertFalse(SecretGuard.isSecretRequest("Which card did I use for the inlysi.us domain?"))
        XCTAssertFalse(SecretGuard.isSecretRequest("When was my access token created?"))
        XCTAssertFalse(SecretGuard.isSecretRequest("What are the last 4 digits of the card number I used?"))
        XCTAssertTrue(SecretGuard.isSecretRequest("what is my password"))
    }

    func testRefusalNeverTouchesTheIndex() {
        struct Boom: RecordsIndex {
            var recordCount: Int { 0 }
            func search(_ question: String, limit: Int) -> [Retrieval] { XCTFail("searched on a refusal"); return [] }
        }
        if case .refused = ExtractiveAnswerer(index: Boom()).answer("what's my password") { } else { XCTFail() }
    }

    // MARK: 4. last-4 masking

    func testCardNumbersShowLast4AtMost() {
        XCTAssertEqual(SecretGuard.mask("Card: 4111 1111 1111 1234"), "Card: •••• 1234")
        XCTAssertEqual(SecretGuard.mask("Card 4111-1111-1111-9876 charged"), "Card •••• 9876 charged")
        XCTAssertEqual(SecretGuard.mask("Visa ending 0000"), "Visa ending 0000")
        XCTAssertEqual(SecretGuard.last4(of: "4111 1111 1111 1234"), "1234")
        XCTAssertNil(SecretGuard.last4(of: "12"))
    }

    func testPasswordsAndTokensAreHidden() {
        let m = SecretGuard.mask("password: hunter2hunter2 and token=sk_example_ABCDEFGH12345678 and Bearer abcdefghijklmnop1234 cvv 123")
        XCTAssertFalse(m.contains("hunter2"))
        XCTAssertFalse(m.contains("ABCDEFGH"))
        XCTAssertFalse(m.contains("abcdefghijklmnop"))
        XCTAssertFalse(m.contains("123"))
        XCTAssertTrue(m.contains("[hidden]"))
    }

    func testIndexedRecordsAndAnswersNeverHoldAFullNumberOrToken() {
        let index = LocalRecordsIndex(records: ExampleRecords.all)
        for hit in index.search("inlysi.us card paid", limit: 5) + index.search("access token", limit: 5) {
            let text = (hit.lines + [hit.record.body, hit.record.title]).joined(separator: "\n")
            XCTAssertFalse(text.contains("4000 0000 0000 0000"))
            XCTAssertFalse(text.contains("FAKEFAKE"))
        }
        guard let a = answered("Which card did I use for the inlysi.us domain?") else { return }
        XCTAssertTrue(a.plainText.contains("•••• 0000"), a.plainText)
        XCTAssertFalse(a.sources.map { $0.excerpt }.joined().contains("4000 0000"))
    }

    // MARK: index, embedding, folder

    func testEmbeddingPathKeepsTheSameAnswer() {
        let idx = LocalRecordsIndex(records: ExampleRecords.all, embedder: HashingEmbedder())
        if case .answered(let a) = ExtractiveAnswerer(index: idx).answer("Where did I pay for my inlysi.us domain?") {
            XCTAssertEqual(a.sources.first?.recordID, "example-receipt-registrar")
        } else { XCTFail() }
        let v = HashingEmbedder().embed("inlysi.us domain")
        XCTAssertEqual(v, HashingEmbedder().embed("inlysi.us domain"), "embeddings must be stable")
        XCTAssertEqual(Double(v.reduce(0) { $0 + $1 * $1 }), 1, accuracy: 0.001)
    }

    func testFolderRoundTripMasksOnDisk() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("records-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let rec = Record(id: "r1", kind: .receipt, date: RecordDate.day("2026-12-09")!, title: "Test receipt",
                         body: "Item: thing\nCard: 4000 0000 0000 0000\nPaid: $1.00")
        try RecordsFolder.save(rec, in: dir)
        let raw = try String(contentsOf: dir.appendingPathComponent("r1.txt"), encoding: .utf8)
        XCTAssertFalse(raw.contains("4000 0000"))
        XCTAssertTrue(raw.contains("•••• 0000"))
        let loaded = RecordsFolder.load(from: dir)
        XCTAssertEqual(loaded.count, 1)
        XCTAssertEqual(loaded[0].kind, .receipt)
        XCTAssertEqual(loaded[0].title, "Test receipt")
        XCTAssertEqual(loaded[0].dateText, "Dec 9, 2026")
    }

    /// The core must stay offline: no networking API may even be named in these files.
    func testCoreNamesNoNetworkingAPI() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/RecordsCore")
        let files = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasSuffix(".swift") }
        XCTAssertGreaterThanOrEqual(files.count, 6)
        let banned = ["URLSession", "URLRequest", "NWConnection", "CFNetwork", "import Network", "FoundationNetworking", "WebSocket", "http://", "https://"]
        for f in files {
            let text = try String(contentsOf: dir.appendingPathComponent(f), encoding: .utf8)
            for b in banned { XCTAssertFalse(text.contains(b), "\(f) names \(b)") }
        }
    }
}
