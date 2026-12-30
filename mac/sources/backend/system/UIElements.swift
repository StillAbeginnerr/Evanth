// Reads an app window's controls through Accessibility and acts on them by id (e1, e2, …).
import AppKit
import ApplicationServices

final class UIElements: @unchecked Sendable {
    private var map: [String: AXUIElement] = [:]
    private var labels: [String: String] = [:]

    private static let kinds: [String: String] = [
        "AXButton": "button", "AXLink": "link", "AXTextField": "text field", "AXTextArea": "text area",
        "AXCheckBox": "checkbox", "AXRadioButton": "tab/option", "AXPopUpButton": "pop-up menu",
        "AXMenuButton": "menu button", "AXComboBox": "combo box", "AXMenuItem": "menu item",
        "AXSlider": "slider", "AXDisclosureTriangle": "disclosure", "AXHeading": "heading",
        "AXStaticText": "text",
    ]
    /// Roles whose children only repeat their own label.
    private static let leaves: Set<String> = [
        "AXButton", "AXLink", "AXStaticText", "AXTextField", "AXTextArea", "AXCheckBox",
        "AXRadioButton", "AXPopUpButton", "AXMenuButton", "AXHeading",
    ]

    func label(_ id: String) -> String? { labels[id] }

    /// A text listing of the front window, one control per line, for Claude to read.
    func read(app: NSRunningApplication) throws -> String {
        guard AXIsProcessTrusted() else {
            throw JarvisError("\(Brand.name) needs Accessibility permission to see and use apps. Turn it on in \(Brand.name) → Settings.")
        }
        Mac.enableAX(for: app)
        let appEl = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(appEl, 1.0)
        let windows = Mac.axValue(appEl, kAXWindowsAttribute) as? [AXUIElement]
        guard let win = Mac.axElement(appEl, kAXFocusedWindowAttribute)
                ?? Mac.axElement(appEl, kAXMainWindowAttribute) ?? windows?.first else {
            throw JarvisError("\(app.localizedName ?? "That app") has no window \(Brand.name) can read.")
        }
        map = [:]
        labels = [:]
        var lines = ["App: \(app.localizedName ?? "")", "Window: \(Mac.axString(win, kAXTitleAttribute) ?? "")"]
        var visited = 0, controls = 0, texts = 0, n = 0

        func walk(_ el: AXUIElement, _ depth: Int) {
            guard visited < 5000, depth < 45 else { return }
            visited += 1
            let role = Mac.axString(el, kAXRoleAttribute) ?? ""
            let isText = role == "AXStaticText" || role == "AXHeading"
            if (isText ? texts < 150 : controls < 220), let line = describe(el, role) {
                n += 1
                let id = "e\(n)"
                map[id] = el
                labels[id] = line
                lines.append("[\(id)] \(line)")
                if isText { texts += 1 } else { controls += 1 }
            }
            if Self.leaves.contains(role) { return }
            for kid in (Mac.axValue(el, kAXChildrenAttribute) as? [AXUIElement]) ?? [] { walk(kid, depth + 1) }
        }
        walk(win, 0)
        if visited >= 5000 || controls >= 220 || texts >= 150 { lines.append("(more not shown; use look_at_screen if needed)") }
        if n == 0 { lines.append("(no readable controls; use look_at_screen and click_at instead)") }
        return lines.joined(separator: "\n")
    }

    private func describe(_ el: AXUIElement, _ role: String) -> String? {
        guard let kind = Self.kinds[role] else { return nil }
        var value = ""
        if let v = Mac.axValue(el, kAXValueAttribute) {
            if let s = v as? String { value = s }
            else if let num = v as? NSNumber, role == "AXCheckBox" || role == "AXRadioButton" {
                value = num.boolValue ? "on" : "off"
            }
        }
        if role == "AXStaticText" {
            guard !value.trimmed.isEmpty else { return nil }
            return "text \"\(value.trimmed.clipped(120))\""
        }
        var label = [kAXTitleAttribute, kAXDescriptionAttribute, "AXPlaceholderValue", kAXHelpAttribute]
            .lazy.compactMap { Mac.axString(el, $0)?.trimmed }.first { !$0.isEmpty } ?? ""
        if label.isEmpty { label = childText(el) ?? "" }
        let isField = role == "AXTextField" || role == "AXTextArea" || role == "AXComboBox"
        if label.isEmpty && value.isEmpty && !isField { return nil }
        var s = "\(kind) \"\(label.clipped(70))\""
        if !value.isEmpty { s += " value=\"\(value.trimmed.clipped(100))\"" }
        if (Mac.axValue(el, kAXEnabledAttribute) as? Bool) == false { s += " (disabled)" }
        if (Mac.axValue(el, kAXFocusedAttribute) as? Bool) == true { s += " (focused)" }
        return s
    }

    private func childText(_ el: AXUIElement) -> String? {
        for kid in (Mac.axValue(el, kAXChildrenAttribute) as? [AXUIElement] ?? []).prefix(4) {
            if let s = Mac.axString(kid, kAXValueAttribute) ?? Mac.axString(kid, kAXTitleAttribute)
                ?? Mac.axString(kid, kAXDescriptionAttribute), !s.trimmed.isEmpty { return s.trimmed }
        }
        return nil
    }

    private func element(_ id: String) throws -> AXUIElement {
        guard let el = map[id] else { throw JarvisError("Unknown element \(id). Call read_window again.") }
        return el
    }

    private func center(_ el: AXUIElement) -> CGPoint? {
        guard let pv = Mac.axValue(el, kAXPositionAttribute), let sv = Mac.axValue(el, kAXSizeAttribute) else { return nil }
        var p = CGPoint.zero
        var s = CGSize.zero
        AXValueGetValue(pv as! AXValue, .cgPoint, &p)
        AXValueGetValue(sv as! AXValue, .cgSize, &s)
        guard s.width > 0, s.height > 0 else { return nil }
        return CGPoint(x: p.x + s.width / 2, y: p.y + s.height / 2)
    }

    func press(_ id: String) throws -> String {
        let el = try element(id)
        if AXUIElementPerformAction(el, kAXPressAction as CFString) == .success { return "Pressed \(id)." }
        throw JarvisError("Couldn't press \(id). Call read_window again to check the control is still there.")
    }

    /// Focus a field, select everything in it, and type the new text.
    func setText(_ id: String, _ text: String) throws {
        let el = try element(id)
        if AXUIElementSetAttributeValue(el, kAXFocusedAttribute as CFString, kCFBooleanTrue) != .success,
           let p = center(el) {
            Mac.click(at: p)
        }
        usleep(150_000)
        Mac.postKey(0, flags: .maskCommand)  // ⌘A
        usleep(100_000)
        Mac.typeText(text)
    }
}
