import Foundation

// The demo's two archives (Noah, October 29: "could we have two sample versions? A fresh start always, and one that is
// deeply integrated? Say year 2-3?"). A fresh start opens empty, the way a first-time user sees it (A71), so the first pick
// is No. 001. Two years in opens on two and a half years of colors, palettes and pins, made up on purpose (D25), with your
// picks landing on top. Each keeps its own picks while Palit is open, and starts over when it opens again
enum Mode: String, CaseIterable {
    case fresh, years

    var title: String { self == .fresh ? "Fresh start" : "Two years in" }
    var archive: String { self == .fresh ? "empty" : "years" }
    var file: String { "demo-\(rawValue).json" }

    static var saved: Mode {
        get { Mode(rawValue: UserDefaults.standard.string(forKey: "mode") ?? "") ?? .fresh }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "mode") }
    }
}
