import Foundation
import Vision

/// Thresholds. Defaults come from tuning on one trip.
struct Settings {
    var window = 120.0  // seconds: every pair in a group must be taken within this span
    var distance = 0.12  // feature-print distance: every pair in a group must be below this
    var blur = 10.0  // blur score below this flags a photo as blurry
    var dark = 0.60  // dark-pixel share above this flags a photo as too dark
    var bright = 0.30  // bright-pixel share above this flags a photo as blown out
}

/// One review screen: a duplicate group, or one photo with a quality problem.
struct ReviewGroup {
    var photos: [Metrics]
    var suggestKeep: [Bool]  // the judge's suggestion per photo, shown under the photo (REV-13)
    var keep: [Bool]  // the reviewer's choice: every photo starts as Keep, and only the reviewer deletes
    var reasons: [String]  // shown under each photo
    var duplicates: Bool  // false for a single-photo group (GRP-6)
    var judge: String  // "gemini" or "local"

    init(photos: [Metrics], suggestKeep: [Bool], reasons: [String], duplicates: Bool, judge: String) {
        (self.photos, self.suggestKeep, self.reasons, self.duplicates, self.judge) = (photos, suggestKeep, reasons, duplicates, judge)
        keep = photos.map { _ in true }
    }

    /// The first photo the judge suggests deleting, where the highlight starts.
    var firstSuggestion: Int { suggestKeep.firstIndex(of: false) ?? 0 }

    /// The photos marked Delete: the toolbar counts them, and the Trash step moves them.
    var marked: [Metrics] { photos.indices.filter { !keep[$0] }.map { photos[$0] } }
}

/// The quality problems of one photo (GRP-5).
func flags(_ m: Metrics, _ s: Settings) -> [String] {
    var f: [String] = []
    if m.error != nil { return f }  // never delete what we could not measure
    if let b = m.blur, b < s.blur { f.append("Looks blurry.") }
    if m.dark > s.dark { f.append("Mostly black: too dark.") }
    if m.bright > s.bright { f.append("Mostly white: blown out.") }
    return f
}

/// Time order. Photos taken at the same time, or without a time (they come last), go by path, so no
/// order here depends on the order of the input (GRP-9).
func earlier(_ a: Metrics, _ b: Metrics) -> Bool {
    (a.date ?? .distantFuture, a.file) < (b.date ?? .distantFuture, b.file)
}

/// Vision's feature-print distance. Infinity, so never a close pair, when a print is missing or
/// Vision cannot compare the two.
func printDistance(_ a: Photo, _ b: Photo) -> Double {
    guard let pa = a.print, let pb = b.print else { return .infinity }
    return (try? pa.distance(to: pb)) ?? .infinity
}

