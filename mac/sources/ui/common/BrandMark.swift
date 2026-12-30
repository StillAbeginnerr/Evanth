// The product's mark outside the app: the ring, drawn for the menu bar. Change it here to restyle the menu bar icon.
import AppKit

enum BrandMark {
    /// The ring as a template image, so macOS tints it for light and dark menu bars.
    /// Same proportions as JarvisRing in Design.swift: a single ring, the line 14% of its size.
    static func menuBarImage(size: CGFloat = 18) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            let diameter = size * 0.78
            let line = max(2, diameter * 0.14)
            let ring = NSRect(x: rect.midX - diameter / 2, y: rect.midY - diameter / 2, width: diameter, height: diameter)
                .insetBy(dx: line / 2, dy: line / 2)
            let path = NSBezierPath(ovalIn: ring)
            path.lineWidth = line
            NSColor.black.setStroke()
            path.stroke()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = Brand.name
        return image
    }
}
