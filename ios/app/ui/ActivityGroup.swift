// A clean chat: your messages and the answers up front; steps, thinking and settled approvals folded under each answer.
import SwiftUI

/// One row of the chat as shown: a message, or the folded activity behind an answer.
enum ChatRow: Identifiable, Equatable {
    case item(ChatItem)
    case activity(id: String, items: [ChatItem])

    var id: String {
        switch self {
        case .item(let i): return i.id
        case .activity(let id, _): return id
        }
    }

    /// Steps, thinking and already-answered approvals are folded; messages, errors and pending approvals stay visible.
    static func isActivity(_ i: ChatItem) -> Bool {
        switch i.role {
        case .activity, .thinking: return true
        case .approval: return i.status != .pending
        case .user, .assistant, .error: return false
        }
    }

    /// Groups the activity of each turn under that turn's answer (or at the end while it's still working).
    static func build(_ items: [ChatItem]) -> [ChatRow] {
        var rows: [ChatRow] = []
        var folded: [ChatItem] = []
        func flush() {
            guard let first = folded.first else { return }
            rows.append(.activity(id: "activity-" + first.id, items: folded))
            folded = []
        }
        for i in items {
            if isActivity(i) { folded.append(i); continue }
            if i.role == .user { flush() }
            rows.append(.item(i))
            if i.role == .assistant { flush() }
        }
        flush()
        return rows
    }
}

/// "Show activity", collapsed by default: what Jarvis did on the Mac for this answer.
struct ActivityGroup: View {
    let items: [ChatItem]
    @State private var open = false

    var body: some View {
        DisclosureGroup(isExpanded: $open) {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(items) { line($0) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 4)
        } label: {
            Label(open ? "Hide activity" : "Show activity", systemImage: "list.bullet")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .tint(.secondary)
        .padding(.horizontal, 4)
        .accessibilityHint("\(items.count) steps")
    }

    @ViewBuilder private func line(_ i: ChatItem) -> some View {
        switch i.role {
        case .thinking:
            ItemRow(item: i)
        case .approval:
            Label(i.text, systemImage: i.status == .allowed ? "checkmark.circle" : "xmark.circle")
                .font(.footnote).foregroundStyle(.secondary)
                .accessibilityLabel("\(i.status == .allowed ? "Allowed" : "Denied"): \(i.text)")
        default:
            Text(i.text).font(.footnote).foregroundStyle(.secondary)
        }
    }
}
