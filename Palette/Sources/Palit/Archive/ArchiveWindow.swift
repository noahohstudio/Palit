import AppKit
import WebKit

// Palit's window: a real Mac window, its title bar see-through, around v3's own window (design/v3/index.html?app), so the
// polish in v3 is the polish here. The page and the shell talk through one message handler, "palit":
//   page → shell: ready, mark (the last color), strips (the palette at the screen's edge), hide (Esc), edits (names,
//   notes, pins), regions (where the bar drags)
//   shell → page: PalitApp.load(every pick), PalitApp.real(a new pick), PalitApp.bar(title bar height, lights' end)
@MainActor
final class ArchiveWindow: NSObject, NSWindowDelegate, WKScriptMessageHandler, WKNavigationDelegate {
    let window: NSWindow
    let web: PalitWebView
    private(set) var store: Store
    private var mode: Mode
    var onMark: ((String?) -> Void)?
    var onStrips: (([Swatch], Bool, Int?) -> Void)?
    private(set) var ready = false
    var onReady: (() -> Void)?

    init(store: Store, mode: Mode) {
        self.store = store
        self.mode = mode
        let config = WKWebViewConfiguration()
        config.mediaTypesRequiringUserActionForPlayback = []
        let content = WKUserContentController()
        // The page's errors come back to the shell's log (PALIT_DEBUG)
        content.addUserScript(WKUserScript(source: "addEventListener('error', function (e) { try { webkit.messageHandlers.palit.postMessage({ kind: 'error', data: String(e.message) + ' ' + e.filename + ':' + e.lineno }); } catch (x) {} });", injectionTime: .atDocumentStart, forMainFrameOnly: true))
        config.userContentController = content
        let frame = NSRect(x: 0, y: 0, width: 1120, height: 776)
        web = PalitWebView(frame: frame, configuration: config)
        window = NSWindow(contentRect: frame, styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        super.init()
        content.add(Relay(self), name: "palit")
        web.navigationDelegate = self
        window.title = "Palit"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        // An empty toolbar makes the title bar as tall as v3's bar, so the traffic lights sit in it
        window.toolbar = NSToolbar(identifier: "palit")
        window.toolbarStyle = .unified
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 760, height: 520)
        // v3's white paper behind the page, so the first open never shows an empty gray window before the page paints
        // (seen in a screen recording on November 24: a gray frame, then the page)
        window.backgroundColor = .white
        web.underPageBackgroundColor = .white
        window.delegate = self
        window.contentView = web
        window.center()
        window.setFrameAutosaveName("Palit")
        load()
    }

    // The page: v3 inside the app by default; PALIT_WEB=http://localhost:8790/design/ loads it live from the dev server.
    // Which archive it shows is the mode: a fresh start, or two and a half years in (entry 305)
    private func load() {
        var query = "app&archive=" + mode.archive
        // To try a weight in the app too (entry 308): `defaults write com.usepalit.palit weight thin` (or light, or regular)
        if let w = UserDefaults.standard.string(forKey: "weight") { query += "&cfg=weight:" + w }
        if let base = ProcessInfo.processInfo.environment["PALIT_WEB"], let url = URL(string: base + "v3/index.html?" + query) {
            web.load(URLRequest(url: url))
            return
        }
        guard let root = Bundle.main.resourceURL?.appendingPathComponent("web", isDirectory: true).absoluteURL else { return }
        var parts = URLComponents(url: root.appendingPathComponent("v3/index.html"), resolvingAgainstBaseURL: false)
        parts?.query = query
        if let url = parts?.url { Debug.log("loading \(url.path)"); web.loadFileURL(url, allowingReadAccessTo: root) }
    }

    // Switching archives, or starting one over: the page loads again with that mode's picks
    func reload(store: Store, mode: Mode) {
        self.store = store
        self.mode = mode
        ready = false
        load()
    }

    func toggle() {
        if window.isVisible && window.isKeyWindow && !closing { hide() } else { show() }
    }
    // Opening and closing fade the way v3's own window does (.pw, fadeIn 240ms ease-out, and .out as it goes), for the
    // screen recordings of November 24: the window used to appear and vanish in one frame. Opened again while it's still
    // fading out, it comes back from where it is
    private var fades = 0
    private var closing = false
    func show() {
        NSApp.activate(ignoringOtherApps: true)
        fades += 1
        let appearing = !window.isVisible || closing
        closing = false
        if !window.isVisible { window.alphaValue = 0 }
        window.makeKeyAndOrderFront(nil)
        sendBar()
        if appearing { fade(to: 1, ease: .easeOut) }
    }
    func hide() {
        guard window.isVisible, !closing else { return }
        fades += 1
        let mine = fades
        closing = true
        fade(to: 0, ease: .easeIn) { [weak self] in
            guard let self, self.fades == mine else { return }
            self.closing = false
            self.window.orderOut(nil)
            self.window.alphaValue = 1
        }
    }
    private func fade(to alpha: CGFloat, ease: CAMediaTimingFunctionName, then: (@MainActor () -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.24
            ctx.timingFunction = CAMediaTimingFunction(name: ease)
            window.animator().alphaValue = alpha
        } completionHandler: {
            MainActor.assumeIsolated { then?() }
        }
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        hide()
        return false
    }
    func windowDidResize(_ notification: Notification) { sendBar() }

