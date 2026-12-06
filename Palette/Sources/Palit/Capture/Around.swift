import AppKit
import ScreenCaptureKit

// A picture of where a real pick was made (Noah, November 5: “could we have real images where the context should be? Instead
// of blurs/pixels”): 180 points square around the pick, the framing v3's own desks keep (cropOf), and the eight samples 12
// points around it, so the blur has the real colors when there's no picture (CLAUDE.md principle 2).
//
// Only when Screen Recording is already allowed. Palit never asks for it here: ScreenCaptureKit would show the Mac's prompt,
// so nothing of it runs without CGPreflightScreenCaptureAccess. Without it, a pick keeps its place as a blur, as before.
// Palit's own windows (the archive, the palette at the edge) and the Mac's loupe (its own process, ColorSampler) are left
// out of the picture.
@MainActor
enum Around {
    struct Shot {
        let jpeg: Data
        let neighbors: [String]
        let center: String      // the pixel under the pick (for --test-pick auto)
        let pixels: Int         // the picture's side, in pixels
    }

    static let side: CGFloat = 180
    static let step: CGFloat = 12
    static var allowed: Bool { CGPreflightScreenCaptureAccess() }

    // The pointer's place in the screen's global points, from the top left of the main display (the window list's space)
    static func global(_ cocoa: NSPoint) -> CGPoint? {
        guard let primary = NSScreen.screens.first else { return nil }
        return CGPoint(x: cocoa.x, y: primary.frame.maxY - cocoa.y)
    }

    // Calls back once, on the main thread: with the picture, or nil when it isn't allowed, fails or takes over a second and
    // a half (the pick is already kept by then, so nothing waits on this for long)
    static func take(at p: CGPoint, _ done: @escaping @MainActor (Shot?) -> Void) {
        guard allowed else { done(nil); return }
        let once = Once()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            MainActor.assumeIsolated { if once.first() { Debug.log("the picture took too long; the place stays a blur"); done(nil) } }
        }
        Task { @MainActor in
            let s = await shot(at: p)
            if once.first() { done(s) }
        }
    }

    private final class Once {
        private var used = false
        func first() -> Bool { defer { used = true }; return !used }
    }

    private static func shot(at p: CGPoint) async -> Shot? {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let display = content.displays.first(where: { CGDisplayBounds($0.displayID).contains(p) }) else {
                Debug.log("no display at \(p)"); return nil
            }
            let bounds = CGDisplayBounds(display.displayID)
            let me = ProcessInfo.processInfo.processIdentifier
            let skip = content.applications.filter {
                $0.processID == me || $0.applicationName == "ColorSampler" || $0.bundleIdentifier.localizedCaseInsensitiveContains("colorsampler")
            }
            let filter = SCContentFilter(display: display, excludingApplications: skip, exceptingWindows: [])

            // The square, kept whole inside the display: near an edge the pick sits off center, the way v3's hiCrop does it
            let s = min(side, bounds.width, bounds.height)
            let x = max(bounds.minX, min(bounds.maxX - s, p.x - s / 2))
            let y = max(bounds.minY, min(bounds.maxY - s, p.y - s / 2))
            let scale = CGFloat(filter.pointPixelScale > 0 ? filter.pointPixelScale : 1)
            let config = SCStreamConfiguration()
            config.sourceRect = CGRect(x: x - bounds.minX, y: y - bounds.minY, width: s, height: s)
            config.width = Int((s * scale).rounded())
            config.height = config.width
            config.showsCursor = false
            config.colorSpaceName = CGColorSpace.sRGB
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)

            // Drawn into sRGB at 8 bits a channel, the archive's space, so the samples and the JPEG match the hex
            let w = image.width, h = image.height
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
                  let raw = ctx.data else { return nil }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            guard let flat = ctx.makeImage(), let jpeg = jpeg(flat) else { return nil }
            let px = raw.bindMemory(to: UInt8.self, capacity: w * h * 4)
            let k = CGFloat(w) / s
            func hex(_ dx: CGFloat, _ dy: CGFloat) -> String {
                let cx = max(0, min(w - 1, Int(((p.x - x + dx) * k).rounded(.down))))
                let cy = max(0, min(h - 1, Int(((p.y - y + dy) * k).rounded(.down))))
                let i = (cy * w + cx) * 4
                return String(format: "#%02x%02x%02x", px[i], px[i + 1], px[i + 2])
            }
            // In v3's order: the row above, left to right; left and right; the row below
            let around: [(CGFloat, CGFloat)] = [(-1, -1), (0, -1), (1, -1), (-1, 0), (1, 0), (-1, 1), (0, 1), (1, 1)]
            return Shot(jpeg: jpeg, neighbors: around.map { hex($0.0 * step, $0.1 * step) }, center: hex(0, 0), pixels: w)
        } catch {
            Debug.log("no picture: \(error.localizedDescription)")
            return nil
        }
    }

    private static func jpeg(_ image: CGImage) -> Data? {
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, "public.jpeg" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: 0.86] as CFDictionary)
        return CGImageDestinationFinalize(dest) ? out as Data : nil
    }
}