/// Duplicate groups by complete linkage (GRP-1 to GRP-4), so the result does not depend on photo
/// order. Groups come back in time order, single photos included.
/// Tests pass their own `distance`, so their photos need no feature print.
func clusters(_ photos: [Photo], _ s: Settings, distance: (Photo, Photo) -> Double = printDistance) -> [[Int]] {
    // A photo that could not be fully read is never grouped, so it never shows for review (ERR-2).
    let ids = photos.indices.filter { photos[$0].m.date != nil && photos[$0].m.error == nil }
        .sorted { earlier(photos[$0].m, photos[$1].m) }
    var d: [[Int]: Double] = [:]  // [i, j] with i < j; a pair missing here can never share a group
    for (a, i) in ids.enumerated() {
        for j in ids[(a + 1)...] {
            if photos[j].m.date!.timeIntervalSince(photos[i].m.date!) > s.window { break }
            let x = distance(photos[i], photos[j])
            if x < s.distance { d[[min(i, j), max(i, j)]] = x }
        }
    }
    func link(_ a: [Int], _ b: [Int]) -> Double {
        var worst = 0.0
        for i in a {
            for j in b {
                guard let x = d[[min(i, j), max(i, j)]] else { return .infinity }
                worst = max(worst, x)
            }
        }
        return worst
    }
    func agglomerate(_ ids: [Int]) -> [[Int]] {
        var cs = ids.map { [$0] }
        while true {
            var best: (d: Double, a: Int, b: Int)?
            for a in cs.indices {
                for b in (a + 1)..<cs.count {
                    let x = link(cs[a], cs[b])
                    if x < (best?.d ?? s.distance) { best = (x, a, b) }
                }
            }
            guard let (_, a, b) = best else { return cs }
            cs[a] += cs[b]
            cs.remove(at: b)
        }
    }
    // Groups only form among photos chained by close pairs, so each chain is clustered on its own.
    var root = Dictionary(uniqueKeysWithValues: ids.map { ($0, $0) })
    func find(_ i: Int) -> Int { root[i] == i ? i : find(root[i]!) }
    for k in d.keys { root[find(k[0])] = find(k[1]) }
    let byTime = { (c: [Int]) in c.sorted { earlier(photos[$0].m, photos[$1].m) } }
    return Dictionary(grouping: ids, by: find).values.flatMap(agglomerate).map(byTime)
        .sorted { earlier(photos[$0[0]].m, photos[$1[0]].m) }
}

/// A judge's suggestion for one duplicate group: Keep or not, and a reason, for each photo in order.
struct Verdict {
    var keep: [Bool]
    var reasons: [String]
}

protocol GroupJudge {
    var name: String { get }
    /// One verdict per duplicate group, in order; nil leaves that group to the local pick.
    func judge(_ groups: [[Photo]], thumbs: URL) -> [Verdict?]
}

/// The local pick of a duplicate group (JDG-14).
func localPick(_ group: [Photo], _ s: Settings) -> Int {
    var pool = group.indices.filter { flags(group[$0].m, s).isEmpty }
    if pool.isEmpty { pool = Array(group.indices) }
    let top = pool.map { group[$0].m.aesthetics }.max()!
    return pool.filter { group[$0].m.aesthetics >= top - 0.05 }.max { (group[$0].m.blur ?? 0) < (group[$1].m.blur ?? 0) }!
}

/// The groups for review, in time order (GRP-6 to GRP-9, JDG-13 to JDG-15).
func makeGroups(_ photos: [Photo], _ s: Settings, judge: GroupJudge?, thumbs: URL, distance: (Photo, Photo) -> Double = printDistance) -> [ReviewGroup] {
    let all = clusters(photos, s, distance: distance)
    let multi = all.filter { $0.count > 1 }
    let verdicts = judge?.judge(multi.map { $0.map { photos[$0] } }, thumbs: thumbs) ?? []
    var groups: [ReviewGroup] = multi.indices.map { i in
        let ps = multi[i].map { photos[$0] }
        // A group without a verdict gets the local pick, also when the judge returned too few verdicts.
        if let judge, i < verdicts.count, let v = verdicts[i] {
            return ReviewGroup(photos: ps.map(\.m), suggestKeep: v.keep, reasons: v.reasons, duplicates: true, judge: judge.name)
        }
        let k = localPick(ps, s)
        let reasons = ps.indices.map { i in i == k ? "Scored best of these photos." : "Looks the same as photo \(k + 1), which scored better." }
        return ReviewGroup(photos: ps.map(\.m), suggestKeep: ps.indices.map { $0 == k }, reasons: reasons, duplicates: true, judge: "local")
    }
    // Single photos (also those without a date or feature print, never grouped) can still be bad.
    let grouped = Set(multi.joined())
    for i in photos.indices where !grouped.contains(i) {
        let f = flags(photos[i].m, s)
        if !f.isEmpty { groups.append(ReviewGroup(photos: [photos[i].m], suggestKeep: [false], reasons: [f.joined(separator: " ")], duplicates: false, judge: "local")) }
    }
    return groups.sorted { earlier($0.photos[0], $1.photos[0]) }
}

