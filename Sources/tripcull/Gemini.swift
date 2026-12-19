import CoreGraphics
import CoreText
import Foundation
import ImageIO

/// Asks Gemini, through the `agy` CLI, which photos of each duplicate group to keep (spec JDG-2 to
/// JDG-19). Each call carries up to 6 groups, one contact sheet per group, since every call costs
/// about 25-30k tokens of fixed overhead. Gemini sees only these sheets.
/// Usual time of one agy call with 5-6 groups: 10-28 s with gemini-4-hydrogen-low (three runs on
/// 252 photos, 2026-12-18; one call took 81 s).
let secondsPerCall = 20.0

final class GeminiJudge: GroupJudge {
    let name = "gemini"
    let model: String
    private(set) var calls = 0  // agy calls that ran to their end, for the summary and the progress bar
    private(set) var problem: String?  // shown to the user when Gemini could not answer every group
    var onProgress: ((_ fraction: Double, _ groups: Int) -> Void)?
    private let lock = NSLock()
    private var agy: URL?
    private var path = ""
    private var cancelled = false
    private var unknownModel = false  // every other call would fail the same way (JDG-18)
    private var running: Set<Process> = []

    /// Tests pass a fake `agy`; else `judge` looks for the real one (JDG-3).
    init(model: String, agy: URL? = nil) { (self.model, self.agy) = (model, agy) }

    /// Ends running calls and starts no new ones.
    func cancel() {
        lock.lock()
        cancelled = true
        running.forEach { $0.terminate() }
        lock.unlock()
    }

