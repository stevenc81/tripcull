import Foundation

/// Per-photo metrics and the judge's suggestion, one row per photo, for tuning thresholds.
func writeReport(_ photos: [Photo], _ groups: [ReviewGroup], to url: URL) throws {
    var row: [String: (group: Int, keep: Bool, reason: String)] = [:]
    for (g, group) in groups.enumerated() {
        for (i, m) in group.photos.enumerated() { row[m.file] = (g + 1, group.suggestKeep[i], group.reasons[i]) }
    }
    let wall = DateFormatter()
    wall.locale = Locale(identifier: "en_US_POSIX")  // the same digits and calendar on every Mac
    wall.timeZone = TimeZone(identifier: "UTC")  // dates hold EXIF wall-clock time as UTC
    wall.dateFormat = "yyyy-MM-dd HH:mm:ss.SS"
    var csv = "file,date,aesthetics,utility,blur,dark,bright,group,suggested,reason\n"
    for m in photos.map(\.m) {
        let r = row[m.file]
        let date: String = m.date.map { wall.string(from: $0) } ?? ""
        let blur: String = m.blur.map { String(format: "%.1f", $0) } ?? ""
        let group: String = r.map { String($0.group) } ?? ""
        let choice: String = r.map { $0.keep ? "keep" : "delete" } ?? ""
        let reason: String = r?.reason ?? m.error ?? ""
        let cols: [String] = [
            m.file, date, String(format: "%.3f", m.aesthetics), "\(m.utility)", blur,
            String(format: "%.3f", m.dark), String(format: "%.3f", m.bright), group, choice, reason,
        ]
        csv += csvRow(cols)
    }
    try Task.checkCancellation()  // a stopped scan writes no report (REV-8)
    try csv.write(to: url, atomically: true, encoding: .utf8)
}

/// Feature-print distance for every pair of photos inside the time window, for tuning the duplicate threshold.
func writePairs(_ photos: [Photo], _ s: Settings, to url: URL) throws {
    let dated = photos.filter { $0.m.date != nil && $0.print != nil }.sorted { earlier($0.m, $1.m) }
    var csv = "a,b,seconds,distance\n"
    for (i, a) in dated.enumerated() {
        for b in dated[(i + 1)...] {
            let dt = b.m.date!.timeIntervalSince(a.m.date!)
            if dt > s.window { break }
            csv += csvRow([a.m.file, b.m.file, String(format: "%.1f", dt), String(format: "%.3f", printDistance(a, b))])
        }
    }
    try Task.checkCancellation()  // as in writeReport
    try csv.write(to: url, atomically: true, encoding: .utf8)
}

/// One CSV line with every cell quoted, so commas, quotes and newlines in file names stay in their cell.
func csvRow(_ cols: [String]) -> String {
    cols.map { cell in
        let safe = cell.first.map { "=+-@\t\r".contains($0) } == true && Double(cell) == nil ? "'" + cell : cell  // RPT-4
        return "\"\(safe.replacingOccurrences(of: "\"", with: "\"\""))\""
    }.joined(separator: ",") + "\n"
}
