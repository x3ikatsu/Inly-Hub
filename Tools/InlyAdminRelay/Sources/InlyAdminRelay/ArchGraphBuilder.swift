// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Builds a current-vs-proposed architecture graph from the real Swift module and import
// graph of a working copy. The phone draws it in Inly's style; this only sends nodes and edges.

import Foundation

enum ArchGraphBuilder {
    private static let skipImports: Set<String> = [
        "Foundation", "SwiftUI", "UIKit", "Combine", "os", "OSLog", "CryptoKit", "Network",
        "LocalAuthentication", "CoreData", "SwiftData", "MapKit", "MusicKit", "ShazamKit",
        "AVFoundation", "AVKit", "PhotosUI", "Photos", "CoreLocation", "WidgetKit",
        "ActivityKit", "AppIntents", "CoreGraphics", "QuartzCore", "MetalKit", "Metal",
        "Speech", "NaturalLanguage", "UserNotifications", "StoreKit", "WebKit", "Charts",
        "AuthenticationServices", "Security", "SystemConfiguration", "CoreImage", "CoreText",
        "UniformTypeIdentifiers", "BackgroundTasks", "HealthKit",
    ]

    static func build(base: URL, workingCopy: URL, touched: [String]) -> ArchGraph {
        let current = side(root: base, touched: touched, markChanged: false)
        let proposed = side(root: workingCopy, touched: touched, markChanged: true)
        return ArchGraph(current: current, proposed: proposed)
    }

    private static func side(root: URL, touched: [String], markChanged: Bool) -> ArchSide {
        let swiftFiles = listSwift(root)
        let imports = parseImports(root, files: swiftFiles)
        let focus = focusSet(touched: touched, all: swiftFiles, imports: imports)
        var nodes: [ArchNode] = []
        var edges: [ArchEdge] = []
        let changed = Set(touched.map { PathPolicy.fold($0) })
        for path in focus.sorted() {
            let title = displayName(path)
            let kind = kindFor(path)
            let isChanged = markChanged && changed.contains(PathPolicy.fold(path))
            nodes.append(ArchNode(id: path, title: title, kind: kind, changed: isChanged))
            for imp in imports[path] ?? [] {
                if let dest = resolveImport(imp, from: path, all: swiftFiles, focus: focus) {
                    edges.append(ArchEdge(from: path, to: dest))
                } else if !skipImports.contains(imp) {
                    // Module-level node (local module folder)
                    let mid = "module:\(imp)"
                    if !nodes.contains(where: { $0.id == mid }) {
                        nodes.append(ArchNode(id: mid, title: imp, kind: "module", changed: false))
                    }
                    edges.append(ArchEdge(from: path, to: mid))
                }
            }
        }
        // Keep the diagram readable.
        if nodes.count > 24 {
            let keep = Set(nodes.filter(\.changed).map(\.id) + touched)
            nodes = nodes.filter { keep.contains($0.id) || $0.kind == "module" }
            let ids = Set(nodes.map(\.id))
            edges = edges.filter { ids.contains($0.from) && ids.contains($0.to) }
        }
        return ArchSide(nodes: nodes, edges: uniqueEdges(edges))
    }

    private static func listSwift(_ root: URL) -> [String] {
        let fm = FileManager.default
        guard let en = fm.enumerator(at: root, includingPropertiesForKeys: nil) else { return [] }
        var out: [String] = []
        for case let url as URL in en {
            let rel = url.path.replacingOccurrences(of: root.path + "/", with: "")
            if rel.hasPrefix("Tools/") || rel.hasPrefix("InlyAdmin/") { continue }
            if rel.contains("/.build/") || rel.contains("/DerivedData/") { continue }
            if url.pathExtension == "swift" { out.append(rel) }
        }
        return out
    }

    private static func parseImports(_ root: URL, files: [String]) -> [String: [String]] {
        var map: [String: [String]] = [:]
        for f in files {
            guard let text = try? String(contentsOf: root.appendingPathComponent(f), encoding: .utf8) else { continue }
            var imps: [String] = []
            for raw in text.components(separatedBy: "\n") {
                let line = raw.trimmingCharacters(in: .whitespaces)
                if line.hasPrefix("import ") || line.hasPrefix("@testable import ") {
                    let name = line.replacingOccurrences(of: "@testable import ", with: "")
                        .replacingOccurrences(of: "import ", with: "")
                        .trimmingCharacters(in: .whitespaces)
                        .components(separatedBy: " ").first ?? ""
                    if !name.isEmpty { imps.append(name) }
                }
            }
            map[f] = imps
        }
        return map
    }

    private static func focusSet(touched: [String], all: [String], imports: [String: [String]]) -> Set<String> {
        var focus = Set(touched)
        // Neighbors: files in the same folder, or that share a local import name.
        let names = Set(touched.map { displayName($0) })
        for f in all {
            let folder = (f as NSString).deletingLastPathComponent
            if touched.contains(where: { ($0 as NSString).deletingLastPathComponent == folder }) {
                focus.insert(f)
            }
            if names.contains(where: { (imports[f] ?? []).contains($0) }) { focus.insert(f) }
        }
        // Cap neighbors so a large folder doesn't swamp the diagram.
        if focus.count > 18 {
            let extra = focus.subtracting(Set(touched)).sorted()
            focus = Set(touched).union(extra.prefix(max(0, 18 - touched.count)))
        }
        return focus
    }

    private static func resolveImport(_ name: String, from: String, all: [String], focus: Set<String>) -> String? {
        let candidates = all.filter { displayName($0) == name || ($0 as NSString).lastPathComponent == name + ".swift" }
        return candidates.first { focus.contains($0) } ?? candidates.first
    }

    private static func displayName(_ path: String) -> String {
        let last = (path as NSString).lastPathComponent
        return (last as NSString).deletingPathExtension
    }

    private static func kindFor(_ path: String) -> String {
        let n = displayName(path)
        if n.hasSuffix("View") || n.hasSuffix("Screen") || n.hasSuffix("Card") || n.hasSuffix("Canvas") { return "view" }
        if n.hasSuffix("Store") || n.hasSuffix("Service") || n.hasSuffix("Engine") || n.hasSuffix("Link")
            || n.hasSuffix("Client") || n.hasSuffix("Session") || n.hasSuffix("Bridge") || n.hasSuffix("Relay") { return "service" }
        return "module"
    }

    private static func uniqueEdges(_ edges: [ArchEdge]) -> [ArchEdge] {
        var seen = Set<String>()
        return edges.filter { seen.insert("\($0.from)->\($0.to)").inserted }
    }
}
