import AppKit
import WebKit

// For checking a build without a person at the Mac. With PALIT_DEBUG set it says what happens on standard output, and:
//   --test-pick "#c4552d" "Safari" "Crocoite - Wikipedia"   keeps that color as if it were picked there
//     --at 640,400       as if picked at that point (global points from the top left of the main display), so its picture
//                        is taken there when Screen Recording is allowed; "auto" in place of the hex reads the pixel there
//     --url <address>    as if the browser gave that page's address (Address); a test pick never asks a browser itself
//     --test-name "Crocoite"   as if ⌥ were held: the naming field opens, takes that name and Return
//     --namer-snapshot <path.png>   saves the naming field as it shows
//   --test-palette "#c4552d,#e09336,#2e6b6f" "Safari" "Title"   as if ⇧ were held for all but the last: one palette
//   --eval "<script>"    runs in the page before the snapshot (PalitV2.card(1) opens No. 001's card)
//   --snapshot <path.png>                                   opens the window and saves a picture of it
//   --test-drop right|left|float   carries the side chip off its edge and lets it go there (never remembered)
//   --test-window        opens the window, closes it a second later, and logs how it faded each way
@MainActor
enum Debug {
    static var on: Bool { ProcessInfo.processInfo.environment["PALIT_DEBUG"] != nil }
    // A test pick never makes the Mac ask anything (Address leaves a browser that hasn't been asked yet alone)
    static var testing: Bool { on && ["--test-pick", "--test-palette", "--test-hover", "--test-address", "--test-drop", "--test-window"].contains(where: CommandLine.arguments.contains) }

    // An address in the log by its site alone (the log may be shared)
    static func host(_ url: String?) -> String { url.flatMap { URL(string: $0)?.host } ?? "no address" }

    static func log(_ s: String) {
        guard on else { return }
        print("palit: " + s)
        fflush(stdout)
    }

