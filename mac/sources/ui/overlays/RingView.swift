// The small glowing ring at the top right while Jarvis listens, works or speaks.
import AppKit
import SwiftUI

struct RingView: View {
    @ObservedObject var hud = HUD.shared
    @State private var spin = false

    var color: Color {
        switch hud.mode {
        case .listening: return Jv.ringListening
        case .speaking: return Jv.ringSpeaking
        default: return Jv.ringWorking
        }
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(AngularGradient(colors: [color.opacity(0), color, color.opacity(0)], center: .center), lineWidth: 4)
                .rotationEffect(.degrees(spin ? 360 : 0))
                .animation(.linear(duration: hud.mode == .working ? 1.2 : 3).repeatForever(autoreverses: false), value: spin)
            Circle()
                .fill(RadialGradient(colors: [color.opacity(0.55), color.opacity(0.08), .clear], center: .center, startRadius: 2, endRadius: 26))
                .scaleEffect(hud.mode == .listening ? 0.8 + CGFloat(hud.level) * 0.6 : (hud.mode == .speaking ? 1.05 : 0.85))
                .animation(.easeOut(duration: 0.15), value: hud.level)
        }
        .frame(width: 48, height: 48)
        .shadow(color: color.opacity(0.8), radius: 10)
        .frame(width: 72, height: 72)
        .onAppear { spin = true }
    }
}
