// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Records search screens in Inly Admin (CONCEPT). Where they live:
//   SI · Admin dashboard  ->  "Records" row  ->  ask a question  ->  answer card with source chips.
// Never a launch screen, never the Feed. Answers come only from Inly's own records on this device and always show
// their source; if nothing says, the screen says "I don't know". Secrets are never shown.

#if !INLY_ADMIN
#error("InlyAdmin/ code is admin-only: it must be built by the InlyAdmin target with INLY_ADMIN defined.")
#endif

import SwiftUI

/// Inly Red #690008, the only red here: hairlines, selection and source-chip rims.
private let recordsRed = Color(red: 105 / 255, green: 0, blue: 8 / 255)
private let recordsHairline = Color(red: 0.14, green: 0.14, blue: 0.14)

private struct RecordsHeader: View {
    var back: String
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ZStack {
            InlyAppLogo()
                .frame(height: InlyHeaderLayout.markHeight)
                .frame(maxWidth: .infinity)
            HStack {
                Button { dismiss() } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left").font(.system(size: 17, weight: .semibold))
                        Text(back).font(AdminTheme.text(16))
                    }
                    .foregroundStyle(AdminTheme.fg)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Back to \(back)")
                Spacer()
            }
        }
        .frame(height: InlyHeaderLayout.markHeight)
        .padding(.horizontal, 16)
    }
}

private struct RecordsLabel: View {
    var text: String
    var body: some View {
        Text(text.uppercased())
            .font(AdminTheme.text(10, weight: .semibold))
            .tracking(1.2)
            .foregroundStyle(AdminTheme.muted)
    }
}

// MARK: dashboard row

/// One quiet row on the SI · Admin dashboard. Only present when the launch flag is on.
struct RecordsSearchEntry: View {
    @State private var open = false

    var body: some View {
        Button { open = true } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    RecordsLabel(text: "Records")
                    Text("Ask about a receipt, email or room")
                        .font(AdminTheme.text(15, weight: .medium))
                        .foregroundStyle(AdminTheme.fg)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(AdminTheme.dim)
            }
            .padding(.vertical, 4)
            .overlay(alignment: .bottom) { Rectangle().fill(recordsRed.opacity(0.6)).frame(height: 0.6).offset(y: 10) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("records.entry")
        .accessibilityHint("Opens a private search over Inly's own records on this device")
        .navigationDestination(isPresented: $open) { RecordsSearchView() }
    }
}

// MARK: the screen

struct RecordsSearchView: View {
    @State private var model = RecordsSearchModel.shared
    @State private var selected: RecordSource?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            RecordsHeader(back: "Admin")
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Ask your records")
                            .font(AdminTheme.text(28, weight: .semibold))
                            .foregroundStyle(AdminTheme.fg)
                        Text("Receipts, emails and room history, searched on this device.")
                            .font(AdminTheme.text(14))
                            .foregroundStyle(AdminTheme.muted)
                    }
                    .padding(.top, 18)

                    questionField

                    switch model.phase {
                    case .idle: idle
                    case .searching: EmptyView()
                    case .answered(let a): AnswerCard(answer: a, selected: selected) { selected = $0 }
                    case .unknown: UnknownCard()
                    case .refused(let reason): RefusedCard(reason: reason)
                    }

                    footer
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
                .frame(maxWidth: 720, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
        }
        .background(Color.black.ignoresSafeArea())
        .overlay(alignment: .topTrailing) { exampleLabel }
        .toolbar(.hidden, for: .navigationBar)
        .sheet(item: $selected) { src in ExcerptSheet(source: src) }
        .onAppear { model.loadIfNeeded() }
        .accessibilityIdentifier("records.screen")
    }

    private var questionField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .regular))
                .foregroundStyle(AdminTheme.muted)
            TextField("", text: $model.question, prompt: Text("Ask about your records").foregroundColor(Color(red: 0.32, green: 0.32, blue: 0.32)))
                .font(AdminTheme.text(17))
                .foregroundStyle(AdminTheme.fg)
                .focused($focused)
                .submitLabel(.search)
                .onSubmit { selected = nil; model.ask() }
                .autocorrectionDisabled()
                .accessibilityIdentifier("records.question")
            if !model.question.isEmpty {
                Button { selected = nil; model.reset(); focused = true } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 16)).foregroundStyle(AdminTheme.dim)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear")
            }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 52)
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(focused ? recordsRed : recordsHairline, lineWidth: focused ? 1 : 0.5))
    }

    private var idle: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(model.suggestions, id: \.self) { s in
                Button { model.question = s; selected = nil; model.ask() } label: {
                    HStack {
                        Text(s).font(AdminTheme.text(15)).foregroundStyle(AdminTheme.muted)
                        Spacer()
                        Image(systemName: "arrow.up.left").font(.system(size: 11, weight: .semibold)).foregroundStyle(AdminTheme.dim)
                    }
                    .padding(.vertical, 12)
                    .overlay(alignment: .bottom) { Rectangle().fill(recordsHairline).frame(height: 0.5) }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 6) {
            Image(systemName: "lock.fill").font(.system(size: 10, weight: .semibold))
            Text("Answers come only from your records · nothing leaves this device")
        }
        .font(AdminTheme.text(12))
        .foregroundStyle(AdminTheme.dim)
    }

    @ViewBuilder private var exampleLabel: some View {
        if model.usingExamples {
            Text("EXAMPLE DATA")
                .font(AdminTheme.text(9, weight: .semibold))
                .tracking(1.0)
                .foregroundStyle(AdminTheme.muted)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(recordsHairline, lineWidth: 0.5))
                .padding(.trailing, 14).padding(.top, 6)
                .allowsHitTesting(false)
                .accessibilityLabel("Example data")
        }
    }
}

