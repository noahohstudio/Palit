import AppKit

// The address of the page a color was picked from (Noah, November 6: “Keep the address”). A browser's window title is the
// page's title, never its address, so Palit asks the browser itself, over Apple Events, for the address of the tab in the
// window under the pointer: Safari, Chrome, Arc, Dia, Brave or Edge. It finds that window by its place on screen, then its
// title, then its order among the browser's windows, and only then takes the front one.
//
// The Mac asks once per browser (“Palit wants to control Safari”), with Info.plist's NSAppleEventsUsageDescription. Nothing
// waits on it: the pick is kept first, and an address that comes back too late for the window is still kept with the pick.
// Without the permission, the pick keeps what it has. Only http, https and file addresses are kept, on this Mac (principle 5).
enum Address {
    struct Window: Sendable {
        let bundle: String
        let title: String?
        let bounds: CGRect
        let rank: Int
        let point: CGPoint      // the pick, in the screen's global points from the top left
    }
    // What the browser said: the tab's address and its title, and how its window was found
    struct Page: Sendable {
        let url: String?
        let title: String?
        let how: String
    }

    // Each browser's codes for the tab you're looking at and its address, from its scripting dictionary (Safari's .sdef says
    // current tab cTab and URL pURL; Chrome's, Arc's and Dia's say active tab acTa and URL “URL ”). The script uses the codes
    // themselves, so it never needs the browser's dictionary
    struct Kind: Sendable { let tab: String; let url: String }
    static let kinds: [String: Kind] = [
        "com.apple.Safari": Kind(tab: "cTab", url: "pURL"),
        "com.apple.SafariTechnologyPreview": Kind(tab: "cTab", url: "pURL"),
        "com.google.Chrome": Kind(tab: "acTa", url: "URL "),
        "company.thebrowser.Browser": Kind(tab: "acTa", url: "URL "),   // Arc
        "company.thebrowser.dia": Kind(tab: "acTa", url: "URL "),       // Dia
        "com.brave.Browser": Kind(tab: "acTa", url: "URL "),
        "com.microsoft.edgemac": Kind(tab: "acTa", url: "URL "),
    ]

    enum Permission: String { case allowed = "allowed", notAsked = "not asked yet", denied = "not allowed", notRunning = "not open", unknown = "unknown" }

    // Never asks: only says what the Mac would do
    static func permission(_ bundle: String) -> Permission {
        let target = NSAppleEventDescriptor(bundleIdentifier: bundle)
        guard let desc = target.aeDesc else { return .unknown }
        switch AEDeterminePermissionToAutomateTarget(desc, AEEventClass(typeWildCard), AEEventID(typeWildCard), false) {
        case noErr: return .allowed
        case -1744: return .notAsked       // errAEEventWouldRequireUserConsent
        case -1743: return .denied         // errAEEventNotPermitted
        case -600: return .notRunning      // procNotFound
        default: return .unknown
        }
    }

    // Calls back once, on the main thread, with the page (or nil) and why not. The first time, the Mac's question can keep it
    // waiting until it's answered; with mayAsk false (a test), a browser that hasn't been asked yet is left alone
    static func ask(_ w: Window, mayAsk: Bool, _ done: @escaping @MainActor (Page?, String) -> Void) {
        guard let kind = kinds[w.bundle] else { Task { @MainActor in done(nil, "not a browser") }; return }
        let script = source(w, kind)
        DispatchQueue.global(qos: .userInitiated).async {
            let p = permission(w.bundle)
            if p == .denied || (p == .notAsked && !mayAsk) {
                Task { @MainActor in done(nil, "Apple Events for \(w.bundle): \(p.rawValue)") }
                return
            }
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            proc.arguments = ["-e", script]
            let out = Pipe(), err = Pipe()
            proc.standardOutput = out
            proc.standardError = err
            do { try proc.run() } catch {
                Task { @MainActor in done(nil, "osascript didn't start: \(error.localizedDescription)") }
                return
            }
            let said = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            let complaint = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            proc.waitUntilExit()
            // Three lines: the address, the title, and how the window was found
            let lines = said.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            let u = lines.count > 0 ? lines[0] : ""
            // A web page's address, or a file's when the tab shows one from this Mac (an image opened from disk); a start page
            // or an empty tab has none
            let url = u.hasPrefix("https://") || u.hasPrefix("http://") || u.hasPrefix("file://") ? u : nil
            let t = lines.count > 1 ? lines[1] : ""
            let title = t.isEmpty || t == "missing value" ? nil : t
            let how = lines.count > 2 ? lines[2] : "?"
            let page = url == nil && title == nil ? nil : Page(url: url, title: title, how: how)
            Task { @MainActor in done(page, page == nil ? (complaint.isEmpty ? "nothing from the tab (\(how))" : complaint) : "window found by \(how)") }
        }
    }

    // The window under the pointer, found again in the browser's own terms (Noah, November 6: picks from different tabs all
    // read “Safari”). First the frontmost of its visible windows whose bounds hold the pick point, which needs no window
    // title; then the title, when Screen Recording shares it; then its order among the browser's windows; then the front one
    static func source(_ w: Window, _ k: Kind) -> String {
        let t = (w.title ?? "").replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: " ")
        let px = Int(w.point.x.rounded()), py = Int(w.point.y.rounded())
        return """
        with timeout of 20 seconds
          tell application id "\(w.bundle)"
            set tw to missing value
            set how to "the front window"
            set ws to windows
            repeat with w in ws
              try
                if visible of w then
                  set b to bounds of w
                  if \(px) ≥ (item 1 of b) and \(px) < (item 3 of b) and \(py) ≥ (item 2 of b) and \(py) < (item 4 of b) then
                    set tw to contents of w
                    set how to "where it was picked"
                    exit repeat
                  end if
                end if
              end try
            end repeat
            if tw is missing value and "\(t)" is not "" then
              repeat with w in ws
                try
                  if name of w is "\(t)" then
                    set tw to contents of w
                    set how to "its title"
                    exit repeat
                  end if
                end try
              end repeat
            end if
            if tw is missing value then
              try
                set tw to window \(w.rank)
                set how to "its order"
              end try
            end if
            if tw is missing value then set tw to front window
            set tb to «class \(k.tab)» of tw
            set u to ""
            set n to ""
            try
              set u to «class \(k.url)» of tb
            end try
            try
              set n to «class pnam» of tb
            end try
            return (u as text) & linefeed & (n as text) & linefeed & how
          end tell
        end timeout
        """
    }
}
