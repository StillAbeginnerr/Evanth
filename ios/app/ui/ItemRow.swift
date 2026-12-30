// One line in a phone chat: your message, Jarvis's answer, a step, a thought or an error.
import SwiftUI

struct ItemRow: View {
    @Environment(AppModel.self) private var app
    let item: ChatItem
    @State private var showThinking = false

    var body: some View {
        switch item.role {
        case .user:
            HStack {
                Spacer(minLength: 50)
                Text(item.text)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .foregroundStyle(.white)
                    .background(Jv.ink, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .contextMenu {
                        Button { UIPasteboard.general.string = item.text; Haptics.tap() } label: {
                            Label("Copy", systemImage: "doc.on.doc")
                        }
                    }
            }
        case .assistant:
            VStack(alignment: .leading, spacing: 10) {
                Text(Jv.markdown(item.text)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 18) {
                    Button { UIPasteboard.general.string = item.text; Haptics.tap() } label: { Image(systemName: "doc.on.doc") }
                        .accessibilityLabel("Copy")
                    ShareLink(item: item.text) { Image(systemName: "square.and.arrow.up") }
                    Spacer()
                    Button { Task { await app.chat.rate(item, 1) } } label: {
                        Image(systemName: item.rating == 1 ? "hand.thumbsup.fill" : "hand.thumbsup")
                    }
                    .accessibilityLabel("Good answer")
                    Button { Task { await app.chat.rate(item, -1) } } label: {
                        Image(systemName: item.rating == -1 ? "hand.thumbsdown.fill" : "hand.thumbsdown")
                    }
                    .accessibilityLabel("Bad answer")
                }
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
            }
            .padding(14)
            .card(18)
        case .thinking:
            DisclosureGroup(isExpanded: $showThinking) {
                Text(item.text).font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            } label: {
                Label("Thinking…", systemImage: "sparkles").font(.footnote).foregroundStyle(.secondary)
            }
            .tint(.secondary)
            .padding(.horizontal, 4)
        case .activity:
            Text(item.text).font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4)
        case .error:
            Label(item.text, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(Jv.amber).padding(.horizontal, 4)
        case .approval:
            ApprovalCard(item: item)
        }
    }
}
