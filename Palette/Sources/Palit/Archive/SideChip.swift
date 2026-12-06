import AppKit

// The palette at the screen's edge (A49–A52, A64, A105), on the real desktop (entry 306; Noah, October 30: "The
// integration of the side chip is important - the current app doesn't have it - only the dashboard function"). It's v3's
// desktop palette, drawn natively from what the page sends: the last eight colors you kept, or the palette you pinned there.
// Slim strips that open as the pointer comes to them; a click copies the hex (⌥ copies rgb(), ⌘ oklch()) with a note beside
// it. Drag it off the edge to float it; drop it at either edge to dock it. It never takes focus from what you're working in
struct Swatch {
    let number: Int
    let hex: String
    let rgb: String
    let oklch: String
    let label: String
}

@MainActor
final class SideChip: NSObject {
    enum Dock: String { case right, left, float }
    // v3's measures (its .strips): 7 and 6 of padding, strips 26 tall with 3 between, 6 wide shut and 26 open
    static let padV: CGFloat = 7, padH: CGFloat = 6, gap: CGFloat = 3, stripH: CGFloat = 26, shut: CGFloat = 6, wide: CGFloat = 26

    private let panel: NSPanel
    private let view: ChipView
    private let note = CopyNote()
    private(set) var dock: Dock
    private var hovering = false
    private var floatAt: NSPoint?

