import AppKit
import Carbon.HIToolbox

// The menu bar's mark, the hotkey, and the window. A click on the mark opens or closes Palit; a right-click shows its menu.
// ⌥⇧C picks a color from anything on screen; it's kept on this Mac before the window even hears about it.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var mode = Mode.saved
    var stores: [Mode: Store] = [:]
    var store: Store { stores[mode]! }
    let picker = Picker()
    var statusItem: NSStatusItem!
    var archive: ArchiveWindow!
    var hotkey: Hotkey?
    let chip = SideChip()

    func applicationDidFinishLaunching(_ note: Notification) {
        NSApp.mainMenu = Menus.main()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let b = statusItem.button {
            b.image = Mark.image(nil)
            b.target = self
            b.action = #selector(clicked(_:))
            b.sendAction(on: [.leftMouseUp, .rightMouseUp])
            b.setAccessibilityLabel("Palit")
        }
        // Both demo archives start over each time Palit opens
        for m in Mode.allCases { stores[m] = Store(file: m.file, reset: true) }
        archive = ArchiveWindow(store: store, mode: mode)
        archive.onMark = { [weak self] hex in self?.setMark(hex) }
        archive.onStrips = { [weak self] list, pinned, landed in self?.chip.update(list, pinned: pinned, landed: landed) }
        hotkey = Hotkey(keyCode: UInt32(kVK_ANSI_C), modifiers: UInt32(optionKey | shiftKey)) { [weak self] in self?.pick() }
        Debug.start(self)
    }

    @objc func clicked(_ sender: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseUp { showMenu(sender); return }
        archive.toggle()
    }

    func showMenu(_ b: NSStatusBarButton) {
        menu().popUp(positioning: nil, at: NSPoint(x: 0, y: b.bounds.height + 5), in: b)
    }
    func menu() -> NSMenu {
        let m = NSMenu()
        // While Screen Recording is off, the menu says so, and opens the Mac's own setting (Noah, November 6). It never asks
        // on its own. Both lines are drafts for Noah
        if !Around.allowed {
            let off = NSMenuItem(title: "Screen Recording is off: no pictures or window titles", action: nil, keyEquivalent: "")
            off.isEnabled = false
            m.addItem(off)
            let allow = NSMenuItem(title: "Turn on Screen Recording…", action: #selector(openScreenRecording), keyEquivalent: "")
            allow.target = self
            m.addItem(allow)
            m.addItem(.separator())
        }
        // A browser that was asked and said no: the menu says so, and opens the Mac's own setting (drafts for Noah)
        let refused = NSWorkspace.shared.runningApplications.filter { a in a.bundleIdentifier.map { Address.kinds[$0] != nil && Address.permission($0) == .denied } ?? false }
        if !refused.isEmpty {
            let names = refused.compactMap { $0.localizedName }.joined(separator: " and ")
            let off = NSMenuItem(title: "Palit can't ask \(names) for the page's address", action: nil, keyEquivalent: "")
            off.isEnabled = false
            m.addItem(off)
            let allow = NSMenuItem(title: "Turn on Automation…", action: #selector(openAutomation), keyEquivalent: "")
            allow.target = self
            m.addItem(allow)
            m.addItem(.separator())
        }
        let pickItem = NSMenuItem(title: "Pick a color", action: #selector(pickFromMenu), keyEquivalent: "c")
        pickItem.keyEquivalentModifierMask = [.option, .shift]
        pickItem.target = self
        m.addItem(pickItem)
        let open = NSMenuItem(title: "Open Palit", action: #selector(openFromMenu), keyEquivalent: "")
        open.target = self
        m.addItem(open)
        m.addItem(.separator())
        for mo in Mode.allCases {
            let item = NSMenuItem(title: mo.title, action: #selector(switchMode(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = mo.rawValue
            item.state = mo == mode ? .on : .off
            m.addItem(item)
        }
        let over = NSMenuItem(title: "Start over", action: #selector(startOver), keyEquivalent: "")
        over.target = self
        m.addItem(over)
        m.addItem(.separator())
        m.addItem(NSMenuItem(title: "Quit Palit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        return m
    }
    // System Settings, at Privacy & Security's Automation
    @objc func openAutomation() {
        if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") { NSWorkspace.shared.open(u) }
    }
    // System Settings, at Privacy & Security's Screen & System Audio Recording
    @objc func openScreenRecording() {
        if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") { NSWorkspace.shared.open(u) }
    }
    @objc func pickFromMenu() { pick() }
    @objc func switchMode(_ item: NSMenuItem) {
        guard let raw = item.representedObject as? String, let m = Mode(rawValue: raw), m != mode else { return }
        mode = m
        Mode.saved = m
        archive.reload(store: store, mode: m)
    }
    // The picks made in this archive go; the archive itself comes back as it opened
    @objc func startOver() {
        stores[mode] = Store(file: mode.file, reset: true)
        archive.reload(store: store, mode: mode)
    }
    @objc func openFromMenu() { archive.show() }

    // Keep first, then tell the window: a capture is never lost (archive first)
    func pick() {
        picker.pick { [weak self] result in self?.picked(result) }
    }

    // What the keys held as the click landed ask for (Noah, November 6). ⇧: keep it, and the loupe opens again right away;
    // every pick in that run joins one palette, the way v3's own ⇧ picks do (A45), and the first pick made without ⇧ is its
    // last, as in v3; Esc ends it too. ⌥: keep it, then name it in a small field beside the pointer (it also ends a run)
    private var run: String?
    let namer = Namer()
    func picked(_ result: Pick?) {
        guard var r = result else {
            if run != nil { Debug.log("the palette's run ends (Esc)") }
            run = nil
            return
        }
        let more = r.more && !r.naming
        if more || run != nil {
            if run == nil { run = "r-" + UUID().uuidString.lowercased() }
            r.palette = run
        }
        if !more { run = nil }
        // The loupe comes back once this pick's picture is taken, so the picture never holds the loupe itself
        var again: (@MainActor () -> Void)?
        if more && !Debug.testing { again = { [weak self] in self?.pickAgain() } }
        let cap = keep(r, pictured: again)
        if r.naming { nameBeside(cap, at: r.mouse ?? NSEvent.mouseLocation) }
    }

    // The loupe again, for the next pick in a ⇧ run, only once the last one has gone (Noah, November 6: “when I do multi
    // select, there is a gray box inside my lens, can we fix that?”). It opened from inside the last loupe's own answer, while
    // the Mac was still taking that one down. Now it waits at least 0.2 s, and until the Mac's loupe (its own process,
    // ColorSampler) has no window left on screen, or 1 s at most
    func pickAgain() {
        let t0 = Date()
        func check() {
            let waited = Date().timeIntervalSince(t0)
            if waited >= 1.0 || (waited >= 0.2 && !Picker.loupeOnScreen) {
                Debug.log("the loupe again, after \(Int(waited * 1000)) ms")
                pick()
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { MainActor.assumeIsolated { check() } }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { MainActor.assumeIsolated { check() } }
    }

    func nameBeside(_ cap: Capture, at p: NSPoint) {
        let s = store
        archive.placeholder(hex: cap.hex, app: cap.app) { [weak self] ph in
            self?.namer.show(hex: cap.hex, placeholder: ph, at: p, takeKeys: !Debug.testing) { name in
                guard let self, let name else { Debug.log("left unnamed for later"); return }
                s.name(cap.id, name)
                if s === self.store { self.archive.name(cap.id, name) }
                Debug.log("named \(cap.hex) \"\(name)\"")
            }
        }
    }
    // The pick is written before anything else. Then, together: the picture of where it was made (Around, only with Screen
    // Recording already allowed) and, from a browser, the page's address (Address). The mark, the sound and the window land
    // once both are back, or after 1.6 seconds with whatever is: an address that comes later is still kept with the pick
    @discardableResult
    func keep(_ r: Pick, pictured: (@MainActor () -> Void)? = nil) -> Capture {
        let s = store
        let cap = s.add(hex: r.hex, app: r.app, title: r.title, palette: r.palette)
        if let u = r.url { s.setPage(cap.id, url: u, title: nil) }
        let f = InFlight()
        let t0 = Date()
        let ms = { Int(Date().timeIntervalSince(t0) * 1000) }
        let finish: @MainActor () -> Void = { [weak self] in
            guard !f.landed else { return }
            f.landed = true
            self?.landed(s.capture(cap.id) ?? cap, in: s)
        }
        let one: @MainActor () -> Void = { f.waiting -= 1; if f.waiting <= 0 { finish() } }
        f.waiting = (r.at == nil ? 0 : 1) + (r.browser == nil ? 0 : 1)
        if r.at == nil { pictured?() }
        if f.waiting == 0 { finish(); return cap }
        if let at = r.at {
            Around.take(at: at) { shot in
                var path: String?
                if let shot { path = s.attach(cap.id, jpeg: shot.jpeg, neighbors: shot.neighbors)?.crop }
                Debug.log(shot.map { "a picture of where it was picked: \($0.pixels) px square, \($0.jpeg.count / 1024) KB, \(path ?? "not written"), in \(ms()) ms" }
                          ?? "no picture (Screen Recording \(Around.allowed ? "allowed" : "not allowed")); the place stays a blur")
                pictured?()
                one()
            }
        }
        if let b = r.browser {
            Address.ask(b, mayAsk: !Debug.testing) { page, why in
                if let page { s.setPage(cap.id, url: page.url, title: page.title) }
                Debug.log(page.map { "the page: \(Debug.host($0.url)), \($0.title == nil ? "no title" : "its title"), \(why), in \(ms()) ms" + (f.landed ? ", after it landed: kept for the next load" : "") } ?? "no page: \(why)")
                one()
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { MainActor.assumeIsolated { finish() } }
        return cap
    }
    private func landed(_ c: Capture, in s: Store) {
        setMark(c.hex)
        bump()
        // Switched archives while the picture was taken: the pick stays in the one it was made in
        if s === store { archive.land(c) }
    }

    // The mark takes the last color you kept (A99); before the first, it's the menu bar's own ink
    func setMark(_ hex: String?) {
        statusItem.button?.image = Mark.image(hex.flatMap(Mark.color))
    }
    // It bumps as the color lands (A129)
    func bump() {
        guard let b = statusItem.button else { return }
        b.wantsLayer = true
        guard let layer = b.layer else { return }
        let f = layer.frame
        layer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        layer.position = CGPoint(x: f.midX, y: f.midY)
        let a = CAKeyframeAnimation(keyPath: "transform.scale")
        a.values = [1, 1.22, 1]
        a.keyTimes = [0, 0.35, 1]
        a.duration = 0.36
        a.timingFunctions = [CAMediaTimingFunction(name: .easeOut), CAMediaTimingFunction(name: .easeInEaseOut)]
        layer.add(a, forKey: "bump")
    }
}

// One pick on its way: how many answers it's still waiting for, and whether it has landed
@MainActor
private final class InFlight {
    var waiting = 0
    var landed = false
}