// MARK: answer

private struct AnswerCard: View {
    var answer: Answer
    var selected: RecordSource?
    var onSelect: (RecordSource) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 14) {
                RecordsLabel(text: "Answer")
                ForEach(Array(answer.claims.enumerated()), id: \.offset) { _, c in
                    if c.isLead {
                        (Text(c.text) + Text(" [\(c.sourceNumber)]").foregroundColor(AdminTheme.dim))
                            .font(AdminTheme.text(13))
                            .foregroundColor(AdminTheme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, c.sourceNumber > 1 ? 6 : 0)
                    } else {
                        (Text(c.text) + Text(" [\(c.sourceNumber)]").foregroundColor(AdminTheme.dim))
                            .font(AdminTheme.text(18, weight: .medium))
                            .foregroundColor(AdminTheme.fg)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    }
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.black)
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(recordsHairline, lineWidth: 0.5))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("records.answer")

            VStack(alignment: .leading, spacing: 10) {
                RecordsLabel(text: answer.sources.count == 1 ? "Source" : "Sources")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(answer.sources) { s in
                            SourceChip(source: s, isSelected: selected?.id == s.id) { onSelect(s) }
                        }
                    }
                    .padding(.vertical, 2)
                }
                Text("Tap a source to see the lines it came from.")
                    .font(AdminTheme.text(12))
                    .foregroundStyle(AdminTheme.dim)
            }
        }
    }
}

private struct SourceChip: View {
    var source: RecordSource
    var isSelected: Bool
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                Text("[\(source.number)]  \(source.kind.chipLabel.uppercased()) · \(source.dateText.uppercased())")
                    .font(AdminTheme.text(10, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(AdminTheme.muted)
                Text(source.title)
                    .font(AdminTheme.text(14, weight: .medium))
                    .foregroundStyle(AdminTheme.fg)
                    .lineLimit(1)
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .frame(maxWidth: 260, alignment: .leading)
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(recordsRed, lineWidth: isSelected ? 1.5 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Source \(source.number): \(source.kind.chipLabel), \(source.dateText), \(source.title)")
        .accessibilityHint("Shows the excerpt")
    }
}

// MARK: states

private struct UnknownCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("I don't know")
                .font(AdminTheme.text(28, weight: .semibold))
                .foregroundStyle(AdminTheme.fg)
            Text("Nothing in your records says.")
                .font(AdminTheme.text(16))
                .foregroundStyle(AdminTheme.muted)
            Text("Try another word, or add the receipt or email to your records.")
                .font(AdminTheme.text(13))
                .foregroundStyle(AdminTheme.dim)
                .padding(.top, 4)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(recordsHairline, lineWidth: 0.5))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("records.unknown")
    }
}

private struct RefusedCard: View {
    var reason: String
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: "lock").font(.system(size: 20, weight: .regular)).foregroundStyle(AdminTheme.muted)
            Text("I won't show that")
                .font(AdminTheme.text(24, weight: .semibold))
                .foregroundStyle(AdminTheme.fg)
            Text(reason)
                .font(AdminTheme.text(16))
                .foregroundStyle(AdminTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(recordsHairline, lineWidth: 0.5))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("records.refused")
    }
}

// MARK: excerpt

private struct ExcerptSheet: View {
    var source: RecordSource
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                RecordsLabel(text: "\(source.kind.chipLabel) · \(source.dateText)")
                Spacer()
                Button("Done") { dismiss() }
                    .font(AdminTheme.text(16, weight: .medium))
                    .foregroundStyle(AdminTheme.fg)
                    .buttonStyle(.plain)
            }
            Text(source.title)
                .font(AdminTheme.text(22, weight: .semibold))
                .foregroundStyle(AdminTheme.fg)
                .fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(source.excerpt.components(separatedBy: "\n").enumerated()), id: \.offset) { _, line in
                        let used = source.highlights.contains(line)
                        Text(line)
                            .font(AdminTheme.text(15))
                            .foregroundStyle(used ? AdminTheme.fg : AdminTheme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.leading, 10)
                            .overlay(alignment: .leading) { if used { Rectangle().fill(recordsRed).frame(width: 1) } }
                            .textSelection(.enabled)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if source.isExample {
                Text("Example data")
                    .font(AdminTheme.text(12))
                    .foregroundStyle(AdminTheme.dim)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.black.ignoresSafeArea())
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 360)
        #endif
        .accessibilityIdentifier("records.excerpt")
    }
}
