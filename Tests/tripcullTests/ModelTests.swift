import Foundation
import Testing
@testable import tripcull

/// A model in review with the given groups. Its folder is not on the disk: these tests read no file.
struct Review {
    static let folder = URL(fileURLWithPath: "/tripcull-tests-no-folder")
    let model = AppModel(Options())

    init(_ groups: [ReviewGroup]) {
        model.folder = Review.folder
        model.groups = groups
        model.phase = .review
    }
}

func group(_ files: [String], duplicates: Bool = true) -> ReviewGroup {
    ReviewGroup(
        photos: files.map { Metrics(file: $0) }, suggestKeep: files.map { _ in true }, reasons: files.map { _ in "" },
        duplicates: duplicates, judge: "local")
}

@Test("REV-17 toggle and click mark every photo of a duplicate group Delete, and the photo of a single-photo group", arguments: ["toggle", "click"])
func markEveryPhotoDelete(_ action: String) {
    let r = Review([group(["a", "b"]), group(["c"], duplicates: false)])
    let mark = action == "toggle" ? r.model.toggle : r.model.click
    mark(0)
    mark(1)  // the last Keep photo
    #expect(r.model.groups[0].keep == [false, false])
    r.model.go(1)
    mark(0)
    #expect(r.model.groups[1].keep == [false])
}

@Test("REV-18 the group and the highlight stop at the first and the last")
func moveStops() {
    let r = Review([group(["a", "b"]), group(["c", "d", "e"])])
    r.model.go(-1)
    #expect(r.model.selection == 0)
    r.model.go(1)
    r.model.go(1)
    #expect(r.model.selection == 1)
    r.model.pick(9)
    #expect(r.model.photo == 2)
    r.model.pick(-1)
    #expect(r.model.photo == 0)
}

@Test("REV-16 a double-click undoes its first click, so the mark stays as it was")
func doubleClickUndoes() {
    let r = Review([group(["a", "b"])])
    r.model.click(0)
    #expect(r.model.groups[0].keep == [false, true])
    r.model.doubleClick(0)
    #expect(r.model.groups[0].keep == [true, true])
    #expect(r.model.preview == Review.folder.appendingPathComponent("a"))  // Quick Look opens on the photo
    r.model.click(0)  // now Delete
    r.model.click(0)  // the first click of a double-click: Keep
    r.model.doubleClick(0)
    #expect(r.model.groups[0].keep == [false, true])
}

@Test("REV-16 a double-click without a first click never switches a mark")
func doubleClickAlone() {
    let r = Review([group(["a", "b"])])
    r.model.doubleClick(0)
    #expect(r.model.groups[0].keep == [true, true])
    r.model.click(1)  // a click on another photo does not count either
    #expect(r.model.photo == 1)  // but it moves the highlight
    r.model.doubleClick(0)
    #expect(r.model.groups[0].keep == [true, false])
}

@Test("REV-16 a double-click in another group never uses the click from the group before")
func doubleClickOtherGroup() {
    let r = Review([group(["a", "b"]), group(["c", "d"])])
    r.model.click(0)  // a: Delete
    r.model.go(1)
    r.model.doubleClick(0)  // macOS can count a click here as the second click, so no first click comes
    #expect(r.model.groups.map(\.keep) == [[false, true], [true, true]])
}