    override init() {
        let d = UserDefaults.standard
        dock = Dock(rawValue: d.string(forKey: "chipDock") ?? "") ?? .right
        if d.object(forKey: "chipX") != nil { floatAt = NSPoint(x: d.double(forKey: "chipX"), y: d.double(forKey: "chipY")) }
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 18, height: 60), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        view = ChipView(frame: NSRect(x: 0, y: 0, width: 18, height: 60))
        super.init()
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.contentView = view
        view.chip = self
        view.setDock(dock)
    }

    var open: Bool { hovering || dock == .float }

    func update(_ list: [Swatch], pinned: Bool, landed: Int?) {
        view.set(list, pinned: pinned)
        if list.isEmpty { panel.orderOut(nil); return }
        place(animate: false)
        panel.orderFrontRegardless()
        if let n = landed { view.land(n) }
        Debug.log("side chip: \(list.count) colors, \(dock.rawValue), at \(Int(panel.frame.minX)),\(Int(panel.frame.minY)) \(Int(panel.frame.width))x\(Int(panel.frame.height))" + (landed.map { ", landed No. \($0)" } ?? ""))
    }

    func size() -> NSSize {
        let n = CGFloat(max(1, view.count))
        let h = view.top + n * Self.stripH + (n - 1) * Self.gap + Self.padV
        return NSSize(width: Self.padH * 2 + (open ? Self.wide : Self.shut), height: h)
    }

    private func screenFrame() -> NSRect {
        (panel.screen ?? NSScreen.main ?? NSScreen.screens[0]).visibleFrame
    }

    // Where it rests at its dock and its size of the moment: against the edge, halfway down it; floating, where it was let go
    private func rest() -> NSRect {
        let vf = screenFrame(), s = size()
        var f = NSRect(origin: .zero, size: s)
        switch dock {
        case .right: f.origin = NSPoint(x: vf.maxX - s.width, y: vf.midY - s.height / 2)
        case .left: f.origin = NSPoint(x: vf.minX, y: vf.midY - s.height / 2)
        case .float:
            let at = floatAt ?? NSPoint(x: vf.maxX - s.width - 80, y: vf.midY - s.height / 2)
            f.origin = NSPoint(x: min(max(at.x, vf.minX), vf.maxX - s.width), y: min(max(at.y, vf.minY), vf.maxY - s.height))
        }
        return f
    }

    func place(animate: Bool) {
        let f = rest()
        if animate { ease(to: f); return }
        stopEasing()
        panel.setFrame(f, display: true)
        panel.invalidateShadow()
    }

    // Hovering (Noah, November 6: “the side chip also jitters so much when hovering on it, lets fix that”). It opened and shut
    // on the tracking area's word, and the resize under the pointer could make that word an exit, so it shut and opened again;
    // and the window animator moved the docked edge and the width apart, so the edge wobbled as it eased. Now it opens as the
    // pointer comes in and shuts only once the pointer has really been off the open chip for 0.2 s (watched where it is, ten
    // times a second, only while open). The width eases one whole point at a time with the docked edge held exactly still,
    // and a move already headed somewhere is never restarted toward the same place.
    // November 24, for the screen recordings: letting it go at an edge moved it there with the window animator while the
    // width eased on its own clock, so when the pointer was off it as it docked, the two set the frame in turn and it shook
    // as it landed. Now one easing moves it, docks it and opens or shuts it: each edge of the frame eases from where it is to
    // where it rests, to whole points, so an edge that doesn't move (the docked one) stays exactly still, and a new resting
    // place (it shuts as it docks) carries on from wherever it is
    private var watch: Timer?
    private var outSince: CFTimeInterval?
    private var link: CADisplayLink?
    private var easing: (from: NSRect, to: NSRect, t0: CFTimeInterval)?

    func hover(_ on: Bool) {
        if on { outSince = nil }
        guard on != hovering else { return }
        hovering = on
        view.setGrip(open)
        if on { startWatching() } else { watch?.invalidate(); watch = nil }
        if dock != .float { ease(to: rest()) }
        Debug.log("side chip \(on ? "opens" : "shuts")")
    }

    private func startWatching() {
        watch?.invalidate()
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.check() } }
        RunLoop.main.add(t, forMode: .common)
        watch = t
    }
    private func check() {
        let inside = panel.frame.insetBy(dx: -2, dy: -2).contains(NSEvent.mouseLocation)
        if inside || NSEvent.pressedMouseButtons & 1 != 0 { outSince = nil; return }
        let now = CACurrentMediaTime()
        if let since = outSince { if now - since >= 0.2 { hover(false) } } else { outSince = now }
    }

    private func ease(to f: NSRect) {
        if let e = easing, e.to == f { return }
        let from = panel.frame
        let near = abs(from.minX - f.minX) < 0.5 && abs(from.maxX - f.maxX) < 0.5 && abs(from.minY - f.minY) < 0.5 && abs(from.maxY - f.maxY) < 0.5
        if near { stopEasing(); if from != f { panel.setFrame(f, display: true) }; return }
        easing = (from, f, CACurrentMediaTime())
        if link == nil {
            let l = view.displayLink(target: self, selector: #selector(step(_:)))
            l.add(to: .main, forMode: .common)
            link = l
        }
    }
    @objc private func step(_ l: CADisplayLink) {
        guard let e = easing else { stopEasing(); return }
        let t = min(1, (CACurrentMediaTime() - e.t0) / 0.24)
        let k = 1 - pow(1 - t, 3)
        func at(_ a: CGFloat, _ b: CGFloat) -> CGFloat { t >= 1 ? b : (a + (b - a) * k).rounded() }
        // The edge it docks by and the width ease, each to whole points, and the other edge follows from them, so the width
        // never ticks back and forth by a point as the two round apart
        let w = at(e.from.width, e.to.width), h = at(e.from.height, e.to.height), minY = at(e.from.minY, e.to.minY)
        let minX = dock == .right ? at(e.from.maxX, e.to.maxX) - w : at(e.from.minX, e.to.minX)
        let f = NSRect(x: minX, y: minY, width: w, height: h)
        panel.setFrame(f, display: true)
        if Debug.testing { Debug.log("side chip \(Int(f.minX)),\(Int(f.minY)) \(Int(f.width))x\(Int(f.height))" + (dock == .float ? "" : ", docked edge at \(Int(dock == .left ? f.minX : f.maxX))")) }
        if t >= 1 { stopEasing(); panel.invalidateShadow() }
    }
    private func stopEasing() {
        easing = nil
        link?.invalidate()
        link = nil
    }

    // For a test: open it as if the pointer had come to it
    func testHover() { hover(true) }

    // For a test (--test-drop right, left or float): opened, picked up, carried away from its edge and to where it's let go,
    // a step every 16 ms as a hand would, then dropped. The pointer stays where it is, off the chip, so it shuts as it docks
    func testDrop(_ to: String) {
        hover(true)
        var moves: [NSPoint] = Array(repeating: NSPoint(x: -24, y: 6), count: 10)
        var carried = false
        func carry() {
            guard !moves.isEmpty else {
                let vf = screenFrame(), f = panel.frame
                let dx: CGFloat = to == "right" ? vf.maxX - 12 - f.maxX : to == "left" ? vf.minX + 12 - f.minX : 0
                if abs(dx) > 1 && moves.isEmpty && !carried { carried = true; moves = Array(repeating: NSPoint(x: dx / 10, y: -4), count: 10); return carry() }
                drop()
                Debug.log("side chip let go: \(dock.rawValue), at \(Int(panel.frame.minX)),\(Int(panel.frame.minY))")
                return
            }
            drag(by: moves.removeFirst())
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.016) { MainActor.assumeIsolated { carry() } }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { MainActor.assumeIsolated { carry() } }
    }

    // Dragging floats it; letting go near either edge docks it there
    func drag(by d: NSPoint) {
        stopEasing()
        if dock != .float {
            dock = .float
            view.setDock(.float)
            view.setGrip(true)
            var f = panel.frame
            f.size = size()
            f.origin.x = min(f.origin.x, screenFrame().maxX - f.size.width)
            panel.setFrame(f, display: true)
        }
        panel.setFrameOrigin(NSPoint(x: panel.frame.minX + d.x, y: panel.frame.minY + d.y))
    }
    func drop() {
        let vf = screenFrame(), f = panel.frame
        if f.maxX >= vf.maxX - 40 { dock = .right } else if f.minX <= vf.minX + 40 { dock = .left } else { dock = .float; floatAt = f.origin }
        // A test's drop is never remembered, so it leaves Noah's own chip where it was
        if !Debug.testing {
            let d = UserDefaults.standard
            d.set(dock.rawValue, forKey: "chipDock")
            if let at = floatAt { d.set(at.x, forKey: "chipX"); d.set(at.y, forKey: "chipY") }
        }
        view.setDock(dock)
        view.setGrip(open)
        place(animate: true)
    }

    func copy(_ s: Swatch, flags: NSEvent.ModifierFlags, from rect: NSRect) {
        let text = flags.contains(.option) ? s.rgb : flags.contains(.command) ? s.oklch : s.hex
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        let onScreen = panel.convertToScreen(view.convert(rect, to: nil))
        // The note sits on the open side: to the right of the palette when it's docked at the left edge
        let right = dock == .left || (dock == .float && onScreen.minX < screenFrame().minX + 200)
        note.show("Copied " + text, beside: onScreen, onRight: right)
    }
}

