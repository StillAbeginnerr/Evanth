// Chat with Jarvis on the Mac: live answers, its steps as they happen, and approvals behind Face ID.
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct ChatView: View {
    @Environment(AppModel.self) private var app
    @State private var input = ""
    @State private var showPast = false
    @State private var attachments: [Attachment] = []
    @State private var photoPick: [PhotosPickerItem] = []
    @State private var showFiles = false
    @State private var showPhotos = false
    @State private var photoError: String?
    @State private var voice = Voice()
    @AppStorage("readReplies") private var readReplies = false
    @FocusState private var focused: Bool

    private var chat: ChatModel { app.chat }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                Backdrop()
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 12) {
                            if app.offline && !chat.items.isEmpty, let id = chat.chatId {
                                OfflineBanner(saved: app.savedDate(OfflineCache.chat(id)))
                            }
                            if chat.items.isEmpty { empty }
                            ForEach(ChatRow.build(chat.items)) { row in
                                switch row {
                                case .item(let item): ItemRow(item: item).id(item.id)
                                case .activity(let id, let items): ActivityGroup(items: items).id(id)
                                }
                            }
                            if let error = chat.error { ErrorBanner(text: error) }
                            Color.clear.frame(height: 90).id("bottom")
                        }
                        .padding(.horizontal)
                        .padding(.top, 8)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .onChange(of: chat.items) { _, _ in
                        withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("bottom", anchor: .bottom) }
                    }
                    .onChange(of: chat.busy) { _, busy in
                        // When Jarvis finishes a reply, read it aloud if the user turned that on.
                        guard !busy, readReplies, let reply = chat.items.last(where: { $0.role == .assistant }) else { return }
                        voice.speak(reply.text)
                    }
                }
                composer
            }
            .navigationTitle(chat.macApp.isEmpty ? "\(Brand.name)" : "\(Brand.name) · \(chat.macApp)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showPast = true } label: { Image(systemName: "clock.arrow.circlepath") }
                        .accessibilityLabel("Past chats")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { Task { await chat.newChat() } } label: { Image(systemName: "square.and.pencil") }
                        .accessibilityLabel("New chat")
                        .disabled(chat.items.isEmpty)
                }
            }
            .sheet(isPresented: $showPast) { PastChatsView { showPast = false } }
        }
        .onAppear { if chat.chatId != nil { chat.startPolling() } }
        .onDisappear { chat.stopPolling() }
    }

    private var empty: some View {
        VStack(spacing: 16) {
            JarvisRing(size: 40).padding(.top, 60)
            Text("Ask your Mac anything").font(.title2.bold())
            Text("\(Brand.name) answers on the Mac and can act in its apps. Anything serious waits for you here, behind Face ID.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary).padding(.horizontal, 24)
        }
        .frame(maxWidth: .infinity)
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !attachments.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(attachments) { file in
                            HStack(spacing: 6) {
                                Image(systemName: file.name.lowercased().hasSuffix(".pdf") ? "doc.fill" : "photo.fill")
                                Text(file.name).font(.caption).lineLimit(1)
                                Button { attachments.removeAll { $0.id == file.id } } label: { Image(systemName: "xmark.circle.fill") }
                            }
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(Capsule().fill(Color.secondary.opacity(0.15)))
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
            if let photoError {
                Text(photoError).font(.caption).foregroundStyle(.red).padding(.horizontal, 16)
            }
            composerRow
        }
        .padding(.bottom, 8)
        .onChange(of: photoPick) { _, items in Task { await loadPhotos(items) } }
        .photosPicker(isPresented: $showPhotos, selection: $photoPick, maxSelectionCount: 4, matching: .images)
        .fileImporter(isPresented: $showFiles, allowedContentTypes: [.pdf], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            for url in urls {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                if let data = try? Data(contentsOf: url), data.count <= 25_000_000 {
                    attachments.append(Attachment(name: url.lastPathComponent, data: data))
                }
            }
        }
        .onChange(of: voice.transcript) { _, text in if voice.listening { input = text } }
        .onAppear { voice.onFinish = sendDictation }
    }

    private var composerRow: some View {
        HStack(spacing: 12) {
            Menu {
                Button { showFiles = true } label: { Label("PDF", systemImage: "doc") }
                Toggle(isOn: $readReplies) { Label("Read replies aloud", systemImage: "speaker.wave.2") }
            } label: {
                Image(systemName: "plus").font(.system(size: 16, weight: .semibold)).frame(width: 30, height: 30)
            }
            .accessibilityLabel("Attach")
            Button { showPhotos = true } label: {
                Image(systemName: "photo").font(.system(size: 16, weight: .semibold)).frame(width: 30, height: 30)
            }
            .accessibilityLabel("Attach photo")
            JarvisRing(mode: chat.pendingApproval != nil ? .waiting : (chat.busy || chat.sending ? .working : .idle), size: 22)
            TextField(chat.busy ? "\(Brand.name) is working…" : "Ask anything", text: $input, axis: .vertical)
                .lineLimit(1...5)
                .focused($focused)
                .submitLabel(.send)
                .onSubmit(send)
            Button { voice.toggle() } label: {
                Image(systemName: voice.listening ? "mic.fill" : "mic")
                    .font(.system(size: 16, weight: .semibold)).foregroundStyle(voice.listening ? .red : .primary)
                    .frame(width: 30, height: 30)
            }
            .accessibilityLabel(voice.listening ? "Stop dictation" : "Dictate")
            if chat.busy {
                Button { Task { await chat.stop() } } label: {
                    Image(systemName: "stop.fill").font(.system(size: 14, weight: .bold))
                        .frame(width: 34, height: 34).background(Circle().fill(Jv.ink)).foregroundStyle(.white)
                }
                .accessibilityLabel("Stop")
            } else {
                Button(action: send) {
                    Image(systemName: "arrow.up").font(.system(size: 15, weight: .bold))
                        .frame(width: 34, height: 34).background(Circle().fill(Jv.ink)).foregroundStyle(.white)
                }
                .disabled((input.trimmingCharacters(in: .whitespaces).isEmpty && attachments.isEmpty) || chat.sending)
                .accessibilityLabel("Send")
            }
        }
        .padding(.leading, 16).padding(.trailing, 8).padding(.vertical, 8)
        .glass(28)
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }

    private func send() {
        let text = input
        let files = attachments
        guard !(text.trimmingCharacters(in: .whitespaces).isEmpty && files.isEmpty), !chat.busy else { return }
        if voice.listening { voice.stop() }
        input = ""
        attachments = []
        photoPick = []
        photoError = nil
        Task { await chat.send(text, attachments: files) }
    }

    /// Dictation ended: send what was heard the same way the Send button does. Nothing heard, nothing sent.
    private func sendDictation(_ text: String) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        input = text
        send()
    }

    private func loadPhotos(_ items: [PhotosPickerItem]) async {
        guard !items.isEmpty else { return }
        var loaded: [Attachment] = []
        var failed = 0
        var reason = ""
        for (i, item) in items.enumerated() {
            let data: Data
            do {
                guard let d = try await item.loadTransferable(type: Data.self) else {
                    failed += 1; reason = "Couldn't load photo from iCloud"; continue
                }
                data = d
            } catch {
                failed += 1; reason = "Couldn't load photo from iCloud (\(error.localizedDescription))"; continue
            }
            let small = await Task.detached(priority: .userInitiated) { ImageShrink.jpeg(from: data, maxSide: 1600) }.value
            guard let small else { failed += 1; reason = "Couldn't convert photo"; continue }
            loaded.append(Attachment(name: "photo-\(i + 1).jpg", data: small))
        }
        attachments.append(contentsOf: loaded)
        photoError = failed == 0 ? nil : "\(reason). \(failed) of \(items.count) photo\(items.count == 1 ? "" : "s") failed."
        photoPick = []
    }
}

// MARK: - One line of the chat