@MainActor
@Test("REV-6 REV-8 REV-16 Open and Stop each clear the groups, the notice, Quick Look, the Trash alert and the last click", arguments: ["open", "stop"])
func openAndStopClear(_ action: String) throws {
    let dir = try tempFolder()
    defer { try? fm.removeItem(at: dir) }
    var o = Options()
    o.judge = "local"
    let model = AppModel(o)
    model.groups = [group(["a", "b"])]
    model.phase = .review
    model.click(0)  // a click that no later double-click may use
    model.notice = "notice"
    model.preview = dir
    model.confirming = true
    model.result = TrashResult(moved: 1)
    if action == "open" {
        model.open(dir)
        #expect(model.phase == .working && model.folder?.path == dir.path && model.status == "Looking for photos…")
    } else {
        model.stop()
        #expect(model.phase == .welcome && model.folder == nil)
    }
    #expect(model.groups.isEmpty && model.notice == nil && model.preview == nil)
    #expect(!model.confirming && model.result == nil)
    model.groups = [group(["a", "b"])]
    model.doubleClick(0)
    #expect(model.groups[0].keep == [true, true])
    model.stop()  // ends the scan that Open started
    #expect(model.phase == .welcome && model.folder == nil && model.groups.isEmpty)
}

@MainActor
@Test("SEL-6 Open resolves the symbolic links in the folder path")
func openResolvesLinks() throws {
    let dir = try tempFolder()
    defer { try? fm.removeItem(at: dir) }
    try fm.createDirectory(at: dir.appendingPathComponent("real"), withIntermediateDirectories: true)
    try fm.createSymbolicLink(at: dir.appendingPathComponent("link"), withDestinationURL: dir.appendingPathComponent("real"))
    var o = Options()
    o.judge = "local"
    let model = AppModel(o)
    model.open(dir.appendingPathComponent("link"))
    #expect(model.folder?.path == dir.appendingPathComponent("real").path)
    model.stop()
}

