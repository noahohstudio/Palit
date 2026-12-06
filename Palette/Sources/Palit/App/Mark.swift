import AppKit

// Palit's mark in the menu bar (entry 321, design/brand/card.svg): one rectangle, 317 by 460, after our color cards, filled
// with the last color you kept. Before the first, it's a template image, so it takes the menu bar's own ink in light and dark
enum Mark {
    static func image(_ color: NSColor?) -> NSImage {
        let img = NSImage(size: NSSize(width: 11, height: 16), flipped: true) { r in
            let w = min(r.width, r.height * 317 / 460)
            guard let color else {
                NSColor.black.setFill()
                NSBezierPath(rect: NSRect(x: 0, y: 0, width: w, height: r.height)).fill()
                return true
            }
            color.setFill()
            NSBezierPath(rect: NSRect(x: 0, y: 0, width: w, height: r.height)).fill()
            // A very subtle edge that follows the menu bar (Noah, November 6: “the card at the top is nearly invisible when
            // choosing darker colors on dark mode, maybe a very subtle outline for that?”): light on a dark menu bar, dark on a
            // light one, half a point, kept inside the card. It's read as it's drawn, so it changes with the menu bar
            let dark = NSAppearance.currentDrawing().bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            (dark ? NSColor.white.withAlphaComponent(0.3) : NSColor.black.withAlphaComponent(0.25)).setStroke()
            let edge = NSBezierPath(rect: NSRect(x: 0.25, y: 0.25, width: w - 0.5, height: r.height - 0.5))
            edge.lineWidth = 0.5
            edge.stroke()
            return true
        }
        img.isTemplate = color == nil
        // Drawn every time, never cached, so the edge is the menu bar's of the moment
        img.cacheMode = .never
        img.accessibilityDescription = "Palit"
        return img
    }

    static func color(_ hex: String) -> NSColor? {
        let h = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard h.count == 6, let v = UInt32(h, radix: 16) else { return nil }
        return NSColor(srgbRed: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
    }
}
