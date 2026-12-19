import Foundation
import Testing
@testable import tripcull

@Test("RPT-4 every cell is in double quotes, a double quote in a cell is doubled, and a formula cell gets a leading quote")
func csvQuotes() {
    #expect(csvRow(["a", "b\"c", "d,e", "f\ng", ""]) == "\"a\",\"b\"\"c\",\"d,e\",\"f\ng\",\"\"\n")
    // A text cell that a spreadsheet app could run as a formula gets a leading ', a number does not.
    #expect(csvRow(["=HYPERLINK(\"x\")", "+1+2", "-x.jpg", "@sum", "\tx", "-0.123", "-2", "a=b"])
        == "\"'=HYPERLINK(\"\"x\"\")\",\"'+1+2\",\"'-x.jpg\",\"'@sum\",\"'\tx\",\"-0.123\",\"-2\",\"a=b\"\n")
}

@Test("RPT-2 report.csv has one row per photo, with empty cells for what a photo does not have")
func reportRows() throws {
    let dir = try tempFolder()
    defer { try? fm.removeItem(at: dir) }
    var a = photo("a.jpg", at: 0.5, aesthetics: 0.25, blur: 12.34, dark: 0.1, bright: 0.2).m
    a.utility = true
    let b = photo("b.jpg", at: nil, blur: nil, error: "cannot decode").m
    let groups = [ReviewGroup(photos: [a], suggestKeep: [false], reasons: ["Looks blurry."], duplicates: false, judge: "local")]
    let url = dir.appendingPathComponent("report.csv")
    try writeReport([Photo(m: a), Photo(m: b)], groups, to: url)
    #expect(try String(contentsOf: url, encoding: .utf8) == """
        file,date,aesthetics,utility,blur,dark,bright,group,suggested,reason
        "a.jpg","2023-11-14 22:13:20.50","0.250","true","12.3","0.100","0.200","1","delete","Looks blurry."
        "b.jpg","","0.000","false","","0.000","0.000","","","cannot decode"

        """)
}

@Test("RPT-3 pairs.csv lists no pair when the photos have no feature print")
func pairsHeader() throws {
    let dir = try tempFolder()
    defer { try? fm.removeItem(at: dir) }
    let url = dir.appendingPathComponent("pairs.csv")
    try writePairs([photo("a", at: 0), photo("b", at: 1)], Settings(), to: url)
    #expect(try String(contentsOf: url, encoding: .utf8) == "a,b,seconds,distance\n")
}

@Test("REV-8 RPT-1 after Stop, neither report file is written")
func reportWritersStop() async throws {
    let dir = try tempFolder()
    defer { try? fm.removeItem(at: dir) }
    let report = Task {
        withUnsafeCurrentTask { $0?.cancel() }  // Stop came while the report was prepared
        try writeReport([photo("a.jpg", at: 0)], [], to: dir.appendingPathComponent("report.csv"))
    }
    await #expect(throws: CancellationError.self) { try await report.value }
    let pairs = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        try writePairs([photo("a.jpg", at: 0)], Settings(), to: dir.appendingPathComponent("pairs.csv"))
    }
    await #expect(throws: CancellationError.self) { try await pairs.value }
    #expect(try fm.contentsOfDirectory(atPath: dir.path).isEmpty)
}
