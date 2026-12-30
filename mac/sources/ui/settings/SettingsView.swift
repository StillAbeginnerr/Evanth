// Settings → General: sign-in, permissions, budget, shortcuts and the other sections.
import AppKit
import Combine
import SwiftUI

struct SettingsView: View {
    @ObservedObject private var store = Store.shared
    @State private var key = ""
    @State private var hasKey = Keychain.get() != nil
    @State private var antSignedIn = false
    @State private var signingIn = false
    @State private var antChecked = false
    @AppStorage("codeFolder") private var codeFolder = defaultCodeFolder
    @State private var ax = Mac.accessibilityTrusted
    @State private var screen = Mac.screenTrusted
    @State private var mic = Dictation.micAllowed && Dictation.speechAllowed
    @State private var login = Mac.launchAtLogin
    private let timer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            Section("Claude API key") {
                HStack {
                    SecureField("sk-ant-…", text: $key)
                    Button("Save") {
                        Keychain.set(key.trimmed)
                        key = ""
                        hasKey = true
                    }
                    .disabled(key.trimmed.isEmpty)
                }
                Text(hasKey ? "✓ Saved in your Mac's Keychain. \(Brand.name) uses this first." : "Create one at console.anthropic.com → API Keys, or sign in below instead.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Or sign in with your Claude Console account") {
                Text("No key to copy: sign in through the browser with Anthropic's ant tool. Usage is billed to that Console account, like an API key. A claude.ai Pro or Max subscription can't be used for apps like Jarvis.")
                    .font(.caption).foregroundStyle(.secondary)
                if AntAuth.path == nil {
                    HStack {
                        Text("Install ant first, in Terminal:").font(.callout)
                        Text("brew install anthropics/tap/ant").font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                        Spacer()
                        Button("Copy") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString("brew install anthropics/tap/ant", forType: .string)
                        }
                    }
                    Button("I've installed it") { antChecked.toggle() }
                } else {
                    HStack {
                        if antSignedIn {
                            Label("Signed in", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                        } else {
                            Text("Not signed in").foregroundStyle(.secondary)
                        }
                        Spacer()
                        if signingIn {
                            ProgressView().controlSize(.small)
                            Text("Approve in your browser…").font(.caption)
                        } else if antSignedIn {
                            Button("Sign out") {
                                AntAuth.logout()
                                antSignedIn = false
                            }
                        } else {
                            Button("Sign in with browser") {
                                signingIn = true
                                Task {
                                    let ok = await Task.detached { AntAuth.login() && AntAuth.accessToken() != nil }.value
                                    signingIn = false
                                    antSignedIn = ok
                                }
                            }
                        }
                    }
                }
            }
            .id(antChecked)
            .task(id: antChecked) {
                antSignedIn = await Task.detached { AntAuth.accessToken() != nil }.value
            }
            Section("Permissions") {
                permission("Accessibility", "Read selected text, paste answers, and click and type in apps.", ax) {
                    Mac.requestAccessibility()
                    Mac.openPrivacy("Privacy_Accessibility")
                }
                permission("Screen Recording", "Only for the Screen button and screen questions.", screen) {
                    Mac.requestScreen()
                    Mac.openPrivacy("Privacy_ScreenCapture")
                }
                permission("Microphone", "Only while you dictate with the mic button (⌥M). Speech is turned into text on your Mac where supported.", mic) {
                    Task {
                        mic = await Dictation.requestPermissions()
                        if !mic { Mac.openPrivacy("Privacy_Microphone") }
                    }
                }
                if !ax || !screen {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Already switched on in System Settings but still shown as not allowed? macOS may be remembering an older build of Jarvis. In System Settings, select \(Brand.name) in the list, remove it with the − button, click Allow… here again, then restart Jarvis. Screen Recording always needs a restart.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Button("Restart \(Brand.name)") { Mac.relaunch() }
                    }
                }
            }
            Section("Features") {
                Toggle(isOn: $store.quickActionsOn) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Quick actions next to selected text")
                        Text("Select text in any app to get Fix · Shorter · Translate · Reply · Ask.").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Toggle(isOn: $store.webSearchOn) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Web search")
                        Text("Lets \(Brand.name) look things up online. $10 per 1,000 searches, shown in Usage.").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            JarvisPersonaSection()
            PhoneServerSection()
            PhoneRelaySection()
            Section("Code") {
                HStack {
                    Text("Main code folder")
                    TextField("~/Projects/my-project",text: $codeFolder)
                        .multilineTextAlignment(.trailing)
                }
                Text("Used by /claude: \(Brand.name) asks your Claude Code (read-only) about the code here. \(SelfUpdate.claudePath == nil ? "Claude Code isn't installed." : "Claude Code found.")")
                    .font(.caption).foregroundStyle(.secondary)
            }
            ModelSection()
            AppearanceSection()
            Section("General") {
                Toggle("Open \(Brand.name) at login", isOn: $login)
                    .onChange(of: login) { _, v in Mac.setLaunchAtLogin(v) }
                LabeledContent("Shortcuts", value: "⌥Space open · ⌥⇧Space summarize · ⌥Esc stop")
                Button("Open data folder") { NSWorkspace.shared.open(Store.shared.dir) }
            }
        }
        .formStyle(.grouped)
        .onReceive(timer) { _ in
            ax = Mac.accessibilityTrusted
            screen = Mac.screenTrusted
            mic = Dictation.micAllowed && Dictation.speechAllowed
        }
    }

    private func permission(_ name: String, _ why: String, _ granted: Bool, _ ask: @escaping () -> Void) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                Text(why).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if granted {
                Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            } else {
                Button("Allow…", action: ask)
            }
        }
    }
}
