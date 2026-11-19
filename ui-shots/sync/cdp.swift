// Minimal Chrome DevTools driver for screenshots: swift cdp.swift steps.json
// steps: {"go":url} {"wait":ms} {"eval":js} {"click":{"sel":css,"text":substr}} {"type":[css,text]} {"shot":path}
import Foundation
let stepsData = try! Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
let steps = try! JSONSerialization.jsonObject(with: stepsData) as! [[String: Any]]
let port = 9333 + Int.random(in: 0..<500)
let ud = NSTemporaryDirectory() + "cdp-\(port)"
let chrome = Process()
chrome.executableURL = URL(fileURLWithPath: "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")
chrome.arguments = ["--headless=new", "--disable-gpu", "--hide-scrollbars", "--no-first-run", "--no-default-browser-check",
                    "--remote-debugging-port=\(port)", "--user-data-dir=\(ud)", "about:blank"]
chrome.standardOutput = FileHandle.nullDevice; chrome.standardError = FileHandle.nullDevice
try! chrome.run()
defer { chrome.terminate(); try? FileManager.default.removeItem(atPath: ud) }
func sleep(_ ms: Int) { Thread.sleep(forTimeInterval: Double(ms) / 1000) }
var wsURL: URL?
for _ in 0..<75 {
    if let d = try? Data(contentsOf: URL(string: "http://127.0.0.1:\(port)/json/list")!),
       let l = try? JSONSerialization.jsonObject(with: d) as? [[String: Any]],
       let p = l.first(where: { $0["type"] as? String == "page" }), let u = p["webSocketDebuggerUrl"] as? String { wsURL = URL(string: u); break }
    sleep(200)
}
guard let wsURL else { print("no chrome"); exit(1) }
let task = URLSession.shared.webSocketTask(with: wsURL)
task.maximumMessageSize = 64 << 20
task.resume()
var nextId = 0
let lock = NSLock()
var replies: [Int: [String: Any]] = [:]
var logs: [String] = []
func pump() {
    task.receive { r in
        if case .success(.string(let s)) = r, let m = try? JSONSerialization.jsonObject(with: Data(s.utf8)) as? [String: Any] {
            lock.lock()
            if let i = m["id"] as? Int { replies[i] = m }
            else if m["method"] as? String == "Runtime.exceptionThrown" { logs.append("EXC: \(m["params"] ?? "")".prefix(400).description) }
            else if m["method"] as? String == "Runtime.consoleAPICalled" { logs.append("console: \(((m["params"] as? [String: Any])?["args"] as? [[String: Any]])?.map { "\($0["value"] ?? $0["description"] ?? "")" }.joined(separator: " ") ?? "")") }
            lock.unlock()
        }
        if case .failure = r { return }
        pump()
    }
}
pump()
@discardableResult func send(_ method: String, _ params: [String: Any] = [:]) -> [String: Any] {
    nextId += 1; let i = nextId
    let d = try! JSONSerialization.data(withJSONObject: ["id": i, "method": method, "params": params])
    task.send(.string(String(decoding: d, as: UTF8.self))) { _ in }
    for _ in 0..<600 { lock.lock(); let r = replies.removeValue(forKey: i); lock.unlock(); if let r { return r }; sleep(50) }
    return [:]
}
func ev(_ js: String) -> Any? {
    let r = send("Runtime.evaluate", ["expression": js, "awaitPromise": true, "returnByValue": true])
    return ((r["result"] as? [String: Any])?["result"] as? [String: Any])?["value"]
}
func q(_ s: String) -> String { String(decoding: try! JSONSerialization.data(withJSONObject: [s]), as: UTF8.self).dropFirst().dropLast().description }
send("Runtime.enable"); send("Page.enable")
send("Emulation.setDeviceMetricsOverride", ["width": 390, "height": 844, "deviceScaleFactor": 2, "mobile": true])
for s in steps {
    if let u = s["go"] as? String { send("Page.navigate", ["url": u]) }
    if let w = s["wait"] as? Int { sleep(w) }
    if let js = s["eval"] as? String { print("eval:", ev(js) ?? "nil") }
    if let c = s["click"] as? [String: String] {
        print("click", c, ev("(()=>{const e=[...document.querySelectorAll(\(q(c["sel"] ?? "button")))].find(x=>x.textContent.includes(\(q(c["text"] ?? ""))));if(!e)return false;e.click();return true})()") ?? "nil")
    }
    if let t = s["type"] as? [String] {
        _ = ev("(()=>{const e=document.querySelector(\(q(t[0])));e.focus();e.value=\(q(t[1]));e.dispatchEvent(new Event('input',{bubbles:true}));return true})()")
    }
    if let path = s["shot"] as? String {
        let r = send("Page.captureScreenshot", ["format": "png"])
        if let b = (r["result"] as? [String: Any])?["data"] as? String, let d = Data(base64Encoded: b) { try! d.write(to: URL(fileURLWithPath: path)); print("shot", path, d.count) }
    }
}
lock.lock(); print(logs.joined(separator: "\n")); lock.unlock()
