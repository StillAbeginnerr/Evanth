// Words that make a step serious enough to ask first, and the ones "Always allow" can never cover.
import AppKit

let riskyWords = [
    "send", "post", "publish", "tweet", "submit", "delete", "remove", "trash", "pay", "buy", "purchase",
    "order", "checkout", "transfer", "confirm", "sign", "share", "invite", "reply all", "unsubscribe",
    "erase", "reset", "uninstall", "accept", "approve", "deploy", "merge", "archive", "empty",
]

func isRisky(_ s: String) -> Bool {
    let l = s.lowercased()
    return riskyWords.contains { l.contains($0) }
}

/// Money and deleting always ask, even with "Allow for 1 hour" or secretary mode.
let protectedWords = [
    "pay", "buy", "purchase", "order", "checkout", "transfer", "delete", "erase", "uninstall", "reset", "trash", "remove", "empty",
]

func isMoneyOrDelete(_ s: String) -> Bool {
    let l = s.lowercased()
    return protectedWords.contains { l.contains($0) }
}