// The strips themselves, on the Mac's own frosted material, with the grip above them
@MainActor
final class ChipView: NSView {
    weak var chip: SideChip?
    private let material = NSVisualEffectView()
    private let grip = NSView()
    private let pinmark = NSView()
    private var strips: [StripView] = []
    private var swatches: [Swatch] = []
    private var pinned = false
    private var downAt: NSPoint?
    private var dragged = false

    override var isFlipped: Bool { true }
    var count: Int { swatches.count }
    // Where the strips start: under the grip, and under the pinned palette's mark when there is one
    var top: CGFloat { SideChip.padV + 3 + 4 + (pinned ? 4 : 0) }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        material.material = .popover
        material.blendingMode = .behindWindow
        material.state = .active
        material.wantsLayer = true
        material.layer?.cornerRadius = 10
        material.layer?.masksToBounds = true
        material.layer?.borderWidth = 0.5
        material.layer?.borderColor = NSColor.black.withAlphaComponent(0.2).cgColor
        material.autoresizingMask = [.width, .height]
        material.frame = bounds
        addSubview(material)
        grip.wantsLayer = true
        grip.layer?.cornerRadius = 1.5
        grip.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.24).cgColor
        grip.alphaValue = 0
        addSubview(grip)
        pinmark.wantsLayer = true
        pinmark.layer?.backgroundColor = NSColor(srgbRed: 0x1d / 255, green: 0x1d / 255, blue: 0x1f / 255, alpha: 1).cgColor
        addSubview(pinmark)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        setAccessibilityRole(.toolbar)
        setAccessibilityLabel("Desktop palette")
    }
    required init?(coder: NSCoder) { fatalError() }

    func set(_ list: [Swatch], pinned p: Bool) {
        swatches = list
        pinned = p
        pinmark.isHidden = !p
        while strips.count < list.count { let s = StripView(); s.chip = self; strips.append(s); addSubview(s) }
        while strips.count > list.count { strips.removeLast().removeFromSuperview() }
        for (i, s) in list.enumerated() { strips[i].set(s) }
        needsLayout = true
    }

    func setDock(_ d: SideChip.Dock) {
        material.layer?.maskedCorners = d == .right ? [.layerMinXMinYCorner, .layerMinXMaxYCorner]
            : d == .left ? [.layerMaxXMinYCorner, .layerMaxXMaxYCorner]
            : [.layerMinXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMinYCorner, .layerMaxXMaxYCorner]
    }

    func setGrip(_ on: Bool) {
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.24
            grip.animator().alphaValue = on ? 1 : 0
        }
    }

    override func layout() {
        super.layout()
        let w = bounds.width - SideChip.padH * 2
        grip.frame = NSRect(x: (bounds.width - 14) / 2, y: SideChip.padV, width: 14, height: 3)
        pinmark.frame = NSRect(x: SideChip.padH, y: top - SideChip.gap - 2, width: w, height: 2)
        for (i, s) in strips.enumerated() {
            s.frame = NSRect(x: SideChip.padH, y: top + CGFloat(i) * (SideChip.stripH + SideChip.gap), width: w, height: SideChip.stripH)
        }
    }

    // A new color lands with a ring that fades, the way v3's does
    func land(_ number: Int) {
        guard let i = swatches.firstIndex(where: { $0.number == number }), i < strips.count else { return }
        strips[i].ring()
    }

    // It opens as the pointer comes in; it shuts on its own watch, not on the tracking area's exit (SideChip.hover)
    override func mouseEntered(with e: NSEvent) { chip?.hover(true) }

    override func mouseDown(with e: NSEvent) {
        downAt = NSEvent.mouseLocation
        dragged = false
    }
    override func mouseDragged(with e: NSEvent) {
        guard let from = downAt else { return }
        let now = NSEvent.mouseLocation
        if !dragged && hypot(now.x - from.x, now.y - from.y) < 3 { return }
        dragged = true
        chip?.drag(by: NSPoint(x: now.x - from.x, y: now.y - from.y))
        downAt = now
    }
    override func mouseUp(with e: NSEvent) {
        defer { downAt = nil }
        if dragged { chip?.drop(); return }
        let p = convert(e.locationInWindow, from: nil)
        if let i = strips.firstIndex(where: { $0.frame.insetBy(dx: 0, dy: -1.5).contains(p) }) { press(i, flags: e.modifierFlags) }
    }

    func press(_ i: Int, flags: NSEvent.ModifierFlags) {
        guard i < swatches.count else { return }
        chip?.copy(swatches[i], flags: flags, from: strips[i].frame)
    }
    func press(_ strip: StripView) {
        if let i = strips.firstIndex(where: { $0 === strip }) { press(i, flags: []) }
    }
}