    // A new pick lands in the page, with its picture (Store.json gives it as a data URL). Before the page is ready, load()
    // brings it with the rest
    func land(_ c: Capture) {
        guard ready else { return }
        web.evaluateJavaScript("PalitApp.real(" + store.json(c) + ")") { [weak self] result, _ in
            Debug.log("landed No. \(result.map { "\($0)" } ?? "?")")
            guard Debug.on else { return }
            self?.web.evaluateJavaScript("[innerWidth, innerHeight, document.getElementById('body').scrollTop].join(' ')") { r, _ in Debug.log("after landing: \(r ?? "")") }
        }
    }

    // A name given as the color was picked, shown in the page (its edits then come back to the shell as usual)
    func name(_ id: String, _ name: String) {
        guard ready, let data = try? JSONEncoder().encode([id, name]) else { return }
        web.evaluateJavaScript("PalitApp.name.apply(null, " + String(decoding: data, as: UTF8.self) + ")")
    }
    // v3's placeholder for a color from that app ("Red from Safari"), for the naming field
    func placeholder(hex: String, app: String?, _ done: @escaping @MainActor (String) -> Void) {
        guard ready, let data = try? JSONEncoder().encode([hex, app ?? "Desktop"]) else { done(""); return }
        web.evaluateJavaScript("PalitApp.placeholder.apply(null, " + String(decoding: data, as: UTF8.self) + ")") { r, _ in
            MainActor.assumeIsolated { done(r as? String ?? "") }
        }
    }

    // The real title bar's height, and where the zoom button ends, so v3's bar lines up with them
    private func sendBar() {
        guard ready, let zoom = window.standardWindowButton(.zoomButton) else { return }
        let bar = window.frame.height - window.contentLayoutRect.height
        let end = zoom.convert(zoom.bounds, to: nil).maxX
        web.evaluateJavaScript("PalitApp.bar(\(Int(bar.rounded())), \(Int(end.rounded())))")
    }

    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let kind = body["kind"] as? String else { return }
        let data = body["data"]
        switch kind {
        case "ready":
            ready = true
            sendBar()
            web.evaluateJavaScript("PalitApp.load(" + store.json() + ")") { [weak self] result, error in
                Debug.log("loaded \(self?.store.captures.count ?? 0) picks; the last is No. \(result.map { "\($0)" } ?? "?")" + (error.map { "; \($0)" } ?? ""))
                self?.onReady?()
            }
        case "mark":
            onMark?(data as? String)
        case "strips":
            guard let d = data as? [String: Any] else { break }
            let list = (d["colors"] as? [[String: Any]] ?? []).compactMap { c -> Swatch? in
                guard let n = c["number"] as? Int, let hex = c["hex"] as? String else { return nil }
                return Swatch(number: n, hex: hex, rgb: c["rgb"] as? String ?? hex, oklch: c["oklch"] as? String ?? hex, label: c["label"] as? String ?? hex)
            }
            onStrips?(list, d["pinned"] is String, d["landed"] as? Int)
        case "hide":
            hide()
        case "edits":
            if let list = data as? [[String: Any]] { store.edit(list) }
        case "regions":
            if let d = data as? [String: Any] { web.setRegions(d) }
        case "error":
            Debug.log("page error: \(data ?? "")")
        default:
            break
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { Debug.log("page loaded: \(webView.url?.absoluteString ?? "")") }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { Debug.log("page failed: \(error)") }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { Debug.log("page failed: \(error)") }
}

// The content controller keeps its handler; this keeps it from keeping the window
@MainActor
private final class Relay: NSObject, WKScriptMessageHandler {
    weak var to: ArchiveWindow?
    init(_ to: ArchiveWindow) { self.to = to }
    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        to?.userContentController(c, didReceive: message)
    }
}

// The web view, with v3's bar working as the window's title bar: drag it to move the window, double-click it to zoom.
// The page says where the bar is and where its controls are, in points from the top left
final class PalitWebView: WKWebView {
    private var bar = CGRect.zero
    private var holes: [CGRect] = []

    func setRegions(_ d: [String: Any]) {
        func rect(_ a: Any?) -> CGRect? {
            guard let n = a as? [NSNumber], n.count == 4 else { return nil }
            return CGRect(x: n[0].doubleValue, y: n[1].doubleValue, width: n[2].doubleValue, height: n[3].doubleValue)
        }
        bar = rect(d["bar"]) ?? .zero
        holes = (d["holes"] as? [Any] ?? []).compactMap(rect)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let q = CGPoint(x: p.x, y: isFlipped ? p.y : bounds.height - p.y)
        if bar.contains(q) && !holes.contains(where: { $0.contains(q) }) {
            if event.clickCount == 2 { window?.performZoom(nil) } else { window?.performDrag(with: event) }
            return
        }
        super.mouseDown(with: event)
    }
}
