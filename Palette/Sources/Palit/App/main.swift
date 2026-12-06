import AppKit

// A menu bar app: no Dock icon (LSUIElement in Info.plist, and the accessory policy here)
MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}
