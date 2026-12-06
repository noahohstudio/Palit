import AppKit

// Naming a color as you pick it (Noah, November 6: hold ⌥ as the click lands; the film right-clicked): a small field beside the
// pointer, v3's namer (.namer in design/v3/index.html) drawn natively, so it shows over whatever the color came from. Its
// words are v3's exactly: the color's placeholder in the field, and “Return names it. Esc leaves it for later.” below it.
// It's a panel that takes the keys without bringing Palit forward, so the page you picked from stays in front.
@MainActor
final class Namer: NSObject, NSTextFieldDelegate, NSWindowDelegate {
    private var panel: NamerPanel?
    private var field: NSTextField?
    private var done: (@MainActor (String?) -> Void)?

    // p: the pointer, in the screen's own coordinates (NSEvent.mouseLocation). done gets the name, or nil when it's left
    func show(hex: String, placeholder: String, at p: NSPoint, takeKeys: Bool = true, _ done: @escaping @MainActor (String?) -> Void) {
        finish(nil)
        self.done = done
        let size = NSSize(width: 270, height: 60)
        let screen = NSScreen.screens.first { $0.frame.contains(p) } ?? NSScreen.main
        let vf = screen?.visibleFrame ?? NSRect(origin: .zero, size: size)
        // 18 points right of and below the pointer, as in v3, kept on the screen
        let x = max(vf.minX + 8, min(p.x + 18, vf.maxX - size.width - 8))
        let y = max(vf.minY + 8, min(p.y - 18 - size.height, vf.maxY - size.height - 8))

        let panel = NamerPanel(contentRect: NSRect(origin: NSPoint(x: x, y: y), size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.level = .popUpMenu
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.appearance = NSAppearance(named: .aqua)   // Palit's pure white paper, in dark mode too
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.delegate = self

        let box = NSView(frame: NSRect(origin: .zero, size: size))
        box.wantsLayer = true
        box.layer?.backgroundColor = NSColor(white: 1, alpha: 0.97).cgColor
        box.layer?.cornerRadius = 8
        box.layer?.borderWidth = 0.5
        box.layer?.borderColor = NSColor(white: 0, alpha: 0.2).cgColor

        let swatch = NSView(frame: NSRect(x: 10, y: size.height - 8 - 22, width: 22, height: 22))
        swatch.wantsLayer = true
        swatch.layer?.backgroundColor = (Mark.color(hex) ?? .gray).cgColor
        box.addSubview(swatch)

        let ink = NSColor(srgbRed: 0x1d / 255.0, green: 0x1d / 255.0, blue: 0x1f / 255.0, alpha: 1)
        let ink2 = NSColor(srgbRed: 0x6b / 255.0, green: 0x6b / 255.0, blue: 0x70 / 255.0, alpha: 1)
        let f = NSTextField(frame: NSRect(x: 40, y: size.height - 8 - 22 + 2, width: 220, height: 19))
        f.isBordered = false
        f.drawsBackground = false
        f.focusRingType = .none
        f.font = .systemFont(ofSize: 14, weight: .light)
        f.textColor = ink
        f.placeholderAttributedString = NSAttributedString(string: placeholder, attributes: [.font: NSFont.systemFont(ofSize: 14, weight: .light), .foregroundColor: ink2])
        f.setAccessibilityLabel("Name this color")
        f.delegate = self
        box.addSubview(f)

        let hint = NSTextField(labelWithString: "Return names it. Esc leaves it for later.")
        hint.font = .systemFont(ofSize: 11, weight: .light)
        hint.textColor = ink2
        hint.frame = NSRect(x: 40, y: 7, width: 220, height: 14)
        box.addSubview(hint)

        panel.contentView = box
        // It fades in the way v3's namer does (fadeIn 160ms ease-out), for the screen recordings of November 24: it used to
        // appear in one frame. It takes the keys at once, so nothing typed in the meantime is lost
        panel.alphaValue = 0
        if takeKeys { panel.makeKeyAndOrderFront(nil); panel.makeFirstResponder(f) } else { panel.orderFrontRegardless() }
        panel.invalidateShadow()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.16
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
        }
        self.panel = panel
        self.field = f
    }

    // For a test: type into it, and see it
    func type(_ s: String) { field?.stringValue = s }
    func commit() { finish(field?.stringValue) }
    var view: NSView? { panel?.contentView }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        if sel == #selector(NSResponder.insertNewline(_:)) { finish(field?.stringValue); return true }
        if sel == #selector(NSResponder.cancelOperation(_:)) { finish(nil); return true }
        return false
    }
    // Clicking away leaves it for later, like Esc
    func windowDidResignKey(_ notification: Notification) { finish(nil) }

    private func finish(_ text: String?) {
        guard let p = panel else { return }
        panel = nil
        field?.isEditable = false
        field = nil
        p.delegate = nil
        // It goes quickly, in 120 ms, once its name is kept (it takes no keys or clicks while it fades)
        p.ignoresMouseEvents = true
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.12
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            p.animator().alphaValue = 0
        } completionHandler: {
            MainActor.assumeIsolated { p.orderOut(nil) }
        }
        let d = done
        done = nil
        let name = text?.trimmingCharacters(in: .whitespacesAndNewlines)
        d?(name?.isEmpty == false ? name : nil)
    }
}

// A borderless panel that can still take the keys
final class NamerPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}