@MainActor
@Test("REV-5 ERR-1 a path that is not a folder, or a web link, gives an error, but not while a scan runs")
func openNotAFolder() throws {
    let dir = try tempFolder()
    defer { try? fm.removeItem(at: dir) }
    try touch("a.jpg", in: dir)
    let model = AppModel(Options())
    model.open(dir.appendingPathComponent("a.jpg"))
    #expect(model.error == "“a.jpg” is not a folder. Choose the folder that holds the trip photos.")
    #expect(model.phase == .welcome && model.folder == nil)
    model.error = nil
    var web = URLComponents(string: "https://example.com")!
    web.path = dir.path  // a web link whose path is a real local folder
    model.open(try #require(web.url))
    #expect(model.error != nil && model.folder == nil && model.phase == .welcome)
    model.error = nil
    model.phase = .working
    model.open(dir.appendingPathComponent("a.jpg"))
    #expect(model.error == nil)
}

@Test("TRS-5 a path is inside the folder only as a plain relative path to a regular file, through real folders")
func insideFolderPaths() throws {
    let dir = try tempFolder()
    defer {
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.appendingPathComponent("locked").path)
        try? fm.removeItem(at: dir)
    }
    try touch("a/b.jpg", in: dir)
    try touch("a/\u{301}c.jpg", in: dir)  // the name starts with a combining mark
    try touch("locked/d.jpg", in: dir)
    try fm.createSymbolicLink(at: dir.appendingPathComponent("link"), withDestinationURL: dir.appendingPathComponent("a"))
    try fm.createSymbolicLink(at: dir.appendingPathComponent("a/l.jpg"), withDestinationURL: dir.appendingPathComponent("a/b.jpg"))
    #expect(insideFolder("a/b.jpg", dir))
    #expect(insideFolder("a/\u{301}c.jpg", dir))  // "/" and the mark are one Character, but two path parts
    #expect(insideFolder("locked/d.jpg", dir))
    let bad = [
        "", "/a/b.jpg", "/\u{301}c.jpg", "a//b.jpg", "./a/b.jpg", "a/./b.jpg", "a/../a/b.jpg", "../a/b.jpg", "a/b.jpg/",
        "link/b.jpg", "a/l.jpg",  // a symlink as a folder part, and as the file
        "a", "a/b.jpg/c", "a/none.jpg", "none/b.jpg",  // a folder as the file, a file as a folder part, missing parts
    ]
    for path in bad { #expect(!insideFolder(path, dir), "\(path)") }
    try fm.setAttributes([.posixPermissions: 0o000], ofItemAtPath: dir.appendingPathComponent("locked").path)
    #expect(!insideFolder("locked/d.jpg", dir))  // a part that cannot be read
}

@Test("TRS-1 the alert text counts the duplicate groups with every photo marked Delete, and no single-photo group")
func trashTextCountsGroups() {
    let r = Review([group(["a", "b"]), group(["c", "d"]), group(["e"], duplicates: false)])
    let putBack = "You can put them back from the Trash in Finder."
    r.model.groups[0].keep = [false, true]
    r.model.groups[2].keep = [false]  // every photo of a single-photo group
    #expect(r.model.trashText == putBack)
    r.model.groups[0].keep = [false, false]
    #expect(r.model.trashText == "This moves every photo of 1 group.\n" + putBack)
    r.model.groups[1].keep = [false, false]
    #expect(r.model.trashText == "This moves every photo of 2 groups.\n" + putBack)
}

// MARK: - Trash, with a fake mover

/// A temp folder with JPEG files, a model in review on it, and a mover that only records.
/// No test here calls `trash()` without `move:`, so no test touches the real Trash.
final class TrashCase {
    let dir: URL
    let model = AppModel(Options())
    var moved: [String] = []
    var afterMove: [Int: () throws -> Void] = [:]  // what happens in the folder after move number N

    /// `groups`: for each group, its files; a name that starts with "d" is marked Delete.
    init(_ groups: [[String]], single: [String] = []) throws {
        dir = try tempFolder()
        func make(_ files: [String], duplicates: Bool) -> ReviewGroup {
            var g = ReviewGroup(
                photos: files.map { f in
                    let url = dir.appendingPathComponent(f)
                    #expect(writeTestJPEG(16, 16, to: url))
                    return Metrics(file: f, id: identity(url))
                }, suggestKeep: files.map { _ in true }, reasons: files.map { _ in "" }, duplicates: duplicates, judge: "local")
            g.keep = files.map { !($0.split(separator: "/").last ?? "").hasPrefix("d") }
            return g
        }
        model.folder = dir
        model.groups = groups.map { make($0, duplicates: true) } + single.map { make([$0], duplicates: false) }
        model.phase = .review
    }

    deinit { try? fm.removeItem(at: dir) }

    /// Runs the Trash step with the fake mover: it deletes the file, as a move to the Trash takes it away.
    func run() throws -> TrashResult {
        defer { afterMove = [:] }  // these closures hold the case, and would keep `deinit` from running
        model.trash { url in
            try fm.removeItem(at: url)
            self.moved.append(relativePath(url, in: self.dir))
            try self.afterMove[self.moved.count]?()
        }
        #expect(model.phase == .done)
        return try #require(model.result)
    }

    func exists(_ file: String) -> Bool { fm.fileExists(atPath: dir.appendingPathComponent(file).path) }

    /// Puts another folder at the folder's path.
    func replaceFolder() throws {
        try fm.moveItem(at: dir, to: dir.appendingPathExtension("old"))
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        try? fm.removeItem(at: dir.appendingPathExtension("old"))
    }
}

@Test("TRS-2 only the photos marked Delete move; a single-photo group may lose its photo")
func trashMovesMarked() throws {
    let c = try TrashCase([["k1.jpg", "d1.jpg", "d2.jpg"], ["k2.jpg", "k3.jpg"]], single: ["d3.jpg", "k4.jpg"])
    #expect(c.model.toTrash.map(\.file) == ["d1.jpg", "d2.jpg", "d3.jpg"])
    let r = try c.run()
    #expect(c.moved == ["d1.jpg", "d2.jpg", "d3.jpg"])
    #expect(r.moved == 3 && r.skipped.isEmpty && r.stopped == nil)
    #expect(["k1.jpg", "k2.jpg", "k3.jpg", "k4.jpg"].allSatisfy(c.exists))
}

@Test("TRS-3 when the folder was replaced, or is now a symlink, nothing moves and every marked photo is skipped")
func trashFolderChanged() throws {
    for change in ["replaced", "symlink"] {
        let c = try TrashCase([["k1.jpg", "d1.jpg"]], single: ["d2.jpg"])
        let real = c.dir.appendingPathExtension("real")
        defer { try? fm.removeItem(at: real) }  // after the Trash step: the link must lead somewhere while it runs
        if change == "replaced" {
            try c.replaceFolder()
        } else {
            try fm.moveItem(at: c.dir, to: real)
            try fm.createSymbolicLink(at: c.dir, withDestinationURL: real)
            // Through the link, every photo is still the file that tripcull checked.
            #expect(identity(c.dir.appendingPathComponent("d1.jpg")) == c.model.groups[0].photos[1].id)
        }
        let r = try c.run()
        #expect(c.moved.isEmpty && r.moved == 0, "\(change)")
        #expect(r.stopped == "tripcull stopped: the folder \(c.dir.lastPathComponent) changed after tripcull checked it.")
        #expect(r.skipped == ["d1.jpg: the folder changed", "d2.jpg: the folder changed"])
    }
}

@Test("TRS-3 when the folder changes after the first move, tripcull stops and skips only the photos not yet moved")
func trashFolderChangesMidway() throws {
    let c = try TrashCase([["k1.jpg", "d1.jpg", "d2.jpg"]], single: ["d3.jpg"])
    c.afterMove[1] = { try c.replaceFolder() }
    let r = try c.run()
    #expect(c.moved == ["d1.jpg"] && r.moved == 1)
    #expect(r.stopped != nil)
    #expect(r.skipped == ["d2.jpg: the folder changed", "d3.jpg: the folder changed"])
}

@Test("TRS-4 when the last Keep photo of a group changes after the first move, the group's other photos stay")
func trashKeeperChangesMidway() throws {
    let c = try TrashCase([["k1.jpg", "d1.jpg", "d2.jpg"], ["k2.jpg", "d3.jpg"]])
    c.afterMove[1] = { try touch("k1.jpg", in: c.dir, "no longer the photo that tripcull checked") }
    let r = try c.run()
    #expect(c.moved == ["d1.jpg", "d3.jpg"] && r.moved == 2)  // the next group still moves
    #expect(r.skipped == ["d2.jpg: the photo to keep from its group is gone or changed"])
    #expect(r.stopped == nil && c.exists("d2.jpg"))
}

@Test("TRS-4 one unchanged Keep photo is enough; a group whose Keep photos are all gone moves nothing")
func trashKeeperGone() throws {
    let c = try TrashCase([["k1.jpg", "k2.jpg", "d1.jpg"], ["k3.jpg", "d2.jpg"]])
    try fm.removeItem(at: c.dir.appendingPathComponent("k1.jpg"))
    try fm.removeItem(at: c.dir.appendingPathComponent("k3.jpg"))
    let r = try c.run()
    #expect(c.moved == ["d1.jpg"])
    #expect(r.skipped == ["d2.jpg: the photo to keep from its group is gone or changed"])
}

@Test("TRS-4 a group with every photo marked Delete moves all its photos, while a group whose Keep photo is gone moves none")
func trashEveryPhotoOfGroup() throws {
    let c = try TrashCase([["d1.jpg", "d2.jpg"], ["k1.jpg", "d3.jpg"]])
    try fm.removeItem(at: c.dir.appendingPathComponent("k1.jpg"))
    let r = try c.run()
    #expect(c.moved == ["d1.jpg", "d2.jpg"] && r.moved == 2)
    #expect(r.skipped == ["d3.jpg: the photo to keep from its group is gone or changed"])
    #expect(r.stopped == nil && c.exists("d3.jpg"))
}

@Test("TRS-4 TRS-5 in a group with every photo marked Delete, a changed photo is skipped, and the others still move")
func trashEveryPhotoButChanged() throws {
    let c = try TrashCase([["d1.jpg", "d2.jpg", "d3.jpg"]])
    #expect(writeTestJPEG(32, 32, to: c.dir.appendingPathComponent("d2.jpg")))  // another photo at the same path
    let r = try c.run()
    #expect(c.moved == ["d1.jpg", "d3.jpg"] && r.moved == 2)
    #expect(r.skipped == ["d2.jpg: changed or moved after tripcull checked it"])
    #expect(c.exists("d2.jpg"))
}

@Test("TRS-4 TRS-5 a file that is no longer a photo is skipped, and does not count as the Keep photo of its group")
func trashNotAPhoto() throws {
    let c = try TrashCase([["k1.jpg", "d1.jpg", "d2.jpg"], ["k2.jpg", "d3.jpg"]])
    // Text files whose identity tripcull holds: only the photo check of TRS-5 can tell them apart.
    for (g, i, file) in [(0, 1, "d1.jpg"), (1, 0, "k2.jpg")] {
        try touch(file, in: c.dir, "not a photo")
        c.model.groups[g].photos[i].id = identity(c.dir.appendingPathComponent(file))
    }
    let r = try c.run()
    #expect(c.moved == ["d2.jpg"])
    #expect(r.skipped == ["d1.jpg: changed or moved after tripcull checked it", "d3.jpg: the photo to keep from its group is gone or changed"])
}

@Test("TRS-5 a photo that changed, or that is gone, is skipped")
func trashChangedPhoto() throws {
    let c = try TrashCase([["k1.jpg", "d1.jpg", "d2.jpg", "d3.jpg"]])
    #expect(writeTestJPEG(32, 32, to: c.dir.appendingPathComponent("d1.jpg")))  // another photo at the same path
    try fm.removeItem(at: c.dir.appendingPathComponent("d2.jpg"))
    let r = try c.run()
    #expect(c.moved == ["d3.jpg"])
    #expect(r.skipped == ["d1.jpg: changed or moved after tripcull checked it", "d2.jpg: changed or moved after tripcull checked it"])
    #expect(c.exists("d1.jpg"))
}

@Test("TRS-5 a photo whose folder part became a symlink is skipped, also when the link leads to the same file")
func trashSymlinkPart() throws {
    let c = try TrashCase([["k1.jpg", "sub/d1.jpg", "d2.jpg"]])
    let real = c.dir.appendingPathComponent("real")
    try fm.moveItem(at: c.dir.appendingPathComponent("sub"), to: real)
    try fm.createSymbolicLink(at: c.dir.appendingPathComponent("sub"), withDestinationURL: real)
    #expect(identity(c.dir.appendingPathComponent("sub/d1.jpg")) == c.model.groups[0].photos[1].id)  // the same file
    let r = try c.run()
    #expect(c.moved == ["d2.jpg"])
    #expect(r.skipped == ["sub/d1.jpg: changed or moved after tripcull checked it"])
    #expect(c.exists("real/d1.jpg"))
}

@Test("TRS-6 a move that fails is skipped with the system's text, and the next photos still move")
func trashMoveFails() throws {
    let c = try TrashCase([["k1.jpg", "d1.jpg", "d2.jpg"]])
    c.model.trash { url in
        if url.lastPathComponent == "d1.jpg" { throw CocoaError(.fileWriteNoPermission) }
        c.moved.append(url.lastPathComponent)
    }
    let r = try #require(c.model.result)
    #expect(c.moved == ["d2.jpg"] && r.moved == 1)
    #expect(r.skipped == ["d1.jpg: \(CocoaError(.fileWriteNoPermission).localizedDescription)"])
}

// MARK: - The scan work

private func localOptions(report: URL? = nil) -> Options {
    var o = Options()
    o.judge = "local"
    o.reportDir = report
    return o
}

@Test("SEL-7 ERR-4 work fails for a folder that cannot be listed")
func workUnreadableFolder() async throws {
    await #expect(throws: UnreadableFolder.self) {
        _ = try await AppModel.work(URL(fileURLWithPath: "/nonexistent-\(UUID())"), localOptions(), nil) { _, _ in }
    }
}

