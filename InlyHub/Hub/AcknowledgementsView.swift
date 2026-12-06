// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Acknowledgements lists only third-party work that actually ships in the Hub bundle.
// License texts are bundled resources (see Acknowledgements.json); they are not hardcoded here.

import SwiftUI

struct AcknowledgementsEntry: Identifiable, Hashable, Codable, Sendable {
    var id: String
    var title: String
    var licenseName: String
    var resource: String
    var ext: String
}

enum AcknowledgementsStore {
    private struct File: Codable, Sendable {
        var entries: [AcknowledgementsEntry]
    }

    static let catalogResource = "Acknowledgements"
    static let catalogExt = "json"

    static func load(from bundle: Bundle = .main) -> [AcknowledgementsEntry] {
        guard let url = locate(catalogResource, ext: catalogExt, in: bundle),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(File.self, from: data)
        else { return [] }
        return file.entries
    }

    static func licenseText(for entry: AcknowledgementsEntry, in bundle: Bundle = .main) -> String {
        guard let url = locate(entry.resource, ext: entry.ext, in: bundle),
              let text = try? String(contentsOf: url, encoding: .utf8)
        else { return "" }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Finds a resource by name, including files kept in bundle subfolders (Fonts, CalmVoice, Legal).
    static func locate(_ name: String, ext: String, in bundle: Bundle) -> URL? {
        if let url = bundle.url(forResource: name, withExtension: ext) { return url }
        for sub in ["Legal", "Fonts", "CalmVoice"] {
            if let url = bundle.url(forResource: name, withExtension: ext, subdirectory: sub) { return url }
        }
        guard let root = bundle.resourceURL else { return nil }
        let wanted = "\(name).\(ext)"
        if let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
            for case let url as URL in e where url.lastPathComponent == wanted {
                return url
            }
        }
        return nil
    }
}

/// Clean list of shipped third-party work. The parent Settings stack pushes the license page.
struct AcknowledgementsView: View {
    var entries: [AcknowledgementsEntry] = AcknowledgementsStore.load()
    var onOpen: (AcknowledgementsEntry) -> Void

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                    if index > 0 {
                        Rectangle()
                            .fill(Color.white.opacity(0.10))
                            .frame(height: 0.5)
                    }
                    Button {
                        onOpen(entry)
                    } label: {
                        HStack(alignment: .center, spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(entry.title)
                                    .font(.inly(17, weight: .regular))
                                    .foregroundStyle(HubTheme.fg)
                                Text(entry.licenseName)
                                    .font(.inly(13, weight: .regular))
                                    .foregroundStyle(HubTheme.descriptionGrey)
                            }
                            Spacer(minLength: 8)
                            Image(systemName: "chevron.right")
                                .font(.inly(13, weight: .semibold))
                                .foregroundStyle(Color.white.opacity(0.28))
                        }
                        .padding(.vertical, 16)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("acknowledgements.\(entry.id)")
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isButton)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)
            .padding(.bottom, HubTheme.dockClearance + 28)
        }
        .background(HubTheme.bg)
        .navigationTitle("Acknowledgements")
        .navigationBarTitleDisplayMode(.large)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .accessibilityIdentifier("acknowledgements.list")
    }
}

struct AcknowledgementsLicenseView: View {
    var entry: AcknowledgementsEntry
    var text: String

    init(entry: AcknowledgementsEntry, text: String? = nil) {
        self.entry = entry
        self.text = text ?? AcknowledgementsStore.licenseText(for: entry)
    }

    var body: some View {
        ScrollView {
            Text(text)
                .font(.inly(15, weight: .regular))
                .foregroundStyle(Color.white.opacity(0.82))
                .lineSpacing(5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
                .padding(.horizontal, 24)
                .padding(.top, 8)
                .padding(.bottom, HubTheme.dockClearance + 28)
        }
        .background(HubTheme.bg)
        .navigationTitle(entry.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .accessibilityIdentifier("acknowledgements.detail.\(entry.id)")
    }
}
