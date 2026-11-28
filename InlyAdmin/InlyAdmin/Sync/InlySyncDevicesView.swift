// Inly, LUV, H3r, BLOODBOOK, Steady and this app were founded, created and are solely owned by Rylan O'Neal Smith (Ry).
// Inly Admin only. Devices: which one you're on, which are paired and online, one-time pairing (show or type a
// code), pairing a browser through the Mac, and the Nearby and iCloud switches.

import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit

struct InlySyncDevicesView: View {
    @State private var sync = InlySyncService.shared
    @State private var typed = ""
    @State private var entering = false
    @Environment(\.dismiss) private var dismiss
    private static let red = Color(red: 0.88, green: 0.19, blue: 0.23)

    var body: some View {
        NavigationStack {
            List {
                Section {
                    row(name: sync.me.name, detail: "This \(kindLabel(sync.me.kind))", on: true)
                } header: { Text("You're on") }

                Section {
                    if sync.devices.isEmpty {
                        Text("No other devices yet. Pair one below.").foregroundStyle(.secondary)
                    }
                    ForEach(sync.devices, id: \.id) { d in
                        let p = sync.online[d.id]
                        row(name: d.name, detail: p.map { "Online · \(InlySyncBridge.label($0.screen ?? "home"))" } ?? "\(kindLabel(d.kind)) · away", on: p != nil)
                            .swipeActions {
                                if sync.peers.contains(where: { $0.id == d.id }) {
                                    Button("Forget", role: .destructive) { sync.forget(d.id) }
                                }
                            }
                    }
                } header: { Text("Your devices") } footer: {
                    Text("Paired devices pick up where you left off: Inly SI chats, Bloodbook and Goals. Inly SI always answers on the iPhone you're holding.")
                }

                Section {
                    if let code = sync.pairCode {
                        VStack(spacing: 8) {
                            Text(spaced(code)).font(.system(size: 34, weight: .light, design: .monospaced)).foregroundStyle(.white)
                            Text("Type this on your other device. It works once, for 5 minutes.").font(.footnote).foregroundStyle(.secondary)
                            Button("Cancel") { sync.cancelPairCode() }.foregroundStyle(Self.red)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                    } else {
                        Button("Show a pairing code") { sync.showPairCode() }
                    }
                    if entering {
                        HStack {
                            TextField("Code from the other device", text: $typed)
                                .keyboardType(.numberPad).textContentType(.oneTimeCode)
                                .font(.system(.body, design: .monospaced))
                            Button("Pair") { sync.enterPairCode(typed); typed = ""; entering = false }
                                .disabled(typed.filter(\.isNumber).count != 6)
                        }
                    } else {
                        Button("Type a code from another device") { entering = true }
                    }
                } header: { Text("Pair a device") } footer: {
                    Text("One time per device. Only devices on your own Wi-Fi can pair, and both show the same check code.")
                }

                Section {
                    if let code = sync.webCode {
                        VStack(spacing: 10) {
                            Text(spaced(code)).font(.system(size: 34, weight: .light, design: .monospaced)).foregroundStyle(.white)
                            if let qr = Self.qr(Self.pairLink(code, base: sync.webURL)) {
                                Image(uiImage: qr).interpolation(.none).resizable().frame(width: 150, height: 150)
                                    .padding(8).background(.white, in: RoundedRectangle(cornerRadius: 8))
                                    .accessibilityLabel("Pairing link as a QR code")
                            }
                            Text("Scan this on a phone or tablet on your Wi-Fi, or open localhost:8737 on the Mac and type the code.").font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    Button(sync.webCode == nil ? "Pair a browser" : "Get a new code") { sync.pairBrowser() }
                } header: { Text("Inly on the web") } footer: {
                    Text("The web app runs on your Mac and is reachable only on your own network. Nothing is hosted online.")
                }

                Section {
                    Toggle("Nearby", isOn: $sync.nearbyOn).tint(Self.red)
                    Toggle("iCloud", isOn: $sync.icloudOn).tint(Self.red).disabled(!InlySyncCloud.available)
                } header: { Text("How devices connect") } footer: {
                    Text(InlySyncCloud.available
                         ? "Nearby connects directly over your Wi-Fi, encrypted, with no server. iCloud is on by default; it keeps an end-to-end encrypted copy in your private iCloud so devices catch up when they're apart. Only your devices hold the key, so Apple stores locked copies only."
                         : "Nearby connects directly over your Wi-Fi, encrypted, with no server. \(InlySyncCloudGate.thisApp == .admin ? InlySyncCloudGate.viaMacText : InlySyncCloudGate.unavailableText + ".")")
                }

                if InlySyncCloud.available, sync.icloudOn, !InlySyncCloud.shared.statusText.isEmpty {
                    Section { Text(InlySyncCloud.shared.statusText).font(.footnote).foregroundStyle(.secondary) }
                }

                if !sync.status.isEmpty {
                    Section { Text(sync.status).font(.footnote).foregroundStyle(.secondary) }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.black)
            .navigationTitle("Devices")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .preferredColorScheme(.dark)
        .onAppear { sync.start() }
    }

    private func row(name: String, detail: String, on: Bool) -> some View {
        HStack(spacing: 10) {
            Circle().fill(on ? Self.red : Color.white.opacity(0.25)).frame(width: 7, height: 7)
                .shadow(color: on ? Self.red : .clear, radius: 3)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).foregroundStyle(.white)
                Text(detail).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func kindLabel(_ k: String) -> String {
        switch k {
        case "iphone": "iPhone"
        case "ipad": "iPad"
        case "mac": "Mac"
        case "web": "browser"
        case "android": "Android"
        default: "device"
        }
    }

    private func spaced(_ c: String) -> String { c.count == 6 ? "\(c.prefix(3)) \(c.suffix(3))" : c }

    /// The code rides in the fragment, which browsers never send to a server.
    static func pairLink(_ code: String, base: String?) -> String {
        // Only local addresses are accepted, so a QR code can never point somewhere public.
        var b = base ?? "http://localhost:8737/"
        if let u = URL(string: b), let h = u.host, !(h == "localhost" || h.hasSuffix(".local")) { b = "http://localhost:8737/" }
        if !b.hasSuffix("/") { b += "/" }
        return b + "#pair=" + code
    }

    static func qr(_ text: String) -> UIImage? {
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(text.utf8)
        f.correctionLevel = "M"
        guard let img = f.outputImage?.transformed(by: CGAffineTransform(scaleX: 6, y: 6)),
              let cg = CIContext().createCGImage(img, from: img.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}
