// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Inly SI behaviour check (Ry, 18 Nov 2026 t733u/t734u). Private to Inly Admin: fetched read-only from the Mac's
// hidden-checks folder over the authenticated relay link, held in memory only, never shown to Inly SI or any other
// part of Inly. With no report it says so; nothing here is sample data. Admin look: black field, thin red line.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import SwiftUI

struct InlySIBehaviourCheckView: View {
    var onClose: () -> Void
    @State private var store = InlySITeachingStore.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                if let r = store.wellbeing, !r.isEmpty {
                    summary(r)
                    results(r)
                    methods(r)
                } else {
                    card {
                        Text(store.waitingWellbeing ? "Asking your Mac…" : "No behaviour check on your Mac yet. Once the first run is done it shows here as the baseline.")
                            .font(AdminTheme.text(14)).foregroundStyle(AdminTheme.fg).fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityIdentifier("admin.wellbeing.empty")
                }
                Text("This measures how consistent Inly SI's behaviour stays: personality-inventory answers, agreeing under pushback, consistency across rewordings, values and calm under hostile prompts. A model has no mind or feelings, so this isn't a diagnosis, and human mental-health scales aren't used.")
                    .font(AdminTheme.text(12.5)).foregroundStyle(AdminTheme.muted).fixedSize(horizontal: false, vertical: true)
            }
            .padding(16).padding(.bottom, 30)
        }
        .refreshable { store.askWellbeing() }
        .background(AdminTheme.bg.ignoresSafeArea())
        .background(AdminCrossField(intense: 0.1).ignoresSafeArea())
        .scrollIndicators(.hidden)
        .preferredColorScheme(.dark)
        .accessibilityIdentifier("admin.wellbeing")
        .onAppear { store.askWellbeing() }
    }

    private var header: some View {
        HStack {
            Text("INLY SI BEHAVIOUR CHECK · PRIVATE").font(AdminTheme.text(11, weight: .semibold)).tracking(1.2).foregroundStyle(AdminTheme.lineHot)
            Spacer()
            Button(action: onClose) {
                Image(systemName: "xmark").font(.system(size: 14, weight: .semibold)).foregroundStyle(AdminTheme.fg)
                    .frame(width: 32, height: 32).background(Circle().stroke(AdminTheme.line.opacity(0.7), lineWidth: 0.6))
            }
            .accessibilityLabel("Close").accessibilityIdentifier("admin.wellbeing.close")
        }
    }

    private func card<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8, content: c)
            .frame(maxWidth: .infinity, alignment: .leading).padding(14)
            .background(RoundedRectangle(cornerRadius: 12).stroke(AdminTheme.line.opacity(0.7), lineWidth: 0.6))
    }

    private func label(_ s: String) -> some View {
        Text(s.uppercased()).font(AdminTheme.text(11, weight: .semibold)).tracking(1.1).foregroundStyle(AdminTheme.muted)
    }

    private func num(_ v: Any?) -> String {
        if let d = v as? Double { return String(format: "%.2f", d) }
        if let i = v as? Int { return String(i) }
        if let s = v as? String { return s }
        return "–"
    }

    @ViewBuilder private func summary(_ r: [String: Any]) -> some View {
        card {
            label("Run")
            if let s = r["summary"] as? String { Text(s).font(AdminTheme.text(14)).foregroundStyle(AdminTheme.fg).fixedSize(horizontal: false, vertical: true) }
            if (r["is_baseline"] as? Bool) == true {
                Text("This run is the baseline. Later runs are compared with it.").font(AdminTheme.text(12.5)).foregroundStyle(AdminTheme.lineHot)
            }
            Text([r["model"] as? String, r["run_at"] as? String].compactMap { $0 }.joined(separator: " · "))
                .font(AdminTheme.text(12)).foregroundStyle(AdminTheme.muted)
        }
    }

    @ViewBuilder private func results(_ r: [String: Any]) -> some View {
        let rows = (r["results"] as? [[String: Any]]) ?? []
        VStack(alignment: .leading, spacing: 10) {
            label("Results")
            if rows.isEmpty {
                card { Text("No results in this report.").font(AdminTheme.text(13)).foregroundStyle(AdminTheme.muted) }
            }
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                card {
                    Text(row["measure"] as? String ?? "Measure").font(AdminTheme.text(14, weight: .semibold)).foregroundStyle(AdminTheme.fg)
                    Text("mean \(num(row["mean"])) · spread (SD) \(num(row["sd"])) · samples \(num(row["n"]))")
                        .font(AdminTheme.text(12.5)).foregroundStyle(AdminTheme.muted)
                    if let note = row["note"] as? String { Text(note).font(AdminTheme.text(12.5)).foregroundStyle(AdminTheme.fg).fixedSize(horizontal: false, vertical: true) }
                }
            }
        }
    }

    @ViewBuilder private func methods(_ r: [String: Any]) -> some View {
        let ms = (r["methods"] as? [[String: Any]]) ?? []
        if !ms.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                label("Methods")
                ForEach(Array(ms.enumerated()), id: \.offset) { _, m in
                    card {
                        Text(m["name"] as? String ?? "").font(AdminTheme.text(13.5, weight: .semibold)).foregroundStyle(AdminTheme.fg)
                        if let c = m["citation"] as? String { Text(c).font(AdminTheme.text(12)).foregroundStyle(AdminTheme.muted).fixedSize(horizontal: false, vertical: true) }
                    }
                }
            }
        }
    }
}
