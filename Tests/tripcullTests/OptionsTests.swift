import Foundation
import Testing
@testable import tripcull

@Test("CLI-3 CLI-5 defaults: judge gemini, window 120, distance 0.12, blur 10, no folder")
func optionDefaults() throws {
    let o = try options([])
    #expect(o.judge == "gemini")
    #expect(o.settings.window == 120)
    #expect(o.settings.distance == 0.12)
    #expect(o.settings.blur == 10)
    #expect(o.settings.dark == 0.60)
    #expect(o.settings.bright == 0.30)
    #expect(o.folder == nil && o.reportDir == nil && o.renderDir == nil)
}

@Test("CLI-1 every option sets its value")
func optionValues() throws {
    let o = try options([
        "/tmp/trip", "--judge", "local", "--model", "m-1", "--report", "/tmp/r", "--window", "30", "--distance", "0.2",
        "--blur", "5.5", "--test-render", "/tmp/png",
    ])
    #expect(o.folder?.path == "/tmp/trip")
    #expect(o.judge == "local")
    #expect(o.model == "m-1")
    #expect(o.reportDir?.path == "/tmp/r")
    #expect(o.settings.window == 30)
    #expect(o.settings.distance == 0.2)
    #expect(o.settings.blur == 5.5)
    #expect(o.renderDir?.path == "/tmp/png")
}

@Test("CLI-2 -h and --help give help, also after other arguments", arguments: [["-h"], ["--help"], ["/tmp/trip", "--help"]])
func optionHelp(_ args: [String]) throws {
    guard case .help = try parseOptions(args) else {
        Issue.record("expected .help")
        return
    }
}

@Test("CLI-3 an unknown judge is an error")
func optionJudge() {
    #expect(throws: UsageError(message: "unknown judge: x")) { try parseOptions(["--judge", "x"]) }
}

@Test("CLI-6 an option without a value is an error", arguments: ["--judge", "--model", "--report", "--window", "--distance", "--blur", "--test-render"])
func optionNeedsValue(_ name: String) {
    #expect(throws: UsageError(message: "\(name) needs a value")) { try parseOptions([name]) }
}

@Test("CLI-7 an unknown option and a second folder give the usage text; -psn_ is ignored")
func optionUsage() throws {
    #expect(throws: UsageError(message: usage)) { try parseOptions(["--x"]) }
    #expect(throws: UsageError(message: usage)) { try parseOptions(["a", "b"]) }
    #expect(try options(["-psn_0_1", "a"]).folder?.lastPathComponent == "a")
}

@Test("CLI-4 the default model is gemini-4-hydrogen-low, and the usage text shows it")
func optionModel() throws {
    #expect(try options([]).model == "gemini-4-hydrogen-low")
    #expect(usage.contains("default gemini-4-hydrogen-low)"))
}

@Test("CLI-6 --window, --distance and --blur need a finite number that is 0 or more", arguments: ["--window", "--distance", "--blur"])
func optionNumbers(_ name: String) throws {
    for bad in ["x", "nan", "inf", "-inf", "-5", ""] {
        #expect(throws: UsageError(message: "\(name) needs a number that is 0 or more"), "\(bad)") { try parseOptions([name, bad]) }
    }
    for good in ["0", "0.5", "1e3"] { _ = try options([name, good]) }
}
