// Share to Jarvis: send a link or text from any app to Jarvis on your Mac, with an optional instruction.
// It starts a chat on the Mac; the Jarvis app opens that chat the next time you open it.
import SwiftUI
import UIKit
import UniformTypeIdentifiers

final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        let model = ShareModel { [weak self] in
            self?.extensionContext?.completeRequest(returningItems: nil)
        }
        let host = UIHostingController(rootView: ShareView(model: model))
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
        let providers = (extensionContext?.inputItems as? [NSExtensionItem] ?? []).flatMap { $0.attachments ?? [] }
        Task { await model.load(providers) }
    }
}

@MainActor @Observable
final class ShareModel {
    enum State: Equatable { case loading, ready, sending, sent, failed(String) }

    var content = ""
    var instruction = ""
    var state: State = .loading
    let pairing = Pairing.load()
    private let close: () -> Void

    init(close: @escaping () -> Void) { self.close = close }

    func load(_ providers: [NSItemProvider]) async {
        var parts: [String] = []
        for p in providers {
            if p.hasItemConformingToTypeIdentifier(UTType.url.identifier), let url = await Self.loadURL(p) {
                parts.append(url)
            } else if p.hasItemConformingToTypeIdentifier(UTType.plainText.identifier), let text = await Self.loadText(p) {
                parts.append(text)
            }
        }
        content = parts.joined(separator: "\n")
        state = .ready
    }

    private static func loadURL(_ p: NSItemProvider) async -> String? {
        await withCheckedContinuation { cont in
            _ = p.loadObject(ofClass: URL.self) { url, _ in cont.resume(returning: url?.absoluteString) }
        }
    }

    private static func loadText(_ p: NSItemProvider) async -> String? {
        await withCheckedContinuation { cont in
            _ = p.loadObject(ofClass: NSString.self) { obj, _ in cont.resume(returning: (obj as? NSString).map { String($0) }) }
        }
    }

    func send() async {
        guard let pairing else { state = .failed("Open \(Brand.name) on this iPhone and pair it with your Mac first."); return }
        let text = instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Here's something I shared with you:\n\n\(content)"
            : "\(instruction)\n\n\(content)"
        state = .sending
        do {
            SharedStore.sharedChatID = try await JarvisClient(pairing: pairing).send(text, chatId: nil)
            state = .sent
            try? await Task.sleep(for: .seconds(1))
            close()
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    func cancel() { close() }
}

struct ShareView: View {
    @Bindable var model: ShareModel
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(model.content.isEmpty ? (model.state == .loading ? "Loading…" : "Nothing to share") : model.content)
                        .font(.callout).foregroundStyle(.secondary).lineLimit(6)
                } header: { Text("Sharing").textCase(nil) }
                Section {
                    TextField("What should \(Brand.name) do? (optional)", text: $model.instruction, axis: .vertical)
                        .lineLimit(1...4)
                        .focused($focused)
                } footer: {
                    Text("For example “summarize this” or “add it to my reading list”. Anything serious still waits for your approval.")
                }
                switch model.state {
                case .sent: Section { Label("Sent to your Mac", systemImage: "checkmark.circle") }
                case .failed(let why): Section { Label(why, systemImage: "exclamationmark.circle") }
                default: EmptyView()
                }
            }
            .navigationTitle("Share to \(Brand.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { model.cancel() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(model.state == .sending ? "Sending…" : "Send") { Task { await model.send() } }
                        .disabled(model.content.isEmpty || model.state == .sending || model.state == .sent)
                }
            }
        }
        .tint(.black)
        .onAppear { focused = true }
    }
}