@Test("ERR-3 RPT-1 REV-7 work counts unreadable photos and items in the notice, and writes the report files")
func workNoticeAndReport() async throws {
    let dir = try tempFolder()
    defer {
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.appendingPathComponent("trip/locked").path)
        try? fm.removeItem(at: dir)
    }
    try touch("trip/broken.jpg", in: dir, "not an image")
    try touch("trip/locked/x.jpg", in: dir)
    try fm.setAttributes([.posixPermissions: 0o000], ofItemAtPath: dir.appendingPathComponent("trip/locked").path)
    let texts = Texts()
    let done = try await AppModel.work(dir.appendingPathComponent("trip"), localOptions(report: dir.appendingPathComponent("out/report")), nil) { _, s in texts.add(s) }
    #expect(done.photos == 1 && done.groups.isEmpty)
    #expect(done.notice == "1 photo could not be read and was left alone. 1 item could not be read.")
    #expect(texts.values.allSatisfy { $0 == "Checking 1 photo…" } && !texts.values.isEmpty)
    let report = try String(contentsOf: dir.appendingPathComponent("out/report/report.csv"), encoding: .utf8)
    #expect(report.hasSuffix("\"broken.jpg\",\"\",\"0.000\",\"false\",\"\",\"0.000\",\"0.000\",\"\",\"\",\"cannot open\"\n")
        || report.contains("\"broken.jpg\",\"\",\"0.000\",\"false\",\"\",\"0.000\",\"0.000\",\"\",\"\",\"not a HEIC or JPEG photo\""))
    #expect(fm.fileExists(atPath: dir.appendingPathComponent("out/report/pairs.csv").path))
}

