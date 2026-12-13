// Inly, LUV, H3r, BLOODBOOK and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
//
// The one share component. Same shape as every social app: a preview of the card, Post / Story, then Share, Save Image,
// and Copy Link when (and only when) a real link exists. Model and rules: InlyShareModel.swift.

import SwiftUI

#if canImport(UIKit)
import UIKit
import LinkPresentation

// MARK: - Rendering

enum InlyShareRenderer {
    /// The card as a real 1080x1350 or 1080x1920 picture. The card is laid out in points at 3x, so the pixels are exact.
    @MainActor
    static func image<Card: View>(_ card: Card, format: InlyShareFormat) -> UIImage? {
        let w = CGFloat(format.pointWidth), h = CGFloat(format.pointHeight)
        let renderer = ImageRenderer(content: card.frame(width: w, height: h))
        renderer.scale = CGFloat(InlyShareFormat.renderScale)
        renderer.proposedSize = ProposedViewSize(width: w, height: h)
        renderer.isOpaque = true
        return renderer.uiImage
    }

    @MainActor
    static func file(_ image: UIImage, name: String) -> URL? {
        guard let data = image.pngData() else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do { try data.write(to: url, options: .atomic); return url } catch { return nil }
    }
}

// MARK: - What the system share sheet receives

/// The picture. Its link metadata gives the sheet's header a title, the card and the Inly logo (the shipped file).
final class InlyShareImageSource: NSObject, UIActivityItemSource {
    let image: UIImage
    let item: InlyShareItem
    init(image: UIImage, item: InlyShareItem) { self.image = image; self.item = item }

    func activityViewControllerPlaceholderItem(_ activityViewController: UIActivityViewController) -> Any { image }
    func activityViewController(_ activityViewController: UIActivityViewController,
                                itemForActivityType activityType: UIActivity.ActivityType?) -> Any? { image }
    func activityViewController(_ activityViewController: UIActivityViewController,
                                subjectForActivityType activityType: UIActivity.ActivityType?) -> String { item.title }

    func activityViewControllerLinkMetadata(_ activityViewController: UIActivityViewController) -> LPLinkMetadata? {
        let meta = LPLinkMetadata()
        meta.title = item.title
        meta.imageProvider = NSItemProvider(object: image)
        if let logo = UIImage(named: InlyAppLogo.assetName) { meta.iconProvider = NSItemProvider(object: logo) }
        if let url = item.link { meta.originalURL = url; meta.url = url }
        return meta
    }
}

/// The words that go with the picture. Left out for Save to Photos and Copy, where only the picture belongs.
final class InlyShareCaptionSource: NSObject, UIActivityItemSource {
    let caption: String
    init(_ caption: String) { self.caption = caption }

    func activityViewControllerPlaceholderItem(_ activityViewController: UIActivityViewController) -> Any { caption }
    func activityViewController(_ activityViewController: UIActivityViewController,
                                itemForActivityType activityType: UIActivity.ActivityType?) -> Any? {
        switch activityType {
        case .saveToCameraRoll, .copyToPasteboard, .airDrop, .assignToContact, .print: return nil
        default: return caption
        }
    }
}

struct InlyActivitySheet: UIViewControllerRepresentable {
    var items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// Save to Photos with a real answer (saved, or why not).
final class InlyPhotoSaver: NSObject {
    private var done: ((Bool) -> Void)?
    func save(_ image: UIImage, done: @escaping (Bool) -> Void) {
        self.done = done
        UIImageWriteToSavedPhotosAlbum(image, self, #selector(finished(_:error:context:)), nil)
    }
    @objc private func finished(_ image: UIImage, error: Error?, context: UnsafeMutableRawPointer?) {
        done?(error == nil); done = nil
    }
}

// MARK: - The sheet

struct InlyShareSheet: View {
    var item: InlyShareItem
    /// Builds the card for a format. The call site owns the look; this component owns sizes, saving and sharing.
    var card: (InlyShareFormat) -> AnyView

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var format: InlyShareFormat = .feed
    @State private var images: [InlyShareFormat: UIImage] = [:]
    @State private var activityItems: [Any]?
    @State private var notice: String?
    @State private var saver = InlyPhotoSaver()

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Share")
                    .font(.inly(17, weight: .semibold))
                    .foregroundStyle(HubTheme.fg)
                Spacer()
                Button("Done") { dismiss() }
                    .font(.inly(16, weight: .medium))
                    .foregroundStyle(HubTheme.fg)
                    .frame(minWidth: 44, minHeight: 44)
            }
            .padding(.horizontal, 20)
            .padding(.top, 6)

            formatPicker
                .padding(.top, 4)

            preview
                .padding(.horizontal, 28)
                .padding(.top, 14)
                .frame(maxHeight: .infinity)

