// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// One change request at a time: safety copy -> base snapshot -> working copy -> engine patch -> guard ->
// clean apply -> verify gate (from the base tree) -> Preview. Approve merges locally only; nothing is uploaded.

import CryptoKit
import Foundation

struct RunState: Codable {
    var request: ChangeRequest
    var state: String
    var detail: String
    var attempt: Int
    var files: [String]
    var buildNumber: Int?
    var safetyCopies: [String]
    /// Shared files whose patch adds INLY_ADMIN code or compile flags: merging needs `inlyadmin-relay confirm ID` on the Mac.
    var adminCode: [String]? = nil
    var overnight: Bool = false
    var goalId: String? = nil
    var held: Bool = false
    var holdReason: String? = nil
    var launchEvalPassed: Bool? = nil
    var uiTestsPassed: Bool? = nil
}

struct PipelineConfig {
    var project: URL          // the ios/ folder
    var queue: URL            // ~/InlyAdminQueue
    var safetyDir: URL        // ~/Downloads
    var simUDID: String
    var maxAttempts = 3
    var gateRelativePath = "Tools/InlyAdminRelay/verify-gate.sh"
}

final class Pipeline {
    let cfg: PipelineConfig
    let engine: ChangeEngine
    var send: (AdminMessage) -> Void = { _ in }
    let work = DispatchQueue(label: "inlyadmin.pipeline")
    private let lock = NSLock()
    private let fm = FileManager.default
    /// Excluded from copies: build output and large generated media, never source.
    static let excludes = ["DerivedData", ".build", ".dd*", "artifacts", "*.tgz", "xcuserdata", ".DS_Store"]

    init(cfg: PipelineConfig, engine: ChangeEngine) { self.cfg = cfg; self.engine = engine }

    var runsDir: URL { cfg.queue.appendingPathComponent("runs") }
    func runDir(_ id: String) -> URL { runsDir.appendingPathComponent(id) }

    // MARK: state

    func load(_ id: String) -> RunState? {
        guard let d = try? Data(contentsOf: runDir(id).appendingPathComponent("state.json")) else { return nil }
        return try? AdminCoding.decode(RunState.self, d)
    }
    func save(_ s: RunState) {
        lock.lock(); defer { lock.unlock() }
        try? fm.createDirectory(at: runDir(s.request.id), withIntermediateDirectories: true)
        if let d = try? AdminCoding.encode(s) { try? d.write(to: runDir(s.request.id).appendingPathComponent("state.json"), options: .atomic) }
    }
    func update(_ id: String, _ state: String, _ detail: String, build: Int? = nil, mutate: ((inout RunState) -> Void)? = nil) {
        guard var s = load(id) else { return }
        s.state = state; s.detail = detail
        if let build { s.buildNumber = build }
        mutate?(&s)
        save(s)
        log("[\(id)] \(state): \(detail)")
        var m = AdminMessage(type: "status")
        m.status = StatusUpdate(id: id, state: state, detail: detail, buildNumber: s.buildNumber)
        send(m)
    }
    func allStatuses() -> [StatusUpdate] {
        let ids = ((try? fm.contentsOfDirectory(atPath: runsDir.path)) ?? []).sorted().suffix(30)
        return ids.compactMap { load($0) }.map { StatusUpdate(id: $0.request.id, state: $0.state, detail: $0.detail, buildNumber: $0.buildNumber) }
    }
    func resendPreviews() {
        for st in allStatuses() where st.state == "preview-ready" {
            if let d = try? Data(contentsOf: runDir(st.id).appendingPathComponent("preview.json")),
               let p = try? AdminCoding.decode(Preview.self, d) {
                var m = AdminMessage(type: "preview"); m.preview = p; send(m)
            }
        }
    }

    // MARK: messages

