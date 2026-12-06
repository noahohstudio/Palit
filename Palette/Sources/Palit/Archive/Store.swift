import Foundation

// Every real pick, kept on this Mac in ~/Library/Application Support/Palit/ (principle 5, local and private). A pick is
// written the moment it's made, and its number comes from its place in the list. What you change in the window (a name, a
// note, a pin) comes back here and stays with it. The demo's two archives (entry 305) each keep their own file, and each
// starts over when Palit opens, so every demo starts the same.
//
// A pick's picture of where it was made (Around) is a JPEG beside the file, in demo-<mode>-crops/, named by the pick's id and
// kept in the pick by its path from this folder (principle 2). The window gets it as a data URL (web), so it shows wherever
// the page was loaded from. Starting an archive over takes its pictures with it.
struct Capture: Codable {
    var id: String
    var hex: String
    var app: String?
    var title: String?
    var at: String
    var name: String?
    var note: String?
    var pinned: Bool?
    var crop: String?
    var neighbors: [String]?
    // The page's address, when it was picked from a browser (Address)
    var url: String?
    // The run of ⇧ picks it was kept in: v3 makes them one palette once two share it
    var palette: String?
}

@MainActor
final class Store {
    let url: URL
    let dir: URL
    let crops: URL
    private(set) var captures: [Capture] = []

    // PALIT_STORE points it at another folder, so a test never writes into a real archive
    init(file: String, reset: Bool) {
        dir = ProcessInfo.processInfo.environment["PALIT_STORE"].map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Palit", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        url = dir.appendingPathComponent(file)
        crops = dir.appendingPathComponent((file as NSString).deletingPathExtension + "-crops", isDirectory: true)
        if reset { try? FileManager.default.removeItem(at: crops); save(); return }
        if let data = try? Data(contentsOf: url), let list = try? JSONDecoder().decode([Capture].self, from: data) {
            captures = list
        }
    }

    func add(hex: String, app: String?, title: String?, palette: String? = nil) -> Capture {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var c = Capture(id: UUID().uuidString.lowercased(), hex: hex, app: app, title: title, at: f.string(from: Date()))
        c.palette = palette
        captures.append(c)
        save()
        return c
    }

    // The picture and the samples around a pick, once Around has them. The samples stay even if the picture can't be written
    func attach(_ id: String, jpeg: Data, neighbors: [String]) -> Capture? {
        guard let i = captures.firstIndex(where: { $0.id == id }) else { return nil }
        let path = crops.lastPathComponent + "/" + id + ".jpg"
        do {
            try FileManager.default.createDirectory(at: crops, withIntermediateDirectories: true)
            try jpeg.write(to: dir.appendingPathComponent(path), options: .atomic)
            captures[i].crop = path
        } catch {
            Debug.log("couldn't keep the picture: \(error.localizedDescription)")
        }
        captures[i].neighbors = neighbors
        save()
        return captures[i]
    }

    // A browser page's address and its tab's title, whenever they come back (Address); what comes after the pick landed shows
    // on the next load. The tab's title stands in for the window's only when the Mac didn't share one (Screen Recording off)
    @discardableResult
    func setPage(_ id: String, url: String?, title: String?) -> Capture? {
        guard let i = captures.firstIndex(where: { $0.id == id }) else { return nil }
        if let url { captures[i].url = url }
        if captures[i].title == nil, let title { captures[i].title = title }
        save()
        return captures[i]
    }

    func capture(_ id: String) -> Capture? { captures.first { $0.id == id } }

    // A name given as it was picked (⌥, the Namer)
    func name(_ id: String, _ name: String) {
        guard let i = captures.firstIndex(where: { $0.id == id }) else { return }
        captures[i].name = name
        save()
    }

    func edit(_ list: [[String: Any]]) {
        var changed = false
        for e in list {
            guard let id = e["id"] as? String, let i = captures.firstIndex(where: { $0.id == id }) else { continue }
            captures[i].name = e["name"] as? String
            captures[i].note = (e["note"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            captures[i].pinned = (e["pinned"] as? Bool) == true ? true : nil
            changed = true
        }
        if changed { save() }
    }

    // For the page: every pick, or one, with its picture as a data URL in place of its path
    func json() -> String { encode(captures.map(web)) }
    func json(_ c: Capture) -> String { encode(web(c)) }

    private func web(_ c: Capture) -> Capture {
        var w = c
        w.crop = c.crop.flatMap { try? Data(contentsOf: dir.appendingPathComponent($0)) }.map { "data:image/jpeg;base64," + $0.base64EncodedString() }
        return w
    }

    private func encode<T: Encodable>(_ v: T) -> String {
        guard let data = try? JSONEncoder().encode(v) else { return "null" }
        return String(decoding: data, as: UTF8.self)
    }

    private func save() {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? enc.encode(captures) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
