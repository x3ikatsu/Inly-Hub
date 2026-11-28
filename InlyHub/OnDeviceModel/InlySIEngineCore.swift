// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Retired loader kept so the Admin target still builds. Not the public Inly SI engine.
// Public Inly SI is IBM Granite 4.0 Micro on this iPhone, then rule-based Basic.
// Loads a bundled model from InlySIModel.bundle. Nothing leaves this iPhone.

#if canImport(MLX)
import Foundation
import MLX
import MLXNN

nonisolated enum InlySIPersona {
    /// Same text the offline probe was trained with (Tools/InlySIProbe/common.py). Keep them identical.
    static let mlx = "You are Inly SI, a private companion that runs only on this iPhone. "
        + "Answer the newest message directly in one to three short sentences of plain words. "
        + "Give one concrete next step when it fits. "
        + "If the message is missing details you need, ask one short question instead of guessing. "
        + "Never invent facts about the user. No lists, no emoji. Do not diagnose or give medical advice."

    static func chat(system: String, turns: [(user: Bool, text: String)], message: String) -> String {
        var s = "<|im_start|>system\n" + system + "<|im_end|>\n"
        for t in turns {
            s += "<|im_start|>" + (t.user ? "user" : "assistant") + "\n" + t.text + "<|im_end|>\n"
        }
        s += "<|im_start|>user\n" + message + "<|im_end|>\n<|im_start|>assistant\n<think>\n\n</think>\n\n"
        return s
    }

    /// The fixed probe text (persona + newest message), as in the paper's fixed probe prompt.
    static func probe(_ message: String) -> String { chat(system: mlx, turns: [], message: message) }
}

actor InlySIEngineCore {
    static let shared = InlySIEngineCore()

    private var model: InlySIQwen3?
    private var tokenizer: InlySITokenizer?
    private var probe: InlySIValueProbe?
    private(set) var loadError: String?
    private(set) var loadMs: Double = 0

    static var bundleURL: URL? { Bundle.main.url(forResource: "InlySIModel", withExtension: "bundle") }
    static var isBundled: Bool {
        guard let u = bundleURL else { return false }
        return FileManager.default.fileExists(atPath: u.appendingPathComponent("model.safetensors").path)
            && FileManager.default.fileExists(atPath: u.appendingPathComponent("value_probe.f16").path)
    }

    var isLoaded: Bool { model != nil && tokenizer != nil && probe != nil }
    var probeMeta: InlySIValueProbe.Meta? { probe?.meta }

    func load(from directory: URL? = nil) async -> Bool {
        if isLoaded { return true }
        guard let dir = directory ?? Self.bundleURL else { loadError = "model not bundled"; return false }
        let start = Date()
        do {
            Memory.cacheLimit = 64 * 1024 * 1024
            #if !INLY_ADMIN
            // v2r2 is applied only when this returns the adapter file. Otherwise the base weights load alone.
            _ = await InlySIGraniteDense.adapterToApply(in: dir)
            #endif
            tokenizer = try InlySITokenizer(url: dir.appendingPathComponent("tokenizer.json"))
            probe = try InlySIValueProbe(directory: dir)
            model = try InlySIQwen3.load(directory: dir)
            loadMs = Date().timeIntervalSince(start) * 1000
            return true
        } catch {
            loadError = String(describing: error)
            model = nil
            return false
        }
    }

    func unload() {
        model = nil
        Memory.clearCache()
    }

    /// Probe score V(s0) for a message, or nil if the engine isn't loaded.
    func score(_ message: String) -> Float? {
        guard let model, let tokenizer, let probe else { return nil }
        let ids = tokenizer.encode(InlySIPersona.probe(message))
        return probe.score(model.hiddenState(ids, blocks: probe.meta.layer))
    }

    func encode(_ text: String) -> [Int] { tokenizer?.encode(text) ?? [] }

    /// Generation only. The gate (crisis, racism rule, probe) has already run on the main actor.
    func generate(
        system: String,
        turns: [(user: Bool, text: String)],
        message: String,
        maxTokens: Int = 160,
        temperature: Float = 0.7,
        topP: Float = 0.9,
        onText: @Sendable (String) -> Void
    ) -> (text: String, firstTokenMs: Double, tokens: Int, tokensPerSecond: Double, peakMemoryMB: Double)? {
        guard let model, let tokenizer else { return nil }
        let t0 = Date()
        let prompt = tokenizer.encode(InlySIPersona.chat(system: system, turns: turns, message: message))
        let cache = model.makeCache()
        var logits = model.logits(MLXArray(prompt.map { Int32($0) }).reshaped(1, prompt.count), cache: cache)
        var out: [Int] = []
        var firstMs = 0.0
        var genStart = Date()
        while out.count < maxTokens {
            let next = InlySISampler.sample(logits[0, logits.dim(1) - 1], temperature: temperature, topP: topP)
            if out.isEmpty { firstMs = Date().timeIntervalSince(t0) * 1000; genStart = Date() }
            if next == tokenizer.imEnd || next == tokenizer.endOfText { break }
            out.append(next)
            if out.count % 4 == 0 { onText(tokenizer.decode(out)) }
            logits = model.logits(MLXArray([Int32(next)]).reshaped(1, 1), cache: cache)
        }
        let genSec = max(Date().timeIntervalSince(genStart), 0.001)
        return (tokenizer.decode(out), firstMs, out.count, Double(max(out.count - 1, 0)) / genSec,
                Double(Memory.peakMemory) / 1_048_576)
    }

    func resetPeak() { Memory.peakMemory = 0 }
    func peakMB() -> Double { Double(Memory.peakMemory) / 1_048_576 }
    func activeMB() -> Double { Double(Memory.activeMemory) / 1_048_576 }
}
#endif
