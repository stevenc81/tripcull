import Foundation
import Testing
@testable import tripcull

/// A reply as agy 1.6.0 writes it, with the given groups.
private func reply(_ groups: String, status: String = "SUCCESS", finished: String = "completed") -> Data {
    Data(#"{"conversation_id":"c","status":"\#(status)","response":"","structured_output":{"groups":[\#(groups)]},"finished_reason":"\#(finished)"}"#.utf8)
}

private func verdicts(_ groups: String, sizes: [Int]) -> [Int: [Bool]] {
    parseReply(reply(groups), groupSizes: sizes).verdicts.mapValues(\.keep)
}

@Test("JDG-12 JDG-13 a group that keeps exactly one photo is a verdict, with its reasons")
func parseKeepOne() {
    let r = parseReply(reply(#"{"group":1,"keep":[2],"reject":[3,1],"reasons":[{"photo":3,"reason":"eyes closed"},{"photo":1,"reason":"blurry"},{"photo":2,"reason":"best"}]}"#), groupSizes: [3])
    #expect(r.status == "SUCCESS")
    #expect(r.finishedReason == "completed")
    #expect(r.verdicts[0]?.keep == [false, true, false])
    #expect(r.verdicts[0]?.reasons == ["blurry", "best", "eyes closed"])
    #expect(!r.unknownModel)
}

@Test("JDG-12 a group that keeps all photos is a verdict; the order of keep does not matter")
func parseKeepAll() {
    #expect(verdicts(#"{"group":1,"keep":[3,1,2],"reject":[],"reasons":[]}"#, sizes: [3]) == [0: [true, true, true]])
}

@Test("JDG-12 a group that keeps 2 of 3 photos, or none, is not a verdict")
func parseOneOrAll() {
    #expect(verdicts(#"{"group":1,"keep":[1,2],"reject":[3],"reasons":[]}"#, sizes: [3]).isEmpty)
    #expect(verdicts(#"{"group":1,"keep":[],"reject":[1,2,3],"reasons":[]}"#, sizes: [3]).isEmpty)
}

@Test("JDG-12 keep and reject must hold every photo of the group exactly once", arguments: [
    #"{"group":1,"keep":[1],"reject":[2,4],"reasons":[]}"#,  // 4 is out of range
    #"{"group":1,"keep":[0],"reject":[1,2],"reasons":[]}"#,  // 0 is out of range
    #"{"group":1,"keep":[1],"reject":[1,2,3],"reasons":[]}"#,  // 1 is in both lists
    #"{"group":1,"keep":[1],"reject":[2,2],"reasons":[]}"#,  // 2 is there twice, 3 is missing
    #"{"group":1,"keep":[1],"reject":[2],"reasons":[]}"#,  // 3 is missing
])
func parsePartition(_ group: String) {
    #expect(verdicts(group, sizes: [3]).isEmpty)
}

@Test("JDG-12 a group number outside the batch, or in two items, is not a verdict")
func parseGroupNumbers() {
    let ok = #"{"group":2,"keep":[1],"reject":[2],"reasons":[]}"#
    #expect(verdicts(#"{"group":3,"keep":[1],"reject":[2],"reasons":[]},{"group":0,"keep":[1],"reject":[2],"reasons":[]},"# + ok, sizes: [2, 2]) == [1: [true, false]])
    let twice = #"{"group":1,"keep":[1],"reject":[2],"reasons":[]},{"group":1,"keep":[2],"reject":[1],"reasons":[]},"#
    #expect(verdicts(twice + ok, sizes: [2, 2]) == [1: [true, false]])
    for far in ["-9223372036854775808", "9223372036854775807"] {  // Int.min and Int.max
        #expect(verdicts(#"{"group":\#(far),"keep":[1],"reject":[2],"reasons":[]},"# + ok, sizes: [2, 2]) == [1: [true, false]])
    }
}

@Test("JDG-12 a reply with very many items for one group gives no verdict for it, and does not take long", .timeLimit(.minutes(1)))
func parseManyItems() {
    let many = Array(repeating: #"{"group":1}"#, count: 80_000).joined(separator: ",")
    let ok = #"{"group":2,"keep":[1],"reject":[2],"reasons":[]}"#
    #expect(verdicts(many + "," + ok, sizes: [2, 2]) == [1: [true, false]])
}

@Test("JDG-11 an item with wrong types does not remove the verdicts of the other groups", arguments: [
    #"{"group":1,"keep":"1","reject":[2],"reasons":[]}"#, #"{"group":1,"keep":["1"],"reject":[2],"reasons":[]}"#,
    #"{"group":1,"keep":[1.5],"reject":[2],"reasons":[]}"#, #"{"group":"1","keep":[1],"reject":[2],"reasons":[]}"#,
    #"{"group":1,"keep":[1]}"#, #""text""#, "null", "[1]",
])
func parseWrongTypes(_ bad: String) {
    let ok = #"{"group":2,"keep":[2],"reject":[1],"reasons":[]}"#
    #expect(verdicts(bad + "," + ok, sizes: [2, 2]) == [1: [false, true]])
}

@Test("JDG-12 a JSON true or false is not a number: not as the group, and not in keep or reject")
func parseBooleans() {
    let ok = #"{"group":1,"keep":[2],"reject":[1],"reasons":[]}"#
    // Read as 1, `true` would be a second item for group 1, and group 1 would lose its verdict.
    #expect(verdicts(#"{"group":true,"keep":[1],"reject":[2],"reasons":[]},"# + ok, sizes: [2, 2]) == [0: [false, true]])
    #expect(verdicts(#"{"group":2,"keep":[true],"reject":[2],"reasons":[]},"# + ok, sizes: [2, 2]) == [0: [false, true]])
    #expect(verdicts(#"{"group":2,"keep":[2],"reject":[true],"reasons":[]},"# + ok, sizes: [2, 2]) == [0: [false, true]])
}

@Test("JDG-13 a photo without a reason text gets \"Gemini: keep\" or \"Gemini: delete\"", arguments: [
    #""reasons":[{"photo":2,"reason":"best"}]"#,
    #""reasons":[{"photo":1,"reason":7},{"photo":1,"reason":""},{"photo":2,"reason":"best"},{"photo":2,"reason":"second text"}]"#,
    #""reasons":[{"photo":true,"reason":"a boolean"},{"photo":9,"reason":"no such photo"},{"reason":"no photo"},"text",{"photo":2,"reason":"best"}]"#,
])
func parseMissingReasons(_ reasons: String) {
    let r = parseReply(reply(#"{"group":1,"keep":[2],"reject":[1],\#(reasons)}"#), groupSizes: [2])
    #expect(r.verdicts[0]?.reasons == ["Gemini: delete", "best"])
}

@Test("JDG-13 a verdict without a list of reasons still counts", arguments: [#""reasons":{"1":"soft","2":"sharp"}"#, #""reasons":"none""#, #""x":1"#])
func parseNoReasons(_ reasons: String) {
    let r = parseReply(reply(#"{"group":1,"keep":[1,2],"reject":[],\#(reasons)}"#), groupSizes: [2])
    #expect(r.verdicts[0]?.reasons == ["Gemini: keep", "Gemini: keep"])
}

@Test("JDG-11 a reply that agy cut short keeps the groups that pass, and tells its finished_reason")
func parseCutShort() {
    let groups = #"{"group":1,"keep":[1],"reject":[2],"reasons":[]},{"group":2,"keep":[1]}"#
    let r = parseReply(reply(groups, status: "ERROR", finished: "print_timeout"), groupSizes: [2, 2])
    #expect(r.status == "ERROR")
    #expect(r.finishedReason == "print_timeout")
    #expect(r.verdicts.mapValues(\.keep) == [0: [true, false]])
    #expect(!r.unknownModel)
}

/// stdout of `agy --print x --model gemini-0-bad --output-format json ...` with agy 1.6.0 (exit status 1), 2026-12-18.
let unknownModelReply = #"{"conversation_id":"","status":"ERROR","response":"","error":"invalid model selection (--model \"gemini-0-bad\" --effort \"\"): model gemini-0-bad is not recognized as a known model or custom model in settings\nAvailable models:\n  Gemini 4 Neon (High)\n  Gemini 4 Hydrogen (Low)","duration_seconds":0,"num_turns":0,"usage":{"input_tokens":0,"output_tokens":0,"thinking_tokens":0,"cache_read_tokens":0,"total_tokens":0},"finished_reason":"error"}"#

@Test("JDG-18 agy's reply for an unknown model is an error reply, and is told apart from other errors")
func parseUnknownModel() {
    let r = parseReply(Data(unknownModelReply.utf8), groupSizes: [2])
    #expect(r.status == "ERROR")
    #expect(r.finishedReason == "error")
    #expect(r.verdicts.isEmpty)
    #expect(r.unknownModel)
    let quota = parseReply(Data(#"{"status":"ERROR","error":"quota exceeded","finished_reason":"error"}"#.utf8), groupSizes: [2])
    #expect(quota.status == "ERROR" && quota.error == "quota exceeded" && !quota.unknownModel)
    // The same words in another place, or with another status, are not agy's answer to an unknown model.
    for other in [
        #"{"status":"SUCCESS","error":"invalid model selection"}"#, #"{"error":"invalid model selection"}"#,
        #"{"status":"ERROR","error":"tool failed: invalid model selection in a sub-agent"}"#,
    ] {
        #expect(!parseReply(Data(other.utf8), groupSizes: [2]).unknownModel, "\(other)")
    }
}

@Test("JDG-11 a reply that is not JSON, or has no groups, gives no verdict", arguments: ["", "agy crashed", "[]", #"{"status":"SUCCESS"}"#, #"{"status":"SUCCESS","structured_output":{"groups":7}}"#])
func parseNoGroups(_ text: String) {
    #expect(parseReply(Data(text.utf8), groupSizes: [2]).verdicts.isEmpty)
}

@Test("JDG-19 tail gives the last 4 KB of a file, and nothing for a missing file")
func tailOfFile() throws {
    let dir = try tempFolder()
    defer { try? fm.removeItem(at: dir) }
    try touch("short.txt", in: dir, "error: no")
    try touch("long.txt", in: dir, String(repeating: "a", count: 5000) + "end")
    #expect(tail(dir.appendingPathComponent("short.txt")) == "error: no")
    let long = tail(dir.appendingPathComponent("long.txt"))
    #expect(long.count == 4096 && long.hasSuffix("aend"))
    #expect(tail(dir.appendingPathComponent("none.txt")) == "")
}

// MARK: - The judge with a fake agy

/// A folder with a fake `agy` and the thumbnails of `count` groups of 2 photos.
/// The fake records each call (arguments and working folder) in its own file under `calls/`, and its environment under `envs/`.
/// Then it prints `reply` and exits with `status`.
private struct FakeAgy {
    let dir: URL
    let groups: [[Photo]]
    var agy: URL { dir.appendingPathComponent("agy") }
    var thumbs: URL { dir.appendingPathComponent("thumbs") }

    /// With `waits`, the fake prints nothing and runs until something ends it.
    init(groups count: Int, reply: String, status: Int32 = 0, thumbnails: Bool = true, waits: Bool = false) throws {
        dir = try tempFolder()
        groups = (1...count).map { g in ["a", "b"].map { Photo(m: Metrics(file: "IMG_\(g)\($0).jpg")) } }
        try fm.createDirectory(at: dir.appendingPathComponent("calls"), withIntermediateDirectories: true)
        try fm.createDirectory(at: dir.appendingPathComponent("envs"), withIntermediateDirectories: true)
        if thumbnails {
            for p in groups.joined() { #expect(writeJPEG(grayImage(32, 32) { _, _ in 128 }, to: thumbURL(p.m.file, thumbs))) }
        }
        let script = """
            #!/bin/sh
            log="\(dir.path)/calls/$$"
            for a in "$@"; do printf '%s\\n' "$a" >> "$log"; done
            printf 'cwd %s\\n' "$PWD" >> "$log"
            /usr/bin/env > "\(dir.path)/envs/$$"
            \(waits ? "exec /bin/sleep 60" : "")
            printf '%s' '\(reply)'
            printf 'fake agy stderr\\n' >&2
            exit \(status)
            """
        try Data(script.utf8).write(to: agy)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: agy.path)
    }

    /// The recorded environments: one text per call, one `NAME=value` per line.
    var envs: [String] {
        ((try? fm.contentsOfDirectory(at: dir.appendingPathComponent("envs"), includingPropertiesForKeys: nil)) ?? [])
            .compactMap { try? String(contentsOf: $0, encoding: .utf8) }
    }

    /// The recorded calls: one text per call.
    var calls: [String] {
        ((try? fm.contentsOfDirectory(at: dir.appendingPathComponent("calls"), includingPropertiesForKeys: nil)) ?? [])
            .compactMap { try? String(contentsOf: $0, encoding: .utf8) }
    }
}

/// Six groups that each keep photo 1 of 2.
private let sixVerdicts = #"{"status":"SUCCESS","structured_output":{"groups":["#
    + (1...6).map { #"{"group":\#($0),"keep":[1],"reject":[2],"reasons":[{"photo":1,"reason":"sharp"},{"photo":2,"reason":"soft"}]}"# }.joined(separator: ",") + "]}}"

@Test("JDG-9 PRV-2 agy gets only the short environment, with no token from the shell")
func judgeEnvironment() throws {
    setenv("TRIPCULL_TEST_TOKEN", "secret-value", 1)
    defer { unsetenv("TRIPCULL_TEST_TOKEN") }
    let fake = try FakeAgy(groups: 1, reply: sixVerdicts)
    defer { try? fm.removeItem(at: fake.dir) }
    _ = GeminiJudge(model: "m", agy: fake.agy).judge(fake.groups, thumbs: fake.thumbs)
    let env = try #require(fake.envs.first)
    let names = Set(env.split(separator: "\n").compactMap { $0.split(separator: "=", maxSplits: 1).first.map(String.init) })
    #expect(!env.contains("secret-value"))
    #expect(names.contains("PATH") && names.contains("HOME"))
    // /bin/sh adds PWD, SHLVL and _ itself.
    #expect(names.isSubset(of: ["HOME", "USER", "LOGNAME", "SHELL", "TMPDIR", "LANG", "PATH", "PWD", "SHLVL", "_", "OLDPWD"]))
}

@Test("JDG-2 without duplicate groups, the judge makes no call")
func judgeNoGroups() throws {
    let fake = try FakeAgy(groups: 1, reply: sixVerdicts)
    defer { try? fm.removeItem(at: fake.dir) }
    let judge = GeminiJudge(model: "m", agy: fake.agy)
    #expect(judge.judge([], thumbs: fake.thumbs).isEmpty)
    #expect(judge.calls == 0 && judge.problem == nil && fake.calls.isEmpty)
}

@Test("JDG-5 JDG-8 JDG-9 PRV-2 PRV-3 PRV-5 the judge sends batches of up to 6 groups, with the documented arguments and no photo name")
func judgeBatches() throws {
    let fake = try FakeAgy(groups: 7, reply: sixVerdicts)
    defer { try? fm.removeItem(at: fake.dir) }
    let judge = GeminiJudge(model: "some-model", agy: fake.agy)
    let verdicts = judge.judge(fake.groups, thumbs: fake.thumbs)
    #expect(verdicts.map { $0?.keep } == Array(repeating: [true, false], count: 7))
    #expect(verdicts[0]?.reasons == ["sharp", "soft"])
    #expect(judge.calls == 2 && judge.problem == nil)
    let calls = fake.calls.sorted { $0.count > $1.count }
    #expect(calls.count == 2)
    let lines = calls[0].split(separator: "\n").map(String.init)
    let cwd = URL(fileURLWithPath: String(try #require(lines.last?.dropFirst(4))))  // the call folder
    #expect(lines.first == "--print")
    for g in [1, 6] {
        #expect(lines.contains { $0.hasPrefix("G\(g): /") && $0.hasSuffix("/\(cwd.lastPathComponent)/G\(g).jpg, photos 1 to 2") })
    }
    #expect(!lines.contains { $0.hasPrefix("G7") })
    #expect(calls[1].contains("G1: ") && !calls[1].contains("G2: "))
    let schemaAt = try #require(lines.firstIndex(of: "--json-schema"))
    #expect(lines[(schemaAt - 4)..<schemaAt] == ["--model", "some-model", "--output-format", "json"])
    #expect(lines[(schemaAt + 2)...].dropLast() == ["--print-timeout", "120s", "--sandbox", "--disable-slash-commands"])
    let schema = try #require(try JSONSerialization.jsonObject(with: Data(lines[schemaAt + 1].utf8)) as? NSDictionary)
    let reasons = try #require(schema.value(forKeyPath: "properties.groups.items.properties.reasons") as? NSDictionary)
    #expect(reasons["type"] as? String == "array")
    #expect(reasons.value(forKeyPath: "items.required") as? [String] == ["photo", "reason"])
    #expect(!calls[0].contains("IMG_") && !calls[0].contains("two minutes") && !calls[0].contains("--add-dir"))
    #expect(!calls[0].contains(fake.dir.path))  // the prompt and the arguments name no folder but the call folder
    #expect(cwd.lastPathComponent.hasPrefix("tripcull-"))
    #expect(cwd.deletingLastPathComponent().lastPathComponent == fm.temporaryDirectory.lastPathComponent)
    #expect(!fm.fileExists(atPath: cwd.path))  // the call folder is removed after the call
}

@Test("JDG-16 when Gemini answers only some groups, the notice says how many")
func judgePartial() throws {
    let one = #"{"status":"SUCCESS","structured_output":{"groups":[{"group":1,"keep":[1,2],"reject":[],"reasons":[]}]}}"#
    let fake = try FakeAgy(groups: 3, reply: one)
    defer { try? fm.removeItem(at: fake.dir) }
    let judge = GeminiJudge(model: "m", agy: fake.agy)
    #expect(judge.judge(fake.groups, thumbs: fake.thumbs).map { $0 != nil } == [true, false, false])
    #expect(judge.problem == "Gemini answered 1 of 3 groups. tripcull made its own picks for the rest.")
}

@Test("JDG-18 an unknown model stops new calls, and the notice names the model")
func judgeUnknownModel() throws {
    let fake = try FakeAgy(groups: 60, reply: unknownModelReply, status: 1)
    defer { try? fm.removeItem(at: fake.dir) }
    let judge = GeminiJudge(model: "gemini-0-bad", agy: fake.agy)
    #expect(judge.judge(fake.groups, thumbs: fake.thumbs).allSatisfy { $0 == nil })
    #expect(judge.problem == "Gemini model gemini-0-bad is not available. Run `agy models` to see the models, then use --model ID.")
    // 10 batches, 4 at a time: the calls that started before the first reply still run, no others.
    #expect((1...4).contains(judge.calls))
    #expect(fake.calls.count == judge.calls)
}

@Test("JDG-11 JDG-16 JDG-18 a timeout (exit status 3) keeps the groups that pass, and does not stop the other calls")
func judgeTimeout() throws {
    let groups = #"{"group":1,"keep":[1],"reject":[2],"reasons":[]},{"group":2,"keep":[1]}"#  // agy cut group 2 short
    let timeout = #"{"status":"ERROR","error":"print timeout after 2m0s","structured_output":{"groups":[\#(groups)]},"finished_reason":"print_timeout"}"#
    let fake = try FakeAgy(groups: 60, reply: timeout, status: 3)
    defer { try? fm.removeItem(at: fake.dir) }
    let judge = GeminiJudge(model: "m", agy: fake.agy)
    #expect(judge.judge(fake.groups, thumbs: fake.thumbs).map { $0 != nil } == (0..<60).map { $0 % 6 == 0 })
    #expect(judge.calls == 10 && fake.calls.count == 10)
    #expect(judge.problem == "Gemini answered 10 of 60 groups. tripcull made its own picks for the rest.")
}

@Test("JDG-16 JDG-18 the unknown-model text with exit status 3 does not stop the other calls, and gives the general notice")
func judgeConflictingStatus() throws {
    let fake = try FakeAgy(groups: 60, reply: unknownModelReply, status: 3)
    defer { try? fm.removeItem(at: fake.dir) }
    let judge = GeminiJudge(model: "m", agy: fake.agy)
    #expect(judge.judge(fake.groups, thumbs: fake.thumbs).allSatisfy { $0 == nil })
    #expect(judge.calls == 10 && fake.calls.count == 10)
    #expect(judge.problem == "Gemini didn’t answer, so tripcull made its own picks. Check them before you move anything to the Trash.")
}

@Test("JDG-7 a batch with a missing thumbnail makes no call")
func judgeMissingThumbnail() throws {
    let fake = try FakeAgy(groups: 2, reply: sixVerdicts, thumbnails: false)
    defer { try? fm.removeItem(at: fake.dir) }
    let judge = GeminiJudge(model: "m", agy: fake.agy)
    #expect(judge.judge(fake.groups, thumbs: fake.thumbs).allSatisfy { $0 == nil })
    #expect(judge.calls == 0 && fake.calls.isEmpty)
}

@Test("REV-8 after Stop, the judge makes no call")
func judgeStopped() throws {
    let fake = try FakeAgy(groups: 2, reply: sixVerdicts)
    defer { try? fm.removeItem(at: fake.dir) }
    let judge = GeminiJudge(model: "m", agy: fake.agy)
    judge.cancel()
    #expect(judge.judge(fake.groups, thumbs: fake.thumbs).allSatisfy { $0 == nil })
    #expect(judge.calls == 0 && fake.calls.isEmpty)
}

@Test("REV-8 Stop ends an agy call that runs: it gives no verdict and does not count", .timeLimit(.minutes(1)))
func judgeStoppedWhileRunning() async throws {
    let fake = try FakeAgy(groups: 2, reply: sixVerdicts, waits: true)
    defer { try? fm.removeItem(at: fake.dir) }
    let judge = GeminiJudge(model: "m", agy: fake.agy)
    let running = Task.detached { judge.judge(fake.groups, thumbs: fake.thumbs) }
    while fake.calls.isEmpty { try await Task.sleep(for: .milliseconds(20)) }  // the fake has started, and waits
    let start = Date()
    judge.cancel()
    #expect(await running.value.allSatisfy { $0 == nil })
    #expect(judge.calls == 0)
    #expect(Date().timeIntervalSince(start) < 30)  // Stop ended the call: the fake alone runs for 60 s
}

@Test("JDG-3 the agy search takes the first regular executable file or link to one, not a folder named agy")
func agySearch() throws {
    let dir = try tempFolder()
    defer { try? fm.removeItem(at: dir) }
    try fm.createDirectory(at: dir.appendingPathComponent("folder/agy"), withIntermediateDirectories: true)
    try touch("plain/agy", in: dir)  // a file that may not run
    try touch("real/agy", in: dir, "#!/bin/sh\n")
    try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.appendingPathComponent("real/agy").path)
    try fm.createDirectory(at: dir.appendingPathComponent("link"), withIntermediateDirectories: true)
    try fm.createSymbolicLink(at: dir.appendingPathComponent("link/agy"), withDestinationURL: dir.appendingPathComponent("real/agy"))
    try fm.createDirectory(at: dir.appendingPathComponent("broken"), withIntermediateDirectories: true)
    try fm.createSymbolicLink(at: dir.appendingPathComponent("broken/agy"), withDestinationURL: dir.appendingPathComponent("none"))
    func found(_ names: [String]) -> String? { firstAgy(in: names.map { dir.appendingPathComponent($0).path })?.path }
    #expect(fm.isExecutableFile(atPath: dir.appendingPathComponent("folder/agy").path))  // why the search needs more than this
    #expect(found(["none", "folder", "plain", "broken", "real", "link"]) == dir.appendingPathComponent("real/agy").path)
    #expect(found(["folder", "link", "real"]) == dir.appendingPathComponent("link/agy").path)
    #expect(found(["folder", "plain", "broken"]) == nil)
}
