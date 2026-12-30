// One item in the answer card: a message, an error, or an approval card with Allow and Deny.
import AppKit
import SwiftUI

struct BarItemView: View {
    let item: ChatItem
    @ObservedObject var session: ChatSession

    var body: some View {
        switch item.role {
        case .user:
            Text(item.text)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .padding(.top, 2)
        case .assistant:
            Text(md(item.text))
                .font(.system(size: UserDefaults.standard.bool(forKey: "studyMode") ? 18 : 15))
                .lineSpacing(5)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .activity:
            if let id = item.autoContinueID {
                HStack(spacing: 8) {
                    StepRow(text: item.text)
                    Spacer(minLength: 4)
                    Button("Cancel") { AutoContinue.shared.cancel(id) }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Jv.cyan)
                        .accessibilityLabel("Cancel auto-continue")
                }
            } else {
                StepRow(text: item.text)
            }
        case .error:
            Label(item.text, systemImage: "exclamationmark.triangle").font(.system(size: 12)).foregroundStyle(.red)
        case .approval:
            approval
        case .thinking:
            ThinkingRow(text: item.text, live: session.busy && session.items.last?.id == item.id)
        }
    }

    private var approval: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: item.risky ? "exclamationmark.shield.fill" : "hand.tap")
                    .foregroundStyle(item.risky ? Color.orange : Jv.cyan)
                Text(item.text).font(Jv.heading(14.5))
            }
            if item.risky {
                Text("This might send, post, delete or buy something. Check before allowing.")
                    .font(.system(size: 12))
                    .foregroundStyle(.orange)
            }
            if item.status == .pending, let detail = item.detail {
                VStack(alignment: .leading, spacing: 4) {
                    Text("What \(Brand.name) typed in this task").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                    Text(detail).font(.system(size: 12)).textSelection(.enabled).lineLimit(10)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.06)))
            }
            if item.status == .pending, let image = item.image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxHeight: 200)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.black.opacity(0.1)))
                    .accessibilityLabel("Screenshot of the window before this step")
            }
            switch item.status {
            case .pending:
                HStack(spacing: 8) {
                    PillButton(title: item.text.hasSuffix("Keep going?") ? "Keep going" : "Allow", primary: true) { session.decide(item.id, .allow) }
                    if item.canGrant {
                        PillButton(title: "Allow for 1 hour") { session.decide(item.id, .allowHour) }
                    }
                    PillButton(title: item.text.hasSuffix("Keep going?") ? "Pause" : "Deny") { session.decide(item.id, .deny) }
                }
            case .allowed:
                Text("Allowed").font(.system(size: 12)).foregroundStyle(.green)
            case .denied:
                Text("Denied").font(.system(size: 12)).foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Jv.cyan.opacity(0.12)))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Jv.cyan.opacity(0.45), lineWidth: 1))
    }
}