    /// True when no new call may start: after Stop, or after agy did not know the model.
    private var halted: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled || unknownModel
    }

    /// An app opened from Finder gets a minimal PATH, so look for agy in the login shell's PATH and
    /// the usual install places too. That PATH is also passed on to agy.
    private func findAgy() {
        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh")
        shell.arguments = ["-lc", "echo $PATH"]
        // A file, not a pipe: a background job started by the login profile can keep a pipe open forever.
        let outFile = fm.temporaryDirectory.appendingPathComponent("tripcull-path-" + UUID().uuidString)
        defer { try? fm.removeItem(at: outFile) }
        var login = ""
        if fm.createFile(atPath: outFile.path, contents: nil), let out = try? FileHandle(forWritingTo: outFile) {
            shell.standardOutput = out
            shell.standardError = FileHandle.nullDevice
            if (try? shell.run()) != nil {
                DispatchQueue.global().asyncAfter(deadline: .now() + 5) { if shell.isRunning { shell.terminate() } }
                shell.waitUntilExit()
                login = (try? String(contentsOf: outFile, encoding: .utf8)) ?? ""
            }
            try? out.close()
        }
        let home = fm.homeDirectoryForCurrentUser.path
        let loginPath = login.split(separator: "\n").last.map(String.init) ?? ""  // the shell may print other lines first
        let dirs = (loginPath + ":" + (ProcessInfo.processInfo.environment["PATH"] ?? ""))
            .split(separator: ":").map(String.init).filter { $0.hasPrefix("/") }  // a relative entry would run a file from the current folder
            + [home + "/.local/bin", "/opt/homebrew/bin", "/usr/local/bin"]
        path = dirs.joined(separator: ":")
        agy = firstAgy(in: dirs)
    }

    func judge(_ groups: [[Photo]], thumbs: URL) -> [Verdict?] {
        if groups.isEmpty || halted { return groups.map { _ in nil } }
        if agy == nil { findAgy() }
        guard agy != nil else {
            problem = "Gemini isn’t available, so tripcull made its own picks. Check them before you move anything to the Trash."
            return groups.map { _ in nil }
        }
        let batches = stride(from: 0, to: groups.count, by: 6).map { $0..<min($0 + 6, groups.count) }
        var verdicts = [Verdict?](repeating: nil, count: groups.count)
        let slots = DispatchSemaphore(value: 4)  // agy handled 4 parallel calls in tests
        // Calls run in parallel and end close together, so counting finished calls barely moves the
        // bar. It also fills with time instead: about 82% after the usual wait, never past 95%.
        let start = Date()
        let wait = Double((batches.count + 3) / 4) * secondsPerCall
        var shown = 0.0
        let ticker = DispatchSource.makeTimerSource(queue: .global())
        ticker.schedule(deadline: .now(), repeating: 0.25)
        ticker.setEventHandler { [self] in
            lock.lock()
            let done = Double(calls) / Double(batches.count)
            lock.unlock()
            shown = max(shown, done, 0.95 * (1 - exp(-2 * Date().timeIntervalSince(start) / wait)))
            onProgress?(shown, groups.count)
        }
        ticker.resume()
        defer { ticker.cancel() }
        DispatchQueue.concurrentPerform(iterations: batches.count) { b in
            slots.wait()
            defer { slots.signal() }
            let r = batches[b]
            let start = Date()
            guard let reply = ask(Array(groups[r]), thumbs) else { return }
            print("agy call: \(r.count) groups, \(Int(Date().timeIntervalSince(start))) s, \(reply.verdicts.count) answered")
            lock.lock()
            calls += 1
            for (i, v) in reply.verdicts { verdicts[r.lowerBound + i] = v }
            lock.unlock()
        }
        let got = verdicts.compactMap { $0 }.count
        if unknownModel {
            problem = "Gemini model \(model) is not available. Run `agy models` to see the models, then use --model ID."
        } else if got == 0 {
            problem = "Gemini didn’t answer, so tripcull made its own picks. Check them before you move anything to the Trash."
        } else if got < groups.count {
            problem = "Gemini answered \(got) of \(groups.count) groups. tripcull made its own picks for the rest."
        }
        return verdicts
    }

    /// Runs one agy call for a batch and returns its reply. nil when there is no reply to use: no
    /// new call may start, a contact sheet failed (JDG-7), agy did not start, or Stop ended the call.
    private func ask(_ groups: [[Photo]], _ thumbs: URL) -> Reply? {
        let dir = fm.temporaryDirectory.appendingPathComponent("tripcull-" + UUID().uuidString)
        defer { try? fm.removeItem(at: dir) }
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        var lines: [String] = []
        for (g, group) in groups.enumerated() {
            let sheet = dir.appendingPathComponent("G\(g + 1).jpg")
            guard !halted, writeSheetImage(group.map { thumbURL($0.m.file, thumbs) }, to: sheet) else { return nil }
            lines.append("G\(g + 1): \(sheet.path), photos 1 to \(group.count)")
        }
        let prompt = """
            Photos from a family trip. Each image below is one group of photos that look alike, and \
            each photo has a big yellow number. Look closely at \
            every face. Keep only the one best photo if the photos show the same moment: the same \
            expressions, eyes, gaze and pose for every person. If any person's expression, eyes, gaze \
            or pose differs, keep every photo, because each one is a different moment. Closed eyes \
            while laughing, tasting or making a face are an expression, not a flaw. A different crop, \
            zoom or orientation of the same expressions is not a different moment. Photos without \
            people: keep the one best photo. Judge sharpness, open eyes, expressions, framing and exposure. \
            For each group return: group (its G number), keep (photo numbers, best first), reject \
            (photo numbers), reasons (for every photo, one item with photo, its number, and reason, a \
            short text). View every image:
            \(lines.joined(separator: "\n"))
            """
        // `reasons` is a list of items with required fields. As an object keyed by photo number, it
        // came back empty from most calls (2026-12-18).
        let reason = #"{"type":"object","properties":{"photo":{"type":"integer"},"reason":{"type":"string"}},"required":["photo","reason"]}"#
        let item = #"{"type":"object","properties":{"group":{"type":"integer"},"keep":{"type":"array","items":{"type":"integer"}},"reject":{"type":"array","items":{"type":"integer"}},"reasons":{"type":"array","items":"# + reason + #"}},"required":["group","keep","reject","reasons"]}"#
        let schema = #"{"type":"object","properties":{"groups":{"type":"array","items":"# + item + #"}},"required":["groups"]}"#
        let p = Process()
        p.executableURL = agy
        p.currentDirectoryURL = dir  // agy's workspace is its working folder; keep it to the contact sheets
        // Only these, so that API keys and tokens in the shell's environment do not reach agy (JDG-9).
        let keep = ["HOME", "USER", "LOGNAME", "SHELL", "TMPDIR", "LANG"]
        p.environment = ProcessInfo.processInfo.environment.filter { keep.contains($0.key) }.merging(["PATH": path]) { _, new in new }
        p.arguments = [
            "--print", prompt, "--model", model, "--output-format", "json", "--json-schema", schema,
            "--print-timeout", "120s", "--sandbox", "--disable-slash-commands",
        ]
        // Output goes to files, not pipes, so a hung or chatty child cannot block us.
        let outFile = dir.appendingPathComponent("reply.json"), errFile = dir.appendingPathComponent("stderr.txt")
        guard fm.createFile(atPath: outFile.path, contents: nil), let out = try? FileHandle(forWritingTo: outFile),
            fm.createFile(atPath: errFile.path, contents: nil), let err = try? FileHandle(forWritingTo: errFile)
        else { return nil }
        p.standardOutput = out
        p.standardError = err
        lock.lock()
        defer { lock.lock(); running.remove(p); lock.unlock() }
        guard !cancelled, !unknownModel, (try? p.run()) != nil else { lock.unlock(); return nil }
        running.insert(p)
        lock.unlock()
        // Our own deadline, in case agy's --print-timeout does not fire: stop it, then kill it.
        DispatchQueue.global().asyncAfter(deadline: .now() + 180) { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 190) { if p.isRunning { kill(p.processIdentifier, SIGKILL) } }
        p.waitUntilExit()
        try? out.close()
        try? err.close()
        lock.lock()
        let stopped = cancelled
        lock.unlock()
        if stopped { return nil }
        // agy also writes a reply when it fails, and the reply says why (JDG-11, JDG-18).
        let size = (try? fm.attributesOfItem(atPath: outFile.path))?[.size] as? Int ?? .max
        let reply = parseReply(size < 1_000_000 ? (try? Data(contentsOf: outFile)) ?? Data() : Data(), groupSizes: groups.map(\.count))
        // JDG-18: stop new calls at once, before the log lines and the cleanup. Only agy's own answer
        // to an unknown model counts (exit status 1), so a timeout (exit status 3) never stops the others.
        if p.terminationStatus == 1, reply.unknownModel { lock.withLock { unknownModel = true } }
        if p.terminationStatus != 0 || reply.status != "SUCCESS" {
            warn("agy failed: exit \(p.terminationStatus), status \(reply.status ?? "none"), finished_reason \(reply.finishedReason ?? "none")\n\(tail(errFile))")
        }
        return reply
    }
}