@Test("REV-8 RPT-1 a scan that is stopped while it checks the photos checks no more photos and writes no report")
func workStopped() async throws {
    let dir = try tempFolder()
    defer { try? fm.removeItem(at: dir) }
    for name in ["a", "b", "c"] { try touch("trip/\(name).jpg", in: dir, "not an image") }
    let texts = Texts()
    let scan = Task {
        try await AppModel.work(dir.appendingPathComponent("trip"), localOptions(report: dir.appendingPathComponent("report")), nil) { _, s in
            texts.add(s)
            withUnsafeCurrentTask { $0?.cancel() }  // Stop, at the first progress report
        }
    }
    await #expect(throws: CancellationError.self) { _ = try await scan.value }
    #expect(texts.values == ["Checking 3 photos…"])  // no photo was checked after Stop
    #expect(!fm.fileExists(atPath: dir.appendingPathComponent("report").path))
}

@Test("REV-13 load gives the photo by its URL and key, and nil for a file that is not an image")
func loadPhoto() throws {
    let dir = try tempFolder()
    defer { try? fm.removeItem(at: dir) }
    #expect(writeTestJPEG(400, 200, to: dir.appendingPathComponent("a.jpg")))
    try touch("b.jpg", in: dir, "not an image")
    let model = AppModel(Options())
    model.folder = dir
    let a = Metrics(file: "a.jpg", id: identity(dir.appendingPathComponent("a.jpg"))), b = Metrics(file: "b.jpg")
    let urlA = try #require(model.url(a)), urlB = try #require(model.url(b))
    #expect(urlA == dir.appendingPathComponent("a.jpg"))
    #expect(model.cached(model.key(a, 96)) == nil)
    let image = try #require(model.load(urlA, model.key(a, 96), 96))
    #expect(image.size.width == 96 && image.size.height == 48)
    #expect(model.cached(model.key(a, 96)) === image)
    #expect(model.load(urlB, model.key(b, 96), 96) == nil)
    #expect(model.key(a, 96) != model.key(a, 1600) && model.key(a, 96) != model.key(b, 96))
}
