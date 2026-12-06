// swift-tools-version:5.9
// Palit for the Mac (entry 304): the hybrid Noah picked for the live demo (B, D55). A native shell in the menu bar does what
// a browser can't, the hotkey and picking a real color from anything on screen with where it came from, and v3's own window
// shows the archive. Built with the command line tools (no Xcode on this Mac yet): sh Palette/build.sh
import PackageDescription

let package = Package(
    name: "Palit",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "Palit", path: "Sources/Palit")
    ]
)
