// Glass and the small controls built on it: blur, glass shapes, icon buttons, chips and pill buttons.
import AppKit
import SwiftUI

/// Real behind-window blur, like macOS menus and Spotlight.
struct VisualEffect: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .popover
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) { v.material = material }
}

struct Glass<S: InsettableShape>: ViewModifier {
    let shape: S
    @Environment(\.colorScheme) private var scheme
    /// 0 = clearest glass, 1 = nearly solid. Set in Settings → Appearance.
    @AppStorage("glassOpacity") private var opacity = 0.0

    func body(content: Content) -> some View {
        let dark = scheme == .dark
        content
            .background(
                ZStack {
                    VisualEffect(material: dark ? .hudWindow : .popover).clipShape(shape)
                    shape.fill((dark ? Color.black : Color.white).opacity(dark ? 0.34 + opacity * 0.6 : 0.12 + opacity * 0.75))
                    shape.fill(LinearGradient(colors: [Color.white.opacity(dark ? 0.06 : 0.38),
                                                       Color.white.opacity(dark ? 0.0 : 0.14)],
                                              startPoint: .top, endPoint: .bottom))
                }
            )
            .overlay(shape.strokeBorder(LinearGradient(colors: [Color.white.opacity(dark ? 0.22 : 0.75),
                                                                Color.white.opacity(dark ? 0.06 : 0.4)],
                                                       startPoint: .top, endPoint: .bottom), lineWidth: 1))
    }
}

extension View {
    func glass<S: InsettableShape>(_ shape: S) -> some View { modifier(Glass(shape: shape)) }
}

/// Fills for controls on glass: light glass gets white, dark glass gets a faint white wash.
struct ControlFill {
    let dark: Bool
    var rest: Color { Color.white.opacity(dark ? 0.08 : 0.5) }
    var hover: Color { Color.white.opacity(dark ? 0.16 : 0.75) }
    var stroke: Color { Color.white.opacity(dark ? 0.10 : 0.6) }
}

/// A round icon button: quiet until hovered, like the controls in Spotlight.
struct IconButton: View {
    let symbol: String
    var active = false
    var tint: Color? = nil
    var size: CGFloat = 34
    var help: String
    let action: () -> Void
    @State private var hover = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let f = ControlFill(dark: scheme == .dark)
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.42, weight: .medium))
                .foregroundStyle(tint != nil ? Color.white : (active ? Jv.cyan : Color.secondary))
                .frame(width: size, height: size)
                .background(Circle().fill(tint ?? (active ? Jv.cyan.opacity(0.16) : (hover ? f.hover : .clear))))
                .overlay(Circle().strokeBorder(active ? Jv.cyan.opacity(0.5) : (hover ? f.stroke : .clear), lineWidth: 1))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.12), value: hover)
        .help(help)
        .accessibilityLabel(help)
    }
}

struct GlassChip: View {
    let text: String
    var onRemove: (() -> Void)?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 5) {
            Text(text).lineLimit(1)
            if let onRemove {
                Button(action: onRemove) { Image(systemName: "xmark").font(.system(size: 9, weight: .bold)) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove \(text)")
            }
        }
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 11)
        .padding(.vertical, 6)
        .background(Capsule().fill(ControlFill(dark: scheme == .dark).rest))
        .overlay(Capsule().strokeBorder(ControlFill(dark: scheme == .dark).stroke, lineWidth: 1))
    }
}

struct PillButton: View {
    let title: String
    var primary = false
    let action: () -> Void
    @State private var hover = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let f = ControlFill(dark: scheme == .dark)
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: primary ? .semibold : .medium))
                .padding(.horizontal, 14)
                .frame(height: 32)
                .foregroundStyle(primary ? Jv.cyanText : Color.primary)
                .background(Capsule().fill(primary ? Jv.cyan.opacity(hover ? 1 : 0.92) : (hover ? f.hover : f.rest)))
                .overlay(Capsule().strokeBorder(primary ? Color.clear : f.stroke, lineWidth: 1))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}