    func handle(_ msg: AdminMessage) {
        switch msg.type {
        case "request":
            guard let r = msg.request, Self.safeId(r.id), r.text.count <= 4000, !r.text.isEmpty else { return }
            if load(r.id) != nil { log("duplicate request \(r.id) ignored (replay protection)"); return }
            save(RunState(request: r, state: "queued", detail: "Queued on the Mac", attempt: 0, files: [], safetyCopies: []))
            var ack = AdminMessage(type: "ack"); ack.status = StatusUpdate(id: r.id, state: "queued", detail: "Received on the Mac")
            send(ack)
            work.async { self.run(r.id) }
        case "decision":
            guard let d = msg.decision, Self.safeId(d.id) else { return }
            work.async { d.approve ? self.approve(d.id) : self.reject(d.id) }
        case "list":
            var m = AdminMessage(type: "list"); m.statuses = allStatuses(); send(m)
            resendPreviews()
            pushBoard()
        case "doctor":
            // admin-inly-doctor. Source is ready; the running LaunchAgent will only answer after the big-push reinstall.
            work.async { self.runDoctor() }
        case "teaching":
            // Read-only. Only reached after the session is authenticated (Server.handle).
            work.async {
                var m = AdminMessage(type: "teaching-report")
                m.teachingReport = TeachingExport.teaching(dir: TeachingExport.teachingDir())
                self.send(m)
            }
        default:
            if handleOvernight(msg) { return }
        }
    }

    private func runDoctor() {
        let script = cfg.project.appendingPathComponent("Tools/InlyDoctor/collect.py")
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        proc.arguments = [script.path]
        proc.currentDirectoryURL = cfg.project
        do {
            try proc.run()
            proc.waitUntilExit()
        } catch {
            log("Inly Doctor collect failed: \(error)")
        }
        let url = cfg.project.appendingPathComponent("TESTING/reports/doctor/latest.json")
        var m = AdminMessage(type: "doctor-report")
        m.doctorReport = try? Data(contentsOf: url)
        if m.doctorReport != nil { send(m) }
    }

    static func safeId(_ id: String) -> Bool {
        // Lowercase only: on a case-insensitive Mac "CR-1" and "cr-1" would be the same queue folder.
        !id.isEmpty && id.count < 80 && id.allSatisfy { $0.isASCII && ($0.isLowercase || $0.isNumber || $0 == "-") }
    }

    // MARK: run

