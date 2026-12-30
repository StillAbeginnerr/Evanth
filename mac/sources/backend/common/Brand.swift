// The product's name in one place. To rename what people see and hear, change NAME in mac/build.sh.
// Internal names (bundle id, Keychain, the data folder, jarvis:// links) never change: see rule C9 in docs/rules.md.
import Foundation

enum Brand {
    /// The name people see and hear, from the app's Info.plist (written by mac/build.sh).
    /// The fallback is only for runs outside the app bundle, such as mac/test.sh.
    static let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Jarvis"
    /// The word that wakes it: the name itself.
    static let wakeWord = name
}
