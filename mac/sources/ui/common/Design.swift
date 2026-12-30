// The look shared with the landing page: one cyan ring as the only accent, glass, tight headings.
import AppKit
import SwiftUI

enum Jv {
    static let cyan = Color(red: 0.133, green: 0.827, blue: 0.933)          // #22d3ee
    static let cyanText = Color(red: 0.016, green: 0.165, blue: 0.2)         // #042a33, text on cyan
    static let dawn = Color(red: 0.957, green: 0.722, blue: 0.549)           // #f4b88c, warm second accent
    // The top-right HUD ring's states (Persona.swift): brighter cyan while listening, palest while speaking.
    static let ringListening = Color(red: 0.27, green: 0.88, blue: 1)
    static let ringSpeaking = Color(red: 0.55, green: 0.95, blue: 1)
    static let ringWorking = Color(red: 0.27, green: 0.7, blue: 1)

    /// Headings: SF Pro, bold, tracked tight (the app's stand-in for Inter Tight).
    static func heading(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight)
    }
}

/// The Jarvis ring: still and glowing at rest, spinning while working, breathing while listening.
struct JarvisRing: View {
    enum Mode { case idle, working, listening }
    var mode: Mode = .idle
    var size: CGFloat = 22
    @State private var spin = false
    @State private var breathe = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let line = max(2, size * 0.14)
        ZStack {
            Circle()
                .strokeBorder(Jv.cyan.opacity(mode == .working ? 0.25 : 1), lineWidth: line)
            if mode == .working {
                Circle()
                    .trim(from: 0, to: 0.7)
                    .stroke(Jv.cyan, style: StrokeStyle(lineWidth: line, lineCap: .round))
                    .padding(line / 2)
                    .rotationEffect(.degrees(spin ? 360 : 0))
            }
        }
        .frame(width: size, height: size)
        .shadow(color: Jv.cyan.opacity(breathe ? 0.3 : 0.55), radius: breathe ? 2 : 4)
        .scaleEffect(mode == .listening && breathe ? 1.12 : 1)
        .onAppear { animate() }
        .onChange(of: mode) { _, _ in animate() }
        .accessibilityHidden(true)
    }

    private func animate() {
        guard !reduceMotion else { return }
        spin = false
        breathe = false
        if mode == .working {
            withAnimation(.linear(duration: 0.9).repeatForever(autoreverses: false)) { spin = true }
        } else if mode == .listening {
            withAnimation(.easeInOut(duration: 0.8).repeatForever()) { breathe = true }
        }
    }
}

/// Small section label used inside glass cards.
struct CardLabel: View {
    let text: String
    var trailing: String? = nil
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(text).font(Jv.heading(13.5)).tracking(-0.1)
            Spacer()
            if let trailing { Text(trailing).font(.system(size: 12)).foregroundStyle(.secondary) }
        }
    }
}

// MARK: - Today (the empty bar)

/// Keyboard hints under the empty bar.
struct OptionalGlass: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on { content.glass(RoundedRectangle(cornerRadius: 24, style: .continuous)) } else { content }
    }
}

/// Shortcut hints as small key caps, used as the footer of the empty card.
struct KeyHints: View {
    var body: some View {
        HStack(spacing: 18) {
            hint("/", "commands")
            hint("&", "run in background")
            hint("⌥M", "speak")
            Spacer()
            hint("esc", "close")
        }
        .font(.system(size: 11.5))
        .foregroundStyle(.tertiary)
        .padding(.horizontal, 22)
    }

    private func hint(_ key: String, _ what: String) -> some View {
        HStack(spacing: 6) {
            Text(key)
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 5)
                .frame(minWidth: 18, minHeight: 18)
                .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.primary.opacity(0.08)))
                .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.5))
            Text(what)
        }
    }
}