    private func stamp() -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd-HHmmss"
        return f.string(from: Date())
    }

    func safetyCopy(_ id: String, tag: String) throws -> URL {
        let dest = cfg.safetyDir.appendingPathComponent("InlyHub-pre-admin-\(id)\(tag)-\(stamp())")
        try rsync(cfg.project, dest)
        return dest
    }

    func run(_ id: String) {
        guard var s = load(id) else { return }
        do {
            let safety = try safetyCopy(id, tag: "")
            s.safetyCopies.append(safety.path); save(s)
            update(id, "queued", "Safety copy made: \(safety.lastPathComponent)")
            let base = runDir(id).appendingPathComponent("base")
            try? fm.removeItem(at: base)
            try rsync(cfg.project, base)
            // The checks come from the base tree, never from the patch.
            let checks = runDir(id).appendingPathComponent("checks")
            try? fm.removeItem(at: checks)
            try fm.createDirectory(at: checks, withIntermediateDirectories: true)
            try rsync(base.appendingPathComponent("Tools"), checks.appendingPathComponent("Tools"))
            let gate = checks.appendingPathComponent(cfg.gateRelativePath)
            guard fm.isExecutableFile(atPath: gate.path) else { throw EngineError.notAvailable("verify gate missing in base tree") }

            var lastFailure: String?
            for attempt in 1...cfg.maxAttempts {
                update(id, "waiting-for-patch", "Waiting for a patch (attempt \(attempt) of \(cfg.maxAttempts))") { $0.attempt = attempt }
                let wc = cfg.queue.appendingPathComponent("work/\(id)/ios")
                try? fm.removeItem(at: wc)
                try rsync(base, wc)
                let patch: String
                do {
                    patch = try engine.producePatch(EngineContext(request: s.request, attempt: attempt, lastFailure: lastFailure, baseTree: base)) { _ in }
                } catch {
                    lastFailure = "engine: \(error)"; continue
                }
                let verdict = PatchGuard.check(patch, request: s.request)
                guard verdict.ok else {
                    lastFailure = "rejected patch: \(verdict.reason ?? "?")"
                    update(id, "verifying", "Patch refused: \(verdict.reason ?? "?")")
                    continue
                }
                // Every path must exist on disk exactly as spelled (no case/normalization aliases, no symlinks).
                if let why = Self.pathProblem(verdict.files, under: wc) {
                    lastFailure = "rejected patch: \(why)"
                    update(id, "verifying", "Patch refused: \(why)")
                    continue
                }
                let pfile = runDir(id).appendingPathComponent("attempt\(attempt).patch")
                try patch.write(to: pfile, atomically: true, encoding: .utf8)
                let dry = sh(["/usr/bin/patch", "-p1", "-F0", "-N", "-t", "--dry-run", "-s", "-i", pfile.path], cwd: wc)
                guard dry.code == 0 else {
                    lastFailure = "patch does not apply cleanly: \(dry.out.suffix(1500))"
                    update(id, "verifying", "Patch doesn't apply cleanly (attempt \(attempt))")
                    continue
                }
                let real = sh(["/usr/bin/patch", "-p1", "-F0", "-N", "-t", "-s", "-i", pfile.path], cwd: wc)
                guard real.code == 0 else { lastFailure = "apply failed: \(real.out.suffix(1500))"; continue }
                // Strip anything patch(1) left behind and put the base checks back, byte for byte.
                _ = sh(["/usr/bin/find", wc.path, "(", "-name", "*.orig", "-o", "-name", "*.rej", ")", "-delete"], cwd: wc)
                // patch(1) must have changed exactly the files the guard saw, nothing else.
                let changed = changedFiles(wc, base)
                if let extra = changed.first(where: { !verdict.files.contains($0) }) {
                    lastFailure = "rejected patch: it changed \(extra), which the patch headers didn't declare"
                    update(id, "verifying", "Patch refused: it changed an undeclared file")
                    continue
                }
                try? fm.removeItem(at: wc.appendingPathComponent("Tools"))
                try rsync(base.appendingPathComponent("Tools"), wc.appendingPathComponent("Tools"))

                update(id, "verifying", "Building, running evals and smoke flows (attempt \(attempt))") { $0.files = verdict.files }
                let out = runDir(id).appendingPathComponent("gate\(attempt)")
                try? fm.removeItem(at: out)
                try fm.createDirectory(at: out, withIntermediateDirectories: true)
                let g = sh(["/bin/bash", gate.path, wc.path, out.path, cfg.simUDID], cwd: checks, logTo: out.appendingPathComponent("gate.log"))
                let result = (try? JSONSerialization.jsonObject(with: Data(contentsOf: out.appendingPathComponent("gate.json")))) as? [String: Any] ?? [:]
                let buildOK = result["build"] as? Bool ?? false
                let evalOK = result["eval"] as? Bool ?? false
                let smokeOK = result["smoke"] as? Bool ?? false
                var evalSummary = result["evalSummary"] as? String ?? "no eval summary"
                var launchOK: Bool? = nil
                var uiOK: Bool? = nil
                if s.overnight {
                    let full = checks.appendingPathComponent("Tools/InlyAdminRelay/overnight-gate.sh")
                    if fm.isExecutableFile(atPath: full.path) {
                        let extra = sh(["/bin/bash", full.path, wc.path, out.path, cfg.simUDID], cwd: checks, logTo: out.appendingPathComponent("full-gate.log"))
                        let ext = (try? JSONSerialization.jsonObject(with: Data(contentsOf: out.appendingPathComponent("full-gate.json")))) as? [String: Any] ?? [:]
                        launchOK = ext["launch"] as? Bool
                        uiOK = ext["uitests"] as? Bool
                        if let more = ext["summary"] as? String, !more.isEmpty { evalSummary += " · " + more }
                        _ = extra
                    }
                }
                let arch = ArchGraphBuilder.build(base: base, workingCopy: wc, touched: verdict.files)
                let contentHold = HardGate.check(files: verdict.files, patch: patch, buildPassed: true, evalPassed: true,
                                                 smokePassed: true, launchEvalPassed: true, uiTestsPassed: true)
                let hard = HardGate.check(files: verdict.files, patch: patch, buildPassed: buildOK, evalPassed: evalOK,
                                          smokePassed: smokeOK, launchEvalPassed: launchOK, uiTestsPassed: uiOK)
                let testsOK = g.code == 0 && buildOK && evalOK && smokeOK && launchOK != false && uiOK != false
                if testsOK || contentHold.held || (attempt == cfg.maxAttempts && hard.held) {
                    var preview = makePreview(id: id, attempt: attempt, patch: patch, files: verdict.files, base: base, wc: wc,
                                              out: out, evalSummary: evalSummary)
                    preview.architecture = arch
                    preview.launchEvalPassed = launchOK
                    preview.uiTestsPassed = uiOK
                    preview.goalId = s.goalId
                    if !verdict.adminCode.isEmpty {
                        preview.summary = "Adds admin-only (INLY_ADMIN) code or compile flags to shared files: "
                            + verdict.adminCode.joined(separator: ", ")
                            + ". Approve alone won't merge it: confirm on the Mac with `inlyadmin-relay confirm \(id)`. " + preview.summary
                    }
                    if hard.held {
                        preview.held = true
                        preview.holdReason = hard.reasonsLine
                        preview.summary = "Held. " + hard.reasonsLine + " " + preview.summary
                        try AdminCoding.encode(preview).write(to: runDir(id).appendingPathComponent("preview.json"))
                        try patch.write(to: runDir(id).appendingPathComponent("accepted.patch"), atomically: true, encoding: .utf8)
                        update(id, "held", "Held: \(hard.reasonsLine)") {
                            $0.adminCode = verdict.adminCode.isEmpty ? nil : verdict.adminCode
                            $0.held = true
                            $0.holdReason = hard.reasonsLine
                            $0.launchEvalPassed = launchOK
                            $0.uiTestsPassed = uiOK
                        }
                        var m = AdminMessage(type: "preview"); m.preview = preview; send(m)
                        return
                    }
                    try AdminCoding.encode(preview).write(to: runDir(id).appendingPathComponent("preview.json"))
                    try patch.write(to: runDir(id).appendingPathComponent("accepted.patch"), atomically: true, encoding: .utf8)
                    update(id, "preview-ready", "Passed: build, evals, smoke. Waiting for your Approve or Reject.") {
                        $0.adminCode = verdict.adminCode.isEmpty ? nil : verdict.adminCode
                        $0.launchEvalPassed = launchOK
                        $0.uiTestsPassed = uiOK
                    }
                    var m = AdminMessage(type: "preview"); m.preview = preview; send(m)
                    return
                }
                let tail = (try? String(contentsOf: out.appendingPathComponent("gate.log"), encoding: .utf8))?.suffix(2500) ?? ""
                lastFailure = "verify gate failed (build \(buildOK), eval \(evalOK), smoke \(smokeOK)): \(evalSummary)\n\(tail)"
                update(id, "verifying", "Checks failed on attempt \(attempt): build \(buildOK ? "ok" : "failed"), evals \(evalOK ? "ok" : "failed"), smoke \(smokeOK ? "ok" : "failed")")
            }
            try? fm.removeItem(at: cfg.queue.appendingPathComponent("work/\(id)"))
            update(id, "needs-ry", "3 attempts failed. Last: \(String((lastFailure ?? "").prefix(300)))")
        } catch {
            update(id, "failed", "Pipeline error: \(error)")
        }
    }

    private func makePreview(id: String, attempt: Int, patch: String, files: [String], base: URL, wc: URL, out: URL, evalSummary: String) -> Preview {
        var stat: [String] = []
        for f in files {
            var plus = 0, minus = 0, inFile = false
            for l in patch.components(separatedBy: "\n") {
                if l.hasPrefix("+++ ") { inFile = l.contains("b/\(f)") ; continue }
                if l.hasPrefix("--- ") { continue }
                if inFile && l.hasPrefix("+") { plus += 1 }
                if inFile && l.hasPrefix("-") { minus += 1 }
            }
            stat.append("\(f)  +\(plus) -\(minus)")
        }
        let shots = ((try? fm.contentsOfDirectory(atPath: out.path)) ?? []).filter { $0.hasSuffix(".jpg") }.sorted().prefix(4)
        let screenshots = shots.compactMap { n -> Screenshot? in
            guard let d = try? Data(contentsOf: out.appendingPathComponent(n)) else { return nil }
            return Screenshot(name: String(n.dropLast(4)), jpeg: d)
        }
        let lines = patch.components(separatedBy: "\n")
        let excerpt = lines.prefix(160).joined(separator: "\n") + (lines.count > 160 ? "\n… (\(lines.count - 160) more lines)" : "")
        let summary = "\(files.count) file\(files.count == 1 ? "" : "s") changed in a working copy. Nothing in the project has changed yet."
        return Preview(id: id, attempt: attempt, summary: summary, filesTouched: files, diffStat: stat.joined(separator: "\n"),
                       diffExcerpt: excerpt, buildPassed: true, evalPassed: true, evalSummary: evalSummary, smokePassed: true,
                       screenshots: Array(screenshots))
    }

    // MARK: decisions

    func reject(_ id: String) {
        guard let s = load(id), s.state == "preview-ready" || s.state == "needs-ry" else { return }
        try? fm.removeItem(at: cfg.queue.appendingPathComponent("work/\(id)"))
        update(id, "rejected", "Rejected. The working copy was discarded; the project was never touched.")
    }

    func approve(_ id: String) {
        guard var s = load(id), s.state == "preview-ready" || s.state == "needs-confirm" else { return }
        if s.held {
            update(id, "held", "This item is held. It cannot be merged. Reject it, or send a revised change after you review the gate.")
            return
        }
        let wc = cfg.queue.appendingPathComponent("work/\(id)/ios")
        let base = runDir(id).appendingPathComponent("base")
        // Re-check every path against the real project before writing anything (defense in depth).
        for f in s.files {
            if let l = PatchGuard.isLocked(f) { update(id, "needs-ry", "\(f) is under \(l), which is locked. Nothing was merged."); return }
        }
        if let why = Self.pathProblem(s.files, under: cfg.project) ?? Self.pathProblem(s.files, under: wc) {
            update(id, "needs-ry", "Path check failed: \(why). Nothing was merged.")
            return
        }
        // Admin-only code in shared files needs a second, out-of-band confirm on the Mac.
        if let flagged = s.adminCode, !flagged.isEmpty, !adminCodeConfirmed(id) {
            update(id, "needs-confirm", "Adds INLY_ADMIN code to \(flagged.joined(separator: ", ")). Run `inlyadmin-relay confirm \(id)` on the Mac to merge.")
            return
        }
        // The project must not have moved under the preview: every touched file still matches the base.
        for f in s.files {
            let now = cfg.project.appendingPathComponent(f), was = base.appendingPathComponent(f)
            let a = try? Data(contentsOf: now), b = try? Data(contentsOf: was)
            if a != b {
                update(id, "needs-ry", "\(f) changed in the project after the preview. Send the request again.")
                return
            }
        }
        do {
            let safety = try safetyCopy(id, tag: "-approve")
            s.safetyCopies.append(safety.path); save(s)
            for f in s.files {
                let src = wc.appendingPathComponent(f), dst = cfg.project.appendingPathComponent(f)
                try fm.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
                let data = try Data(contentsOf: src)
                try data.write(to: dst, options: .atomic)
            }
            let build = try bumpBuild()
            try? fm.removeItem(at: cfg.queue.appendingPathComponent("work/\(id)"))
            update(id, "approved-local", "Approved locally and merged into the project. Build \(build). Not uploaded anywhere.", build: build)
        } catch {
            update(id, "needs-ry", "Merge failed: \(error). Safety copy is in Downloads.")
        }
    }

    // MARK: path safety

    /// nil when every path exists (or will be created) exactly as spelled under `root`, with no symlinks or aliases.
    static func pathProblem(_ files: [String], under root: URL) -> String? {
        for f in files {
            switch PathPolicy.resolve(f, under: root) {
            case .failure(let e): return e.description
            case .success(let canon):
                if canon != f { return "\(f) is spelled \(canon) on disk" }
                if let l = PatchGuard.isLocked(canon) { return "\(canon) is under \(l), which is locked" }
            }
        }
        return nil
    }

    /// Files that differ between the working copy and the base (new or changed), relative to ios/. Tools/ is ignored
    /// because it is restored from the base right after.
    func changedFiles(_ wc: URL, _ base: URL) -> [String] {
        var args = ["/usr/bin/rsync", "-rcn", "--delete", "--out-format=%n"]
        for e in Self.excludes + ["/Tools"] { args += ["--exclude", e] }
        args += [wc.path + "/", base.path + "/"]
        let r = sh(args, cwd: nil)
        return r.out.split(separator: "\n").map(String.init).compactMap { l in
            if l.hasPrefix("deleting ") { return String(l.dropFirst(9)) }
            if l.hasSuffix("/") || l.isEmpty || l == "./" { return nil }
            return l
        }
    }

    // MARK: second confirm for admin-only code

    func adminCodeMarker(_ id: String) -> URL { runDir(id).appendingPathComponent("admin-code-confirmed") }
    func acceptedPatchHash(_ id: String) -> String? {
        guard let d = try? Data(contentsOf: runDir(id).appendingPathComponent("accepted.patch")) else { return nil }
        return SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined()
    }
    func adminCodeConfirmed(_ id: String) -> Bool {
        guard let h = acceptedPatchHash(id), let m = try? String(contentsOf: adminCodeMarker(id), encoding: .utf8) else { return false }
        return m.trimmingCharacters(in: .whitespacesAndNewlines) == h
    }
    /// `inlyadmin-relay confirm ID` on the Mac: binds the confirm to this exact patch, then merges if the phone already approved.
    func confirmAdminCode(_ id: String) -> String {
        guard Self.safeId(id), let s = load(id) else { return "No such request." }
        guard s.state == "preview-ready" || s.state == "needs-confirm" else { return "\(id) is \(s.state); nothing to confirm." }
        guard let h = acceptedPatchHash(id) else { return "No accepted patch for \(id)." }
        do { try Data(h.utf8).write(to: adminCodeMarker(id), options: .atomic) } catch { return "Couldn't save the confirm: \(error)" }
        if s.state == "needs-confirm" { approve(id); return "Confirmed. \(load(id)?.detail ?? "")" }
        return "Confirmed. Approve it in Inly Admin to merge."
    }

    /// CURRENT_PROJECT_VERSION = N -> max(N)+1 for every target.
    func bumpBuild() throws -> Int {
        let pbx = cfg.project.appendingPathComponent("InlyHub.xcodeproj/project.pbxproj")
        var text = try String(contentsOf: pbx, encoding: .utf8)
        let re = try NSRegularExpression(pattern: "CURRENT_PROJECT_VERSION = ([0-9]+);")
        let ns = text as NSString
        let nums = re.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { Int(ns.substring(with: $0.range(at: 1))) }
        guard let maxN = nums.max() else { throw EngineError.notAvailable("no build number found") }
        let next = maxN + 1
        text = re.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: ns.length), withTemplate: "CURRENT_PROJECT_VERSION = \(next);")
        try text.write(to: pbx, atomically: true, encoding: .utf8)
        return next
    }

    // MARK: shell

    func rsync(_ from: URL, _ to: URL) throws {
        try fm.createDirectory(at: to, withIntermediateDirectories: true)
        var args = ["/usr/bin/rsync", "-a", "--delete"]
        for e in Self.excludes { args += ["--exclude", e] }
        args += [from.path + "/", to.path + "/"]
        let r = sh(args, cwd: nil)
        guard r.code == 0 else { throw EngineError.notAvailable("copy failed: \(r.out.suffix(400))") }
    }

    @discardableResult
    func sh(_ args: [String], cwd: URL?, logTo: URL? = nil) -> (code: Int32, out: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: args[0])
        p.arguments = Array(args.dropFirst())
        if let cwd { p.currentDirectoryURL = cwd }
        let pipe = Pipe()
        var outData = Data()
        if let logTo {
            fm.createFile(atPath: logTo.path, contents: nil)
            let h = try? FileHandle(forWritingTo: logTo)
            p.standardOutput = h; p.standardError = h
        } else {
            p.standardOutput = pipe; p.standardError = pipe
        }
        do { try p.run() } catch { return (127, "\(error)") }
        if logTo == nil { outData = pipe.fileHandleForReading.readDataToEndOfFile() }
        p.waitUntilExit()
        return (p.terminationStatus, String(decoding: outData, as: UTF8.self))
    }
}
