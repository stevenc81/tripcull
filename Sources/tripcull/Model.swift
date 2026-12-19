import AppKit
import ImageIO
import SwiftUI

/// Command-line options; the app opened from Finder uses the defaults.
struct Options {
    var settings = Settings()
    var folder: URL?
    var judge = "gemini"  // or "local"
    var model = "gemini-4-hydrogen-low"  // the only copy of the default (CLI-4)
    var reportDir: URL?
    var renderDir: URL?  // test hook: render the screens to PNG and quit
}

struct TrashResult {
    var moved = 0
    var skipped: [String] = []  // one "IMG_1.HEIC: why" for each marked photo that was not moved
    var stopped: String?  // why tripcull moved nothing more (TRS-3); not a photo
}

/// The folder cannot be listed (SEL-7).
struct UnreadableFolder: Error {}

/// App state: welcome, working on a folder, reviewing its groups, or done.
final class AppModel: ObservableObject, @unchecked Sendable {  // state changes only on the main thread
    enum Phase { case welcome, working, review, done }

    @Published var phase = Phase.welcome
    @Published var folder: URL? { didSet { folderID = folder.flatMap(identity) } }
    @Published var progress = 0.0
    @Published var status = ""
    @Published var groups: [ReviewGroup] = []
    @Published var selection: Int? = 0 {
        didSet {
            guard selection != oldValue else { return }
            photo = current.map { groups[$0].firstSuggestion } ?? 0
            hint = nil
            lastClick = nil
        }
    }
    @Published var photo = 0  // the highlighted photo in the current group: ←/→ move it, Return toggles it
    @Published var notice: String?  // e.g. Gemini was not available
    @Published var hint: String?  // e.g. why the last photo of a group cannot be deleted
    @Published var confirming = false
    @Published var result: TrashResult?
    @Published var preview: URL?  // Quick Look
    @Published var error: String?
    @Published var photoCount = 0  // photos found in the folder
    let options: Options
    private var task: Task<Void, Never>?
    private var judge: GeminiJudge?
    private var session = UUID()  // changes on every Open and Stop, so a stale scan cannot publish
    private var folderID: FileID?  // the folder as it was when it was opened (TRS-3)
    // The last single click, if it changed a mark. A refused click, another group, Open and Stop
    // clear it, so a double-click can only undo its own first click (REV-16).
    private var lastClick: (photo: Int, time: Date)?
    var showWindow: (() -> Void)?  // set by the app; opens the main window if it is closed
    var beep = { NSSound.beep() }  // tests replace it
    private let cache = NSCache<NSString, NSImage>()

    init(_ options: Options) { self.options = options }

    var toTrash: [Metrics] { groups.flatMap(\.marked) }
    var current: Int? { selection.flatMap { groups.indices.contains($0) ? $0 : nil } }

    /// Scans `url` and asks Gemini, off the main thread, then shows the groups.
    func open(_ url: URL) {
        guard phase != .working else { return }  // before the folder check: a scan ignores every new item (REV-5)
        let url = url.resolvingSymlinksInPath()
        var isDir: ObjCBool = false
        guard url.isFileURL, fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else {
            error = "“\(url.lastPathComponent)” is not a folder. Choose the folder that holds the trip photos."
            return
        }
        reset()
        folder = url
        cache.removeAllObjects()
        phase = .working
        progress = 0
        status = "Looking for photos…"
        let session = self.session
        let opts = options
        let model = self  // lives as long as the app
        let judge = options.judge == "gemini" ? GeminiJudge(model: options.model) : nil
        self.judge = judge
        task = Task.detached {
            do {
                let (groups, notice, count) = try await Self.work(url, opts, judge) { p, s in
                    DispatchQueue.main.async {
                        guard model.session == session else { return }
                        model.progress = p
                        model.status = s
                    }
                }
                DispatchQueue.main.async {
                    guard model.session == session, model.phase == .working else { return }
                    model.groups = groups
                    model.notice = notice
                    model.photoCount = count
                    model.selection = groups.isEmpty ? nil : 0
                    model.photo = groups.first?.firstSuggestion ?? 0  // didSet skips it when the selection was already 0
                    model.phase = .review
                }
            } catch is UnreadableFolder {
                DispatchQueue.main.async {
                    guard model.session == session else { return }
                    model.stop()
                    model.error = "tripcull can’t read the folder “\(url.lastPathComponent)”. Check that you have permission to open it."
                }
            } catch {}  // stopped
        }
    }

    /// Stops a scan: no more photos are checked and running Gemini calls are ended.
    func stop() {
        task?.cancel()
        judge?.cancel()
        reset()
        phase = .welcome
        folder = nil
    }

    /// Starts a new session and clears what belongs to the last folder.
    private func reset() {
        session = UUID()
        groups = []
        notice = nil
        hint = nil
        preview = nil
        confirming = false
        result = nil
        lastClick = nil
    }

