// One line in a conversation: a message, a working step, a thought, an error or an approval card.
import AppKit

struct ChatItem: Identifiable {
    enum Role { case user, assistant, activity, error, approval, thinking }
    enum Status { case pending, allowed, denied }
    let id = UUID()
    var role: Role
    var text: String
    var risky = false
    var status = Status.pending
    var canGrant = false  // offer "Allow for 1 hour"
    var alwaysKey: String? // offer "Always allow" (confirmed with Face ID on the iPhone)
    var rating = 0        // 1 = 👍, -1 = 👎
    var detail: String?   // preview text for a serious step
    var image: NSImage?   // preview screenshot for a serious step
    var autoContinueID: UUID?  // a "Paused until…" line that can be cancelled
}
