// The product's name in one place. To rename what people see, change BRAND_NAME in ios/project.yml.
// Internal names (bundle ids, App Group, Keychain, jarvis:// links) never change: see rule C9 in docs/rules.md.
import Foundation

enum Brand {
    /// The name people see, from this app's or extension's Info.plist (BRAND_NAME in ios/project.yml).
    static let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Jarvis"
}