    /// Scans the folder, measures the photos and asks the judge. Throws `UnreadableFolder`, and
    /// `CancellationError` after Stop: a stopped scan prints no summary and writes no report (REV-8).
    static func work(
        _ folder: URL, _ o: Options, _ judge: GeminiJudge?, report: @escaping (Double, String) -> Void
    ) async throws -> (groups: [ReviewGroup], notice: String?, photos: Int) {
        guard let (files, failed) = scan(folder) else { throw UnreadableFolder() }
        try Task.checkCancellation()
        let thumbs = fm.temporaryDirectory.appendingPathComponent("tripcull-thumbs-" + UUID().uuidString)
        defer { try? fm.removeItem(at: thumbs) }
        let checking = "Checking \(plural(files.count, "photo"))…"
        report(0, checking)
        // Only the Gemini judge reads the thumbnail files (MEA-9).
        let photos = await analyzeAll(files, in: folder, thumbs: judge == nil ? nil : thumbs) { done in
            report(Double(done) / Double(max(files.count, 1)), checking)
        }
        try Task.checkCancellation()
        judge?.onProgress = { p, groups in report(p, "Asking Gemini about \(plural(groups, "group"))…") }
        let groups = makeGroups(photos, o.settings, judge: judge, thumbs: thumbs)
        try Task.checkCancellation()
        let unreadable = photos.filter { $0.m.error != nil }.count
        print("\(photos.count) photos, \(groups.count) groups, \(judge?.calls ?? 0) agy calls, \(unreadable) unreadable")
        if let dir = o.reportDir {
            do {
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)
                try writeReport(photos, groups, to: dir.appendingPathComponent("report.csv"))
                try writePairs(photos, o.settings, to: dir.appendingPathComponent("pairs.csv"))
            } catch is CancellationError {
                throw CancellationError()  // Stop came before a report file was written
            } catch {
                warn("tripcull: could not write the report: \(error.localizedDescription)")
            }
        }
        var notes = [judge?.problem].compactMap { $0 }
        if unreadable > 0 { notes.append("\(plural(unreadable, "photo")) could not be read and \(unreadable == 1 ? "was" : "were") left alone.") }
        if failed > 0 { notes.append("\(plural(failed, "item")) could not be read.") }
        return (groups, notes.isEmpty ? nil : notes.joined(separator: " "), photos.count)
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Choose"
        panel.message = "Choose the folder with the trip photos."
        if panel.runModal() == .OK, let url = panel.url { open(url) }
    }

    func go(_ step: Int) {
        guard let i = current else { return }
        selection = min(max(i + step, 0), groups.count - 1)
    }

    /// Switches photo `i` of the current group between Keep and Delete. False when the mark stays
    /// as it was: the last Keep photo of a duplicate group (REV-17).
    @discardableResult func toggle(_ i: Int) -> Bool {
        guard let g = current, groups[g].photos.indices.contains(i) else { return false }
        if groups[g].keep[i] && groups[g].duplicates && groups[g].keep.filter({ $0 }).count == 1 {
            hint = "Each group keeps at least one photo. Mark another photo Keep first."
            beep()
            return false
        }
        hint = nil
        groups[g].keep[i].toggle()
        return true
    }

    /// The review keys (REV-18, REV-19), in one place for the whole window, so they work wherever
    /// the focus is. Returns false for a key it leaves alone.
    func handle(_ e: NSEvent) -> Bool {
        guard phase == .review, current != nil, let w = e.window, !(w is NSPanel), w.attachedSheet == nil,
            e.modifierFlags.isDisjoint(with: [.command, .option, .control])
        else { return false }
        switch e.keyCode {
        case 126: go(-1)  // ↑
        case 125: go(1)  // ↓
        case 123: pick(photo - 1)  // ←
        case 124: pick(photo + 1)  // →
        case 36, 76: toggle(photo)  // Return, Enter
        case 49: quickLook(photo)  // Space
        default: return false
        }
        return true
    }

    /// Highlights photo `i` of the current group, kept in range.
    func pick(_ i: Int) {
        guard let g = current else { return }
        photo = min(max(i, 0), groups[g].photos.count - 1)
    }

    /// A click toggles at once, without waiting to see if a double-click follows.
    func click(_ i: Int) {
        photo = i
        // The second click of a double-click (click count 2) changes nothing here. No NSApp in tests.
        if NSApp?.currentEvent?.clickCount ?? 1 == 1 { lastClick = toggle(i) ? (i, Date()) : nil }
    }

    /// REV-16. The time limit ties the undo to the first click of this double-click.
    func doubleClick(_ i: Int) {
        if let c = lastClick, c.photo == i, Date().timeIntervalSince(c.time) <= NSEvent.doubleClickInterval { toggle(i) }
        lastClick = nil
        hint = nil
        quickLook(i)
    }

    func showInFinder(_ i: Int) {
        guard let g = current, let folder else { return }
        NSWorkspace.shared.activateFileViewerSelecting([folder.appendingPathComponent(groups[g].photos[i].file)])
    }

    /// The current group's photos, so Quick Look can move between them with the arrow keys.
    var groupURLs: [URL] {
        guard let g = current, let folder else { return [] }
        return groups[g].photos.map { folder.appendingPathComponent($0.file) }
    }

    func quickLook(_ i: Int) {
        guard let g = current, let folder else { return }
        if groups[g].photos.indices.contains(i) { preview = folder.appendingPathComponent(groups[g].photos[i].file) }
    }

    /// Cache key: two folders (two phones) can both hold an IMG_1234.HEIC, so the key is the full
    /// path plus the file's identity.
    func key(_ m: Metrics, _ side: Int) -> String {
        "\(side)/\(folder?.path ?? "")/\(m.file)/\(m.id.map { "\($0.inode)-\($0.modified)" } ?? "")"
    }

    func url(_ m: Metrics) -> URL? { folder?.appendingPathComponent(m.file) }

    func cached(_ key: String) -> NSImage? { cache.object(forKey: key as NSString) }

    /// The photo upright (EXIF orientation applied) with its long side at most `side` pixels.
    /// It runs off the main thread, so the caller reads `url` and `key` from the model first: the
    /// folder can change while the photo loads.
    func load(_ url: URL, _ key: String, _ side: Int) -> NSImage? {
        if let i = cached(key) { return i }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: side > 400,  // embedded thumbnails are fine for the sidebar
            kCGImageSourceCreateThumbnailFromImageIfAbsent: true,
            kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: side,
        ]
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
            let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
        else { return nil }
        let img = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        cache.setObject(img, forKey: key as NSString)
        return img
    }

    /// TRS-5: the photo is still the file that tripcull checked.
    private func unchanged(_ m: Metrics, _ folder: URL) -> Bool {
        let url = folder.appendingPathComponent(m.file)
        guard insideFolder(m.file, folder), m.id != nil, identity(url) == m.id,
            let src = CGImageSourceCreateWithURL(url as CFURL, nil)
        else { return false }
        return isPhoto(src)
    }

    /// TRS-3: the folder path still holds the folder that was opened.
    private func sameFolder(_ folder: URL) -> Bool {
        // attributesOfItem reports a symlink itself, so a folder replaced by a link fails the type check.
        guard (try? fm.attributesOfItem(atPath: folder.path))?[.type] as? FileAttributeType == .typeDirectory,
            let now = identity(folder), let then = folderID
        else { return false }
        return now.device == then.device && now.inode == then.inode
    }

    /// Moves every Delete photo to the Trash (TRS-2 to TRS-6). Every check runs again before each
    /// move, because the folder and the files can change while the moves run. `move` is the Trash
    /// call; tests pass a fake, so they never touch the real Trash.
    func trash(move: (URL) throws -> Void = { try fm.trashItem(at: $0, resultingItemURL: nil) }) {
        guard let folder else { return }
        var r = TrashResult()
        for g in groups {
            for m in g.marked {
                if r.stopped == nil, !sameFolder(folder) {
                    r.stopped = "tripcull stopped: the folder \(folder.lastPathComponent) changed after tripcull checked it."
                }
                if r.stopped != nil {
                    r.skipped.append("\(m.file): the folder changed")
                } else if g.duplicates, !g.photos.indices.contains(where: { g.keep[$0] && unchanged(g.photos[$0], folder) }) {
                    r.skipped.append("\(m.file): the photo to keep from its group is gone or changed")
                } else if !unchanged(m, folder) {
                    r.skipped.append("\(m.file): changed or moved after tripcull checked it")
                } else {
                    do {
                        try move(folder.appendingPathComponent(m.file))
                        r.moved += 1
                    } catch {
                        r.skipped.append("\(m.file): \(error.localizedDescription)")
                    }
                }
            }
        }
        print((["moved \(r.moved) photos to the Trash"] + [r.stopped].compactMap { $0 } + r.skipped.map { "skipped \($0)" }).joined(separator: "\n"))
        result = r
        phase = .done
    }
}

/// The path checks of TRS-5, so tripcull never touches anything outside the folder.
func insideFolder(_ rel: String, _ folder: URL) -> Bool {
    // Split the bytes, not the Characters: "/" and a following combining mark are one Character.
    let parts = rel.utf8.split(separator: UInt8(ascii: "/"), omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) }
    guard !parts.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }) else { return false }
    var url = folder
    for (i, part) in parts.enumerated() {
        url.appendPathComponent(part)
        // attributesOfItem does not follow a final symlink, so it reports the link itself.
        let type = (try? fm.attributesOfItem(atPath: url.path))?[.type] as? FileAttributeType
        guard type == (i == parts.count - 1 ? .typeRegular : .typeDirectory) else { return false }
    }
    return true
}

func plural(_ n: Int, _ word: String) -> String { "\(n) \(word)\(n == 1 ? "" : "s")" }

/// Prints one line to stderr.
func warn(_ line: String) { FileHandle.standardError.write(Data((line + "\n").utf8)) }