/// The first `agy` in `dirs` that can run (JDG-3). `isExecutableFile` alone is also true for a
/// folder named agy, and then the launch fails without a look at the later folders.
func firstAgy(in dirs: [String]) -> URL? {
    dirs.lazy.map { URL(fileURLWithPath: $0).appendingPathComponent("agy") }.first {
        (try? $0.resolvingSymlinksInPath().resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true
            && fm.isExecutableFile(atPath: $0.path)
    }
}

/// What one agy reply holds: the verdicts that pass JDG-12, by group position in the batch, and
/// agy's own account of the call.
struct Reply {
    var verdicts: [Int: Verdict] = [:]
    var status: String?
    var error: String?
    var finishedReason: String?

    /// agy 1.6.0 answers an unknown `--model` with this status and error text (checked 2026-12-18).
    var unknownModel: Bool { status == "ERROR" && error?.hasPrefix("invalid model selection") == true }
}

/// Reads agy's JSON reply for a batch whose groups have `groupSizes` photos (JDG-11 to JDG-13).
/// Each group is checked on its own, so one bad group leaves the others their verdicts.
func parseReply(_ data: Data, groupSizes: [Int]) -> Reply {
    let top = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    var reply = Reply(status: top["status"] as? String, error: top["error"] as? String, finishedReason: top["finished_reason"] as? String)
    let items = ((top["structured_output"] as? [String: Any])?["groups"] as? [Any] ?? []).compactMap { $0 as? [String: Any] }
    var uses: [Int: Int] = [:]  // how many items name each group, counted once for the whole reply
    for item in items { if let g = whole(item["group"]) { uses[g, default: 0] += 1 } }
    for item in items {
        // The range check comes before `g - 1`: a reply can hold Int.min.
        guard let g = whole(item["group"]), g >= 1, g <= groupSizes.count, uses[g] == 1,
            let keep = wholes(item["keep"]), let reject = wholes(item["reject"])
        else { continue }
        let photos = Array(stride(from: 1, through: groupSizes[g - 1], by: 1))
        // Every photo once, and one keeper or all: Gemini is asked for nothing else.
        guard (keep + reject).sorted() == photos, keep.count == 1 || keep.count == photos.count else { continue }
        var reasons: [Int: String] = [:]
        for case let r as [String: Any] in item["reasons"] as? [Any] ?? [] {
            if let photo = whole(r["photo"]), let text = r["reason"] as? String, !text.isEmpty, reasons[photo] == nil { reasons[photo] = text }
        }
        reply.verdicts[g - 1] = Verdict(
            keep: photos.map(keep.contains),
            reasons: photos.map { reasons[$0] ?? (keep.contains($0) ? "Gemini: keep" : "Gemini: delete") })
    }
    return reply
}

/// A JSON whole number. JSONSerialization gives `true` as a number too, and Swift would read it as 1.
private func whole(_ value: Any?) -> Int? {
    guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() else { return nil }
    return n as? Int
}

/// A JSON list of whole numbers only.
private func wholes(_ value: Any?) -> [Int]? {
    guard let list = value as? [Any] else { return nil }
    let numbers = list.compactMap(whole)
    return numbers.count == list.count ? numbers : nil
}

/// The last 4 KB of a text file, for the console.
func tail(_ url: URL) -> String {
    guard let h = try? FileHandle(forReadingFrom: url), let size = try? h.seekToEnd() else { return "" }
    defer { try? h.close() }
    try? h.seek(toOffset: size > 4096 ? size - 4096 : 0)
    return String(decoding: (try? h.readToEnd()) ?? Data(), as: UTF8.self)
}

/// The contact sheet of JDG-6. Each number is yellow on black, top left.
/// The thumbnails already have EXIF orientation applied, so Gemini sees photos upright.
func writeSheetImage(_ files: [URL], to url: URL) -> Bool {
    let images = files.compactMap { f in CGImageSourceCreateWithURL(f as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) } }
    guard images.count == files.count else { return false }
    let cell = 512, cols = min(images.count, 3), rows = (images.count + cols - 1) / cols
    guard let ctx = CGContext(
        data: nil, width: cols * cell, height: rows * cell, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { return false }
    ctx.setFillColor(CGColor(gray: 1, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: cols * cell, height: rows * cell))
    let font = CTFontCreateWithName("Helvetica-Bold" as CFString, 80, nil)
    for (i, img) in images.enumerated() {
        // CoreGraphics puts y = 0 at the bottom, so row 0 is drawn at the top.
        let x = (i % cols) * cell, y = (rows - 1 - i / cols) * cell
        let s = min(Double(cell - 8) / Double(img.width), Double(cell - 8) / Double(img.height))
        let w = Double(img.width) * s, h = Double(img.height) * s
        ctx.draw(img, in: CGRect(x: Double(x) + (Double(cell) - w) / 2, y: Double(y) + (Double(cell) - h) / 2, width: w, height: h))
        ctx.setFillColor(CGColor(gray: 0, alpha: 1))
        ctx.fill(CGRect(x: x + 4, y: y + cell - 104, width: 100, height: 100))
        let attrs = [kCTFontAttributeName: font, kCTForegroundColorAttributeName: CGColor(red: 1, green: 0.9, blue: 0, alpha: 1)] as CFDictionary
        let line = CTLineCreateWithAttributedString(CFAttributedStringCreate(nil, "\(i + 1)" as CFString, attrs)!)
        ctx.textPosition = CGPoint(x: x + 30, y: y + cell - 80)
        CTLineDraw(line, ctx)
    }
    guard let sheet = ctx.makeImage() else { return false }
    return writeJPEG(sheet, to: url)
}
