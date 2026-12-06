import AppKit

struct Pick {
    let hex: String
    let app: String?
    let title: String?
    // Where it was picked, in the screen's global points from the top left (Around takes its picture there)
    var at: CGPoint? = nil
    // The browser window it was picked from, when it was one (Address asks that browser for the page's address)
    var browser: Address.Window? = nil
    // An address already known (a test's --url)
    var url: String? = nil
    // The keys held as the click landed: ⇧ keeps a palette (A45), ⌥ names it there (Noah, November 6)
    var more = false
    var naming = false
    // The palette a run of ⇧ picks makes together (the delegate gives each run its id)
    var palette: String? = nil
    // The pointer, in the screen's own coordinates, for the naming field
    var mouse: NSPoint? = nil
}

// Picking with the Mac's own loupe (NSColorSampler, CLAUDE.md's first version), then where it came from: the app whose window
// was under the pointer, and the window's title when the Mac shares it (only with Screen Recording allowed; without it, just
// the app). No permission is asked for here. The picture of where it was picked, and a browser page's address, come after
// it's kept (Around, Address).
@MainActor
final class Picker {
    private var sampler: NSColorSampler?

    func pick(_ done: @escaping @MainActor (Pick?) -> Void) {
        guard sampler == nil else { return }
        let s = NSColorSampler()
        sampler = s
        s.show { [weak self] color in
            MainActor.assumeIsolated {
                self?.sampler = nil
                guard let color, let hex = Picker.hex(color) else { done(nil); return }
                let p = NSEvent.mouseLocation
                let src = Picker.source(at: p)
                // A color picked off Palit's own window gets no picture: the picture leaves Palit out, so it would show
                // what's under the window, not where the color came from
                let own = NSApp.windows.contains { $0.isVisible && $0.frame.contains(p) }
                // The keys held right as the click landed
                let keys = NSEvent.modifierFlags
                done(Pick(hex: hex, app: src.app, title: src.title, at: own ? nil : Around.global(p), browser: own ? nil : src.browser,
                          more: keys.contains(.shift), naming: keys.contains(.option), mouse: p))
            }
        }
    }

    // Whether the Mac's loupe still has a window on screen (it's drawn by its own process, ColorSampler, and can linger after
    // its answer). Window owners are shared without Screen Recording
    static var loupeOnScreen: Bool {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.contains { ($0[kCGWindowOwnerName as String] as? String) == "ColorSampler" && ($0[kCGWindowAlpha as String] as? Double ?? 1) > 0 }
    }

    // In sRGB, the archive's space (Björn Ottosson's OKLab math starts from it)
    static func hex(_ c: NSColor) -> String? {
        guard let s = c.usingColorSpace(.sRGB) else { return nil }
        func byte(_ v: CGFloat) -> Int { Int((max(0, min(1, v)) * 255).rounded()) }
        return String(format: "#%02x%02x%02x", byte(s.redComponent), byte(s.greenComponent), byte(s.blueComponent))
    }

    // The frontmost ordinary window under the point, skipping Palit's own. When it's a browser's, also what Address needs to
    // find that window again: its bounds, and its place among that app's windows, front to back
    static func source(at p: NSPoint) -> (app: String?, title: String?, browser: Address.Window?) {
        guard let primary = NSScreen.screens.first,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return (nil, nil, nil) }
        let pt = CGPoint(x: p.x, y: primary.frame.maxY - p.y)
        let me = ProcessInfo.processInfo.processIdentifier
        var seen: [Int32: Int] = [:]
        for w in list {
            guard (w[kCGWindowLayer as String] as? Int) == 0,
                  let pid = w[kCGWindowOwnerPID as String] as? Int32, pid != me,
                  (w[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let bounds = w[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds)
            else { continue }
            seen[pid, default: 0] += 1
            guard rect.contains(pt) else { continue }
            let running = NSRunningApplication(processIdentifier: pid)
            let app = running?.localizedName ?? w[kCGWindowOwnerName as String] as? String
            let title = (w[kCGWindowName as String] as? String).flatMap { $0.isEmpty ? nil : $0 }
            let browser = running?.bundleIdentifier.flatMap { id in
                Address.kinds[id].map { _ in Address.Window(bundle: id, title: title, bounds: rect, rank: seen[pid] ?? 1, point: pt) }
            }
            return (app, title, browser)
        }
        return ("Desktop", nil, nil)
    }
}