    // A window's alpha every 40 ms, nine times, in one line of the log ("gone" once it's off the screen)
    static func watchAlpha(_ w: NSWindow, _ label: String, _ seen: [String] = []) {
        let now = seen + [w.isVisible ? String(format: "%.2f", w.alphaValue) : "gone"]
        if now.count > 8 { log("window \(label): " + now.joined(separator: " ")); return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { MainActor.assumeIsolated { watchAlpha(w, label, now) } }
    }

    static func start(_ d: AppDelegate) {
        let args = CommandLine.arguments
        guard on else { return }
        log("Screen Recording \(Around.allowed ? "allowed" : "not allowed"): picks \(Around.allowed ? "take" : "don't take") a picture of where they were made")
        let browsers = NSWorkspace.shared.runningApplications.compactMap { a -> String? in
            guard let id = a.bundleIdentifier, Address.kinds[id] != nil else { return nil }
            return "\(a.localizedName ?? id) \(Address.permission(id).rawValue)"
        }
        log("Apple Events (the page's address): " + (browsers.isEmpty ? "no browser open" : browsers.joined(separator: ", ")))
        log("the mark's menu: " + d.menu().items.map { $0.isSeparatorItem ? "|" : $0.title + ($0.isEnabled ? "" : " (a line)") }.joined(separator: " · "))
        // --test-address x,y: asks the browser window at that point (global points from the top left) for its page, as a pick
        // there would, without ever making the Mac ask; logs the site, whether a title came, and how the window was found
        if let i = args.firstIndex(of: "--test-address"), i + 1 < args.count {
            let n = args[i + 1].split(separator: ",").compactMap { Double($0) }
            // A bundle identifier in place of the point asks that browser's front window, as the last fallback would
            if Address.kinds[args[i + 1]] != nil {
                let t0 = Date()
                Address.ask(Address.Window(bundle: args[i + 1], title: nil, bounds: .zero, rank: 1, point: CGPoint(x: -9999, y: -9999)), mayAsk: false) { page, why in
                    log("address test of \(args[i + 1]): \(host(page?.url)), \(page?.title.map { "a title of \($0.count) characters" } ?? "no title"); \(why), in \(Int(Date().timeIntervalSince(t0) * 1000)) ms")
                }
            } else if n.count == 2, let primary = NSScreen.screens.first {
                let src = Picker.source(at: NSPoint(x: n[0], y: primary.frame.maxY - n[1]))
                if let b = src.browser {
                    let t0 = Date()
                    Address.ask(b, mayAsk: false) { page, why in
                        log("address test at \(Int(n[0])),\(Int(n[1])) in \(src.app ?? "?"): \(host(page?.url)), \(page?.title.map { "a title of \($0.count) characters" } ?? "no title"); \(why), in \(Int(Date().timeIntervalSince(t0) * 1000)) ms")
                    }
                } else { log("address test: no browser window at \(Int(n[0])),\(Int(n[1])) (\(src.app ?? "nothing"))") }
            }
        }
        guard testing || args.contains("--snapshot") else { return }
        func value(_ flag: String) -> String? {
            guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
            return args[i + 1]
        }
        d.archive.onReady = {
            if let i = args.firstIndex(of: "--test-pick"), i + 1 < args.count {
                let app = i + 2 < args.count && !args[i + 2].hasPrefix("--") ? args[i + 2] : nil
                let title = i + 3 < args.count && !args[i + 3].hasPrefix("--") ? args[i + 3] : nil
                let at = value("--at").flatMap { s -> CGPoint? in
                    let n = s.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
                    return n.count == 2 ? CGPoint(x: n[0], y: n[1]) : nil
                }
                let url = value("--url")
                let naming = value("--test-name")
                let mouse = at.flatMap { a in NSScreen.screens.first.map { NSPoint(x: a.x, y: $0.frame.maxY - a.y) } }
                    ?? NSScreen.main.map { NSPoint(x: $0.frame.midX, y: $0.frame.midY) }
                let keep: @MainActor (String) -> Void = { hex in
                    d.picked(Pick(hex: hex, app: app, title: title, at: at, url: url, naming: naming != nil, mouse: mouse))
                    if let naming {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                            if let path = value("--namer-snapshot"), let v = d.namer.view, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                                v.cacheDisplay(in: v.bounds, to: rep)
                                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
                                log("the naming field, saved")
                            }
                            d.namer.type(naming)
                            d.namer.commit()
                        }
                    }
                    log("kept \(hex) from \(app ?? "?"), \(title ?? "no title")\(at.map { " at \(Int($0.x)),\(Int($0.y))" } ?? ""); \(d.store.captures.count) picks in \(d.store.url.path)")
                }
                let hex = args[i + 1].lowercased()
                if hex == "auto", let at {
                    Around.take(at: at) { shot in
                        guard let shot else { log("auto: no picture at \(Int(at.x)),\(Int(at.y)), so nothing kept"); return }
                        keep(shot.center)
                    }
                } else {
                    keep(hex)
                }
            }
            if let i = args.firstIndex(of: "--test-palette"), i + 1 < args.count {
                let hexes = args[i + 1].split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
                let app = i + 2 < args.count && !args[i + 2].hasPrefix("--") ? args[i + 2] : nil
                let title = i + 3 < args.count && !args[i + 3].hasPrefix("--") ? args[i + 3] : nil
                for (k, hex) in hexes.enumerated() { d.picked(Pick(hex: hex, app: app, title: title, more: k < hexes.count - 1)) }
                log("kept \(hexes.count) with ⇧ held for all but the last: \(Set(d.store.captures.compactMap { $0.palette }).count) run(s)")
            }
            // --test-hover: opens the side chip as if the pointer had come to it; with the pointer elsewhere it shuts on its own
            if args.contains("--test-hover") { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { d.chip.testHover() } }
            if let to = value("--test-drop") { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { d.chip.testDrop(to) } }
            // --test-window: the window's alpha every 40 ms as it opens, and again as it closes a second later
            if args.contains("--test-window") {
                let w = d.archive.window
                d.archive.show(); watchAlpha(w, "opens")
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { d.archive.hide(); watchAlpha(w, "closes") }
                // Opened again halfway through closing: it comes back from where it was
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { d.archive.show(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { d.archive.hide(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { d.archive.show(); watchAlpha(w, "reopened while closing") } } }
            }
            if let path = value("--snapshot") {
                d.archive.show()
                if let js = value("--eval") {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                        d.archive.web.evaluateJavaScript(js) { r, e in log("eval: \(r.map { "\($0)" } ?? "")\(e.map { " \($0)" } ?? "")") }
                    }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                    d.archive.web.evaluateJavaScript("[innerWidth, innerHeight, document.getElementById('body').scrollTop, (document.querySelector('#body .day b') || {}).textContent, document.querySelectorAll('#body .src img').length + ' places with a picture', document.querySelectorAll('#body .src.mos').length + ' as a blur', (document.querySelector('.spec .sp-src img.crop') ? 'the card shows its picture' : '')].join(' | ')") { r, _ in log("page: \(r ?? "")") }
                    d.archive.web.takeSnapshot(with: nil) { image, error in
                        guard let image, let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
                              let png = rep.representation(using: .png, properties: [:]) else { log("no snapshot: \(String(describing: error))"); return }
                        try? png.write(to: URL(fileURLWithPath: path))
                        let tb = d.archive.window.frame.height - d.archive.window.contentLayoutRect.height
                        log("snapshot saved; window \(Int(d.archive.window.frame.width))x\(Int(d.archive.window.frame.height)), title bar \(Int(tb))")
                    }
                }
            }
        }
    }
}