            Text(notice ?? " ")
                .font(.inly(13, weight: .medium))
                .foregroundStyle(HubTheme.muted)
                .frame(height: 22)
                .accessibilityHidden(notice == nil)

            actions
                .padding(.horizontal, 20)
                .padding(.bottom, 14)
        }
        .background(HubTheme.bg.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .task(id: format) { render(format) }
        .sheet(isPresented: Binding(get: { activityItems != nil }, set: { if !$0 { activityItems = nil } })) {
            InlyActivitySheet(items: activityItems ?? []).ignoresSafeArea()
        }
    }

    // Post / Story, two pills, Inly Red when chosen.
    private var formatPicker: some View {
        HStack(spacing: 8) {
            ForEach(InlyShareFormat.allCases) { f in
                Button {
                    HubHaptics.select()
                    format = f
                } label: {
                    Text(f.label)
                        .font(.inly(15, weight: .semibold))
                        .foregroundStyle(HubTheme.fg)
                        .frame(width: 92, height: 44)
                        .background(Capsule().fill(format == f ? InlyPalette.mark : Color.white.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(f == .feed ? "Post, 4 by 5" : "Story, 9 by 16")
                .accessibilityAddTraits(format == f ? .isSelected : [])
            }
        }
    }

    @ViewBuilder private var preview: some View {
        let ratio = CGFloat(format.pixelWidth) / CGFloat(format.pixelHeight)
        Group {
            if let img = images[format] {
                Image(uiImage: img).resizable().scaledToFit()
                    .accessibilityLabel("Preview of the card, \(format.label)")
            } else {
                Rectangle().fill(Color.white.opacity(0.05)).aspectRatio(ratio, contentMode: .fit)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.white.opacity(0.10), lineWidth: 0.5))
    }

    private var actions: some View {
        HStack(spacing: 10) {
            actionButton("Share", "square.and.arrow.up", prominent: true) { share() }
            actionButton("Save Image", "arrow.down.to.line") { save() }
            // Only when a real link exists. No link is ever invented.
            if item.canCopyLink { actionButton("Copy Link", "link") { copyLink() } }
        }
    }

    private func actionButton(_ title: String, _ symbol: String, prominent: Bool = false,
                              _ run: @escaping () -> Void) -> some View {
        Button {
            HubHaptics.select()
            run()
        } label: {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.inly(17, weight: .semibold))
                Text(title).font(.inly(13, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .foregroundStyle(HubTheme.fg)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(prominent ? InlyPalette.mark : Color.white.opacity(0.08)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    // MARK: Actions

    private func render(_ f: InlyShareFormat) {
        guard images[f] == nil else { return }
        if let img = InlyShareRenderer.image(card(f), format: f) { images[f] = img }
    }

    private func current() -> UIImage? {
        render(format)
        return images[format]
    }

    private func share() {
        guard let img = current() else { say(String(localized: "Couldn't make the card.")); return }
        var items: [Any] = [InlyShareImageSource(image: img, item: item), InlyShareCaptionSource(item.caption)]
        if let url = item.link { items.append(url) }
        activityItems = items
    }

    private func save() {
        guard let img = current() else { say(String(localized: "Couldn't make the card.")); return }
        saver.save(img) { ok in
            DispatchQueue.main.async {
                if ok { HubHaptics.success() }
                say(ok ? "Saved to Photos." : "Couldn't save. Allow Photos in Settings.")
            }
        }
    }

    private func copyLink() {
        guard let url = item.link else { return }
        UIPasteboard.general.url = url
        HubHaptics.success()
        say(String(localized: "Link copied."))
    }

    private func say(_ text: String) {
        if reduceMotion { notice = text } else { withAnimation(.easeOut(duration: 0.2)) { notice = text } }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            notice = nil
        }
    }
}

// MARK: - The button a call site drops in

/// Share button. Cards with a picture open the sheet above; a text-only share (a diagnostics report) opens the system
/// sheet directly. Never builds a link on its own.
struct InlyShareButton<Content: View>: View {
    var item: InlyShareItem
    var card: ((InlyShareFormat) -> AnyView)? = nil
    @ViewBuilder var label: () -> Content

    @State private var sheet = false

    var body: some View {
        Button {
            HubHaptics.select()
            sheet = true
        } label: { label() }
        .sheet(isPresented: $sheet) {
            if item.kind.hasImageCard, let card {
                InlyShareSheet(item: item, card: card)
                    .presentationDetents([.large])
                    .presentationBackground(HubTheme.bg)
            } else {
                InlyActivitySheet(items: [item.plainText ?? item.caption]).ignoresSafeArea()
                    .presentationDetents([.medium, .large])
            }
        }
    }
}
#endif
