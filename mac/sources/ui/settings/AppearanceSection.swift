// Settings → Appearance: glass opacity, thinking rows and other looks.
import AppKit
import SwiftUI

struct AppearanceSection: View {
    @AppStorage("sidePane") private var sidePane = false
    @AppStorage("glassOpacity") private var opacity = 0.0
    @AppStorage("showThinking") private var thinking = true

    var body: some View {
        Section("Appearance") {
            Toggle(isOn: $sidePane) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Side pane")
                    Text("Dock \(Brand.name) on the right edge at full height. It stays open while you work; Esc tucks it away.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .onChange(of: sidePane) { _, _ in AppDelegate.shared.updateBackdrop() }
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Glass opacity")
                    Spacer()
                    Text(opacity < 0.05 ? "Clear" : "\(Int(opacity * 100))%").foregroundStyle(.secondary).monospacedDigit()
                }
                Slider(value: $opacity, in: 0...1) {
                    EmptyView()
                } minimumValueLabel: {
                    Text("Clear").font(.caption)
                } maximumValueLabel: {
                    Text("Solid").font(.caption)
                }
            }
            Toggle(isOn: $thinking) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Show thinking")
                    Text("A collapsible “Thinking” row above answers; click it to read \(Brand.name)'s reasoning.").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}
