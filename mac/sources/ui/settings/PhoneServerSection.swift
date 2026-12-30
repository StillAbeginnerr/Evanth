// Settings → iPhone app: turn the connection on, the pairing QR code and the access code.
import AppKit
import CoreImage
import SwiftUI

struct PhoneServerSection: View {
    @ObservedObject var server = PhoneServer.shared
    @State private var showSteps = false

    var body: some View {
        Section("iPhone · fast connection on the same Wi-Fi") {
            Toggle(isOn: $server.enabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Answer my iPhone directly (2–5 seconds)")
                    Text("Your Shortcut talks straight to \(Brand.name) on your home Wi-Fi, protected by a private access code. Away from home it works through Tailscale, or use the iCloud option above.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if server.enabled {
                Text(server.status).font(.caption).foregroundStyle(.secondary)
                Text(server.tlsFingerprint == nil
                     ? "Encrypted connection unavailable: the \(Brand.name) app uses the plain connection with signed requests."
                     : "The \(Brand.name) app connects encrypted (port \(PhoneServer.tlsPort)) and signs every request. The Shortcut uses the plain port.")
                    .font(.caption).foregroundStyle(.secondary)
                copyRow("Address", server.url)
                copyRow("Access code", server.token)
                HStack(alignment: .top, spacing: 16) {
                    if let qr = PhoneServerSection.qr(server.pairingLink) {
                        Image(nsImage: qr).interpolation(.none).resizable().frame(width: 150, height: 150)
                            .accessibilityLabel("Pairing code for the \(Brand.name) iPhone app")
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("\(Brand.name) iPhone app").fontWeight(.semibold)
                        Text("Scan this with the \(Brand.name) app on your iPhone to pair it. The code contains your access code, so don't share it.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                HStack {
                    Spacer()
                    Button("New access code") { server.regenerateToken() }
                }
                DisclosureGroup("Set up the “Ask \(Brand.name)” Shortcut (3 actions)", isExpanded: $showSteps) {
                    Text("""
                    In Shortcuts on your iPhone: tap +, name it “Ask \(Brand.name)”, then add:

                    1. Ask for Input. Type: Text. Prompt: What should \(Brand.name) do?
                    2. Get Contents of URL.
                       • URL: \(server.url)
                       • Method: POST
                       • Headers: add one. Key: X-Jarvis-Token  Value: \(server.token)
                       • Request Body: Form. Add a field: Key q, type Text, value Provided Input
                    3. Speak Text: Contents of URL   (or Show Result)

                    The first time, allow the Shortcut to use your local network, and on the Mac allow \(Brand.name) to accept incoming connections if asked.
                    """)
                    .font(.callout).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    static func qr(_ text: String) -> NSImage? {
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(Data(text.utf8), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let out = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 8, y: 8)) else { return nil }
        let rep = NSCIImageRep(ciImage: out)
        let img = NSImage(size: rep.size)
        img.addRepresentation(rep)
        return img
    }

    private func copyRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text(value).font(.system(.body, design: .monospaced)).textSelection(.enabled).lineLimit(1)
            Button("Copy") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(value, forType: .string)
            }
        }
    }
}
