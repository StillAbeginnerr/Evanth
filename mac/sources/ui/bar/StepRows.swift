// Working steps and the collapsible "Thinking…" row above each answer.
import AppKit
import SwiftUI

/// One step Jarvis took, as a quiet line with a leading mark.
struct StepRow: View {
    let text: String
    var body: some View {
        let clean = text.replacingOccurrences(of: "`", with: "")
        let done = clean.hasPrefix("✓")
        let body = done ? String(clean.dropFirst()).trimmingCharacters(in: .whitespaces) : clean
        HStack(spacing: 8) {
            if done {
                Image(systemName: "checkmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Jv.cyan)
                    .frame(width: 14)
            } else if body.hasSuffix("…") {
                ProgressView().controlSize(.mini).frame(width: 14)
            } else {
                Circle().fill(Color.secondary.opacity(0.6)).frame(width: 4, height: 4).frame(width: 14)
            }
            Text(body).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
        }
    }
}

/// Jarvis's reasoning, collapsed to one line; click to read it in full.
struct ThinkingRow: View {
    let text: String
    let live: Bool
    @State private var open = false
    @AppStorage("showThinking") private var show = true

    var body: some View {
        if show {
            VStack(alignment: .leading, spacing: 8) {
                Button { open.toggle() } label: {
                    HStack(spacing: 8) {
                        Group {
                            if live { ProgressView().controlSize(.mini) }
                            else { Image(systemName: "sparkle").font(.system(size: 10, weight: .semibold)).foregroundStyle(Jv.cyan) }
                        }
                        .frame(width: 14)
                        Text(live ? "Thinking" : "Thought process").font(.system(size: 12, weight: .medium))
                        if live && !open {
                            Text(lastLine).font(.system(size: 12)).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.tail)
                        }
                        Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold))
                            .rotationEffect(.degrees(open ? 90 : 0))
                        Spacer(minLength: 0)
                    }
                    .foregroundStyle(.secondary)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if open {
                    Text(text)
                        .font(.system(size: 12))
                        .lineSpacing(3)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .padding(.leading, 12)
                        .overlay(alignment: .leading) { Rectangle().fill(Color.secondary.opacity(0.25)).frame(width: 1) }
                        .padding(.leading, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .animation(.easeOut(duration: 0.15), value: open)
        }
    }

    /// The sentence being written right now, from its start.
    private var lastLine: String {
        let flat = text.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
        let parts = flat.components(separatedBy: ". ")
        return parts.last ?? flat
    }
}
