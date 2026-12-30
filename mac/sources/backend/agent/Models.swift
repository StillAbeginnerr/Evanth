// Which Claude model Jarvis uses: a built-in list plus models you add yourself (Settings → Model).
// Pure logic over UserDefaults, so it can be tested (see tests/ and test.sh).
import Foundation

struct ModelOption: Codable, Identifiable, Equatable, Hashable {
    var id: String          // the API model ID, e.g. claude-sonnet-5-5
    var name: String        // shown in Settings
    var priceIn: Double     // $ per million input tokens (0 if unknown)
    var priceOut: Double    // $ per million output tokens (0 if unknown)
    var custom = false

    var label: String {
        priceIn > 0 || priceOut > 0
            ? "\(name) · $\(Self.fmt(priceIn)) / $\(Self.fmt(priceOut))"
            : name
    }

    private static func fmt(_ v: Double) -> String {
        v == v.rounded() ? String(Int(v)) : String(format: "%.2f", v)
    }
}

struct ModelCatalog {
    /// Current Claude models (prices: $ per million tokens, input / output).
    static let builtIn: [ModelOption] = [
        ModelOption(id: "claude-haiku-5-5", name: "Claude Haiku 5.5", priceIn: 0.10, priceOut: 0.50),
        ModelOption(id: "claude-sonnet-5-5", name: "Claude Sonnet 5.5", priceIn: 2, priceOut: 10),
        ModelOption(id: "claude-opus-5-5", name: "Claude Opus 5.5", priceIn: 4, priceOut: 20),
        ModelOption(id: "claude-fable-5-2", name: "Claude Fable 5.2", priceIn: 8, priceOut: 40),
    ]
    static let defaultID = "claude-haiku-5-5"
    static let selectedKey = "modelID"
    static let customKey = "customModels"

    let defaults: UserDefaults

    static var standard: ModelCatalog { ModelCatalog(defaults: .standard) }

    var custom: [ModelOption] {
        guard let data = defaults.data(forKey: Self.customKey),
              let list = try? JSONDecoder().decode([ModelOption].self, from: data) else { return [] }
        return list
    }

    var all: [ModelOption] { Self.builtIn + custom }

    /// The model in use. Falls back to the default if the saved one was removed.
    var current: ModelOption {
        let id = defaults.string(forKey: Self.selectedKey) ?? Self.defaultID
        return all.first { $0.id == id } ?? Self.builtIn.first { $0.id == Self.defaultID }!
    }

    func select(_ id: String) {
        guard all.contains(where: { $0.id == id }) else { return }
        defaults.set(id, forKey: Self.selectedKey)
    }

    /// Adds a model. Returns an error message, or nil on success.
    @discardableResult
    func add(id rawID: String, name rawName: String, priceIn: Double = 0, priceOut: Double = 0) -> String? {
        let id = rawID.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        if let problem = Self.validate(id: id) { return problem }
        if all.contains(where: { $0.id == id }) { return "\(id) is already in the list." }
        if priceIn < 0 || priceOut < 0 { return "Prices can't be negative." }
        var list = custom
        list.append(ModelOption(id: id, name: name.isEmpty ? id : name, priceIn: priceIn, priceOut: priceOut, custom: true))
        save(list)
        return nil
    }

    /// Removes a model you added. Built-in models can't be removed.
    func remove(_ id: String) {
        var list = custom
        list.removeAll { $0.id == id }
        save(list)
        if defaults.string(forKey: Self.selectedKey) == id { defaults.removeObject(forKey: Self.selectedKey) }
    }

    /// Checks the shape of a model ID. Whether the API accepts it is only known when it's used.
    static func validate(id: String) -> String? {
        if id.isEmpty { return "Enter a model ID, like claude-sonnet-5-5." }
        if id.count > 100 { return "That model ID is too long." }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._:@/")
        if id.unicodeScalars.contains(where: { !allowed.contains($0) }) {
            return "A model ID has only letters, numbers and - . _ : @ / (no spaces)."
        }
        return nil
    }

    private func save(_ list: [ModelOption]) {
        if let data = try? JSONEncoder().encode(list) { defaults.set(data, forKey: Self.customKey) }
    }
}

// The model in use, read fresh each time so a change in Settings applies to the next message.
var modelID: String { ModelCatalog.standard.current.id }
var priceIn: Double { ModelCatalog.standard.current.priceIn }
var priceOut: Double { ModelCatalog.standard.current.priceOut }

/// Extra hint for an API error when you're on a model you added yourself.
var customModelHint: String {
    let m = ModelCatalog.standard.current
    return m.custom
        ? " You're using \(m.id), a model you added: check the ID, and note \(Brand.name) needs a Claude model from 4.6 on (adaptive thinking and web search). Change it in Settings → Model."
        : ""
}
