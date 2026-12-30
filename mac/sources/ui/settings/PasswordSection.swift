// Settings → Mac password: save it for sudo (Touch ID to use), or remove it.
import AppKit
import SwiftUI

/// The Mac password, for tasks that need sudo. Kept in the Keychain; Claude never sees it.
struct PasswordSection: View {
    @State private var typed = ""
    @State private var saved = Vault.hasPassword
    @State private var message = ""
    @State private var working = false

    var body: some View {
        Section("Mac password") {
            Text("Save it once so \(Brand.name) can finish tasks that need administrator rights, like installing apps, without asking you to type it. It stays in your Keychain on this Mac. Claude never sees it, and it's wiped from any command output. To use it, \(Brand.name) asks for Touch ID once, and then it works for an hour. Routines and iPhone requests never use it, and each administrator command still shows Allow or Deny.")
                .font(.caption).foregroundStyle(.secondary)
            if saved {
                HStack {
                    Label(Vault.unlocked ? "Saved · unlocked for now" : "Saved · locked", systemImage: "lock.shield")
                    Spacer()
                    if Vault.unlocked { Button("Lock now") { Vault.lock(); message = "Locked." } }
                    Button("Remove", role: .destructive) { Vault.remove(); saved = false; message = "Removed from the Keychain." }
                }
            } else {
                HStack {
                    SecureField("Your Mac login password", text: $typed).textFieldStyle(.roundedBorder)
                    Button(working ? "Checking…" : "Save") {
                        working = true
                        let pw = typed
                        Task { @MainActor in
                            if let err = await Vault.save(pw) { message = err } else { message = "Saved and checked."; saved = true }
                            typed = ""
                            working = false
                        }
                    }
                    .disabled(typed.isEmpty || working)
                }
            }
            if !message.isEmpty { Text(message).font(.caption).foregroundStyle(.secondary) }
        }
    }
}