// One color, a real control for VoiceOver: "Copy No. 012, Name, #hex"
@MainActor
final class StripView: NSView {
    weak var chip: ChipView?
    private let halo = CALayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = false
        halo.borderWidth = 1
        halo.borderColor = NSColor(srgbRed: 0x1d / 255, green: 0x1d / 255, blue: 0x1f / 255, alpha: 1).cgColor
        halo.opacity = 0
        layer?.addSublayer(halo)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
    }
    required init?(coder: NSCoder) { fatalError() }

    func set(_ s: Swatch) {
        layer?.backgroundColor = (Mark.color(s.hex) ?? .gray).cgColor
        setAccessibilityLabel("Copy " + s.label)
    }
    override func layout() {
        super.layout()
        halo.frame = bounds.insetBy(dx: -3, dy: -3)
    }
    func ring() {
        let a = CABasicAnimation(keyPath: "opacity")
        a.fromValue = 1
        a.toValue = 0
        a.duration = 0.9
        a.timingFunction = CAMediaTimingFunction(name: .easeOut)
        halo.add(a, forKey: "land")
    }
    override func accessibilityPerformPress() -> Bool { chip?.press(self); return true }
}

// "Copied #c4552d", beside the strip, for a moment
@MainActor
final class CopyNote {
    private let panel: NSPanel
    private let label = NSTextField(labelWithString: "")
    private var hide: DispatchWorkItem?

    init() {
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 120, height: 24), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        let box = NSView()
        box.wantsLayer = true
        box.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.94).cgColor
        box.layer?.cornerRadius = 6
        box.layer?.borderWidth = 0.5
        box.layer?.borderColor = NSColor.black.withAlphaComponent(0.16).cgColor
        label.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        label.textColor = NSColor(srgbRed: 0x1d / 255, green: 0x1d / 255, blue: 0x1f / 255, alpha: 1)
        box.addSubview(label)
        panel.contentView = box
    }

    func show(_ text: String, beside r: NSRect, onRight: Bool) {
        label.stringValue = text
        label.sizeToFit()
        let s = NSSize(width: label.frame.width + 18, height: label.frame.height + 8)
        label.setFrameOrigin(NSPoint(x: 9, y: 4))
        let x = onRight ? r.maxX + 12 : r.minX - 12 - s.width
        panel.setFrame(NSRect(x: x, y: r.maxY - 2 - s.height, width: s.width, height: s.height), display: true)
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        panel.invalidateShadow()
        hide?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            NSAnimationContext.runAnimationGroup { ctx in ctx.duration = 0.24; self.panel.animator().alphaValue = 0 } completionHandler: { [weak self] in self?.panel.orderOut(nil) }
        }
        hide = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: w)
    }
}
