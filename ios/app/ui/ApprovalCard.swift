// A step waiting for you: Allow, Deny, Allow for 1 hour, or Always allow after Face ID.
import SwiftUI

/// A serious step on the Mac (send, post, delete, pay…) waiting for Allow or Deny.
struct ApprovalCard: View {
    @Environment(AppModel.self) private var app
    let item: ChatItem
    @State private var working = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: item.risky ? "exclamationmark.shield.fill" : "hand.raised.fill").foregroundStyle(Jv.amber)
                Text(item.status == .pending ? "Needs your approval" : item.status == .allowed ? "Allowed" : "Denied")
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
            }
            Text(item.text).font(.body.weight(.medium))
            if let detail = item.detail, !detail.isEmpty {
                Text(detail).font(.system(.footnote, design: .monospaced)).foregroundStyle(.secondary)
                    .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Jv.bg, in: RoundedRectangle(cornerRadius: 10))
            }
            if item.status == .pending {
                if let key = item.alwaysKey {
                    HStack(spacing: 10) {
                        if item.canGrant { button("Allow for 1 hour", .allowHour, prominent: false) }
                        alwaysButton(key)
                    }
                }
                HStack(spacing: 10) {
                    button("Deny", .deny, prominent: false)
                    if item.canGrant && item.alwaysKey == nil { button("Allow for 1 hour", .allowHour, prominent: false) }
                    button("Allow", .allow, prominent: true)
                }
                Text("Allow asks for Face ID. You can also look at the Mac's screen in the Mac tab first.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .card(18)
    }

    private func button(_ title: String, _ d: JarvisClient.Decision, prominent: Bool) -> some View {
        Button {
            working = true
            Task { await app.chat.decide(item, d); working = false }
        } label: {
            Text(title).font(.callout.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 6)
        }
        .buttonStyle(.borderedProminent)
        .tint(prominent ? Jv.ink : Color.black.opacity(0.06))
        .foregroundStyle(prominent ? Color.white : Color.primary)
        .disabled(working)
    }

    private func alwaysButton(_ key: String) -> some View {
        Button {
            working = true
            Task {
                if let why = await app.alwaysAllow(key: key, text: item.text) { app.chat.error = why }
                await app.chat.refresh()
                working = false
            }
        } label: {
            Text("Always allow").font(.callout.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 6)
        }
        .buttonStyle(.borderedProminent)
        .tint(Color.black.opacity(0.06))
        .foregroundStyle(Color.primary)
        .disabled(working)
    }
}

// MARK: - Past chats
