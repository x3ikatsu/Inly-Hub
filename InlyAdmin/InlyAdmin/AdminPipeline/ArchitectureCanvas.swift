// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Read-only current vs proposed architecture. Drawn in Inly's own style: black field,
// thin glowing red lines (vertical and diagonal, like the logo), restrained type,
// a brighter red pulse on parts that change. Built from the graph the Mac sends.

import SwiftUI

struct ArchitectureCanvas: View {
    var graph: ArchGraph
    @State private var glow = 0.55

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Architecture")
                .font(AdminTheme.text(11, weight: .semibold))
                .tracking(1.2)
                .foregroundStyle(AdminTheme.lineHot)
                .textCase(.uppercase)
            HStack(alignment: .top, spacing: 10) {
                side(graph.current, title: "Current")
                Rectangle()
                    .fill(AdminTheme.line.opacity(0.45))
                    .frame(width: 0.6)
                    .shadow(color: AdminTheme.lineHot.opacity(0.5), radius: 4)
                side(graph.proposed, title: "Proposed")
            }
            .padding(.vertical, 8)
            .background { AdminCrossField(intense: 0.12) }
            .clipped()
        }
        .onAppear { withAnimation(AdminTheme.pulse) { glow = 1 } }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Architecture, current and proposed. Read only.")
    }

    private func side(_ side: ArchSide, title: String) -> some View {
        let layout = ArchLayout.positions(side)
        return VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(AdminTheme.mono(10, weight: .semibold))
                .foregroundStyle(AdminTheme.muted)
                .tracking(1.0)
            Canvas { ctx, size in
                for e in side.edges {
                    guard let a = layout[e.from], let b = layout[e.to] else { continue }
                    let from = CGPoint(x: a.x * size.width, y: a.y * size.height)
                    let to = CGPoint(x: b.x * size.width, y: b.y * size.height)
                    let mid = CGPoint(x: from.x, y: to.y)
                    var path = Path()
                    path.move(to: from)
                    path.addLine(to: mid)
                    path.addLine(to: to)
                    let changed = (side.nodes.first { $0.id == e.from }?.changed == true)
                        || (side.nodes.first { $0.id == e.to }?.changed == true)
                    let color = changed ? AdminTheme.lineHot.opacity(0.55 + 0.35 * glow) : AdminTheme.line.opacity(0.35)
                    ctx.stroke(path, with: .color(color), lineWidth: changed ? 1.0 : 0.6)
                }
            }
            .overlay {
                GeometryReader { geo in
                    ForEach(side.nodes, id: \.id) { n in
                        if let p = layout[n.id] {
                            Text(n.title)
                                .font(AdminTheme.text(n.changed ? 11 : 10, weight: n.changed ? .semibold : .regular))
                                .foregroundStyle(n.changed ? AdminTheme.lineCore.opacity(0.7 + 0.3 * glow) : AdminTheme.fg.opacity(0.78))
                                .shadow(color: n.changed ? AdminTheme.lineHot.opacity(0.55 * glow) : .clear, radius: n.changed ? 6 : 0)
                                .position(x: p.x * geo.size.width, y: p.y * geo.size.height)
                                .accessibilityLabel(n.changed ? "\(n.title), changed" : n.title)
                        }
                    }
                }
            }
            .frame(minHeight: max(140, CGFloat(min(side.nodes.count, 8)) * 22 + 24))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

enum ArchLayout {
    /// Deterministic, stable positions so current and proposed line up.
    static func positions(_ side: ArchSide) -> [String: CGPoint] {
        let views = side.nodes.filter { $0.kind == "view" }.sorted { $0.title < $1.title }
        let services = side.nodes.filter { $0.kind == "service" }.sorted { $0.title < $1.title }
        let modules = side.nodes.filter { $0.kind == "module" }.sorted { $0.title < $1.title }
        var out: [String: CGPoint] = [:]
        func place(_ items: [ArchNode], x: CGFloat) {
            guard !items.isEmpty else { return }
            for (i, n) in items.enumerated() {
                let y = 0.12 + 0.76 * CGFloat(i) / CGFloat(max(items.count - 1, 1))
                out[n.id] = CGPoint(x: x, y: y)
            }
        }
        place(modules, x: 0.22)
        place(views, x: 0.55)
        place(services, x: 0.82)
        let leftover = side.nodes.filter { out[$0.id] == nil }
        place(leftover, x: 0.50)
        return out
    }
}
