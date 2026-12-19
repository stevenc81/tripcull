import Foundation
import Testing
@testable import tripcull

private let s = Settings()

@Test("GRP-5 flags: blur under the limit, dark over 0.60, bright over 0.30; the limits themselves pass")
func flagLimits() {
    #expect(flags(photo("a", at: 0, blur: 10, dark: 0.60, bright: 0.30).m, s) == [])
    #expect(flags(photo("a", at: 0, blur: 9.9).m, s) == ["Looks blurry."])
    #expect(flags(photo("a", at: 0, dark: 0.61).m, s) == ["Mostly black: too dark."])
    #expect(flags(photo("a", at: 0, bright: 0.31).m, s) == ["Mostly white: blown out."])
    #expect(flags(photo("a", at: 0, blur: 0, dark: 1, bright: 1).m, s).count == 3)
    #expect(flags(photo("a", at: 0, blur: nil).m, s) == [])  // too small to measure is not blurry
}

@Test("GRP-5 ERR-2 a photo with an error, or with only a low aesthetics score, gets no flag")
func flagExceptions() {
    #expect(flags(photo("a", at: 0, blur: 0, dark: 1, bright: 1, error: "cannot decode").m, s) == [])
    #expect(flags(photo("a", at: 0, aesthetics: -1).m, s) == [])
}

@Test("JDG-14 the local pick takes the best aesthetics score among the photos without flags")
func localPickUnflagged() {
    let group = [photo("a", at: 0, aesthetics: 0.9, blur: 1), photo("b", at: 1, aesthetics: 0.2), photo("c", at: 2, aesthetics: 0.5)]
    #expect(localPick(group, s) == 2)  // a is blurry
}

@Test("JDG-14 within 0.05 of the best score, the sharpest photo wins; a photo with no blur score counts as 0")
func localPickSharpest() {
    #expect(localPick([photo("a", at: 0, aesthetics: 0.50, blur: 20), photo("b", at: 1, aesthetics: 0.45, blur: 90)], s) == 1)
    #expect(localPick([photo("a", at: 0, aesthetics: 0.50, blur: 20), photo("b", at: 1, aesthetics: 0.44, blur: 90)], s) == 0)
    #expect(localPick([photo("a", at: 0, aesthetics: 0.50, blur: 20), photo("b", at: 1, aesthetics: 0.50, blur: nil)], s) == 0)
}

@Test("JDG-14 when every photo has a flag, the local pick still keeps one")
func localPickAllFlagged() {
    #expect(localPick([photo("a", at: 0, aesthetics: 0.1, blur: 1), photo("b", at: 1, aesthetics: 0.6, blur: 2)], s) == 1)
}

@Test("GRP-3 GRP-4 in a chain A-B-C where A and C are not close, only the closest pair forms a group")
func clustersChain() {
    let photos = [photo("a", at: 0), photo("b", at: 10), photo("c", at: 20)]
    let near = clusters(photos, s, distance: distances(["a-b": 0.05, "b-c": 0.08, "a-c": 0.5]))
    #expect(names(near, photos) == [["a", "b"], ["c"]])
    let other = clusters(photos, s, distance: distances(["a-b": 0.08, "b-c": 0.05, "a-c": 0.5]))
    #expect(names(other, photos) == [["a"], ["b", "c"]])
}

@Test("GRP-3 a group holds every photo when every pair is close")
func clustersAllClose() {
    let photos = [photo("c", at: 20), photo("a", at: 0), photo("b", at: 10), photo("far", at: 30)]
    let got = clusters(photos, s, distance: distances(["a-b": 0.05, "b-c": 0.08, "a-c": 0.11]))
    #expect(names(got, photos) == [["a", "b", "c"], ["far"]])
}

@Test("GRP-2 a pair exactly --window seconds apart is close; a longer gap is not")
func clustersWindowEdge() {
    let d = distances(["a-b": 0.01])
    let at = [photo("a", at: 0), photo("b", at: 120)]
    #expect(names(clusters(at, s, distance: d), at) == [["a", "b"]])
    let over = [photo("a", at: 0), photo("b", at: 120.01)]
    #expect(names(clusters(over, s, distance: d), over) == [["a"], ["b"]])
}

@Test("GRP-2 a pair with a distance exactly at --distance is not close; a smaller distance is")
func clustersDistanceEdge() {
    let photos = [photo("a", at: 0), photo("b", at: 1)]
    #expect(names(clusters(photos, s, distance: distances(["a-b": 0.12])), photos) == [["a"], ["b"]])
    #expect(names(clusters(photos, s, distance: distances(["a-b": 0.1199])), photos) == [["a", "b"]])
}

@Test("GRP-1 ERR-2 a photo without a capture time, or with an error, is never grouped")
func clustersEligible() {
    let photos = [photo("a", at: 0), photo("b", at: 1), photo("nodate", at: nil), photo("bad", at: 1, error: "cannot decode")]
    let got = clusters(photos, s, distance: { _, _ in 0 })
    #expect(names(got, photos) == [["a", "b"]])
}

@Test("GRP-1 without Vision feature prints, no pair is close")
func clustersNeedPrints() {
    let photos = [photo("a", at: 0), photo("b", at: 1)]
    #expect(names(clusters(photos, s), photos) == [["a"], ["b"]])
}

/// Three look-alike photos (the first one blurry), one blurry single photo, one dark photo without
/// a date, one unreadable photo.
private let trip = [
    photo("dup1", at: 100, aesthetics: 0.9, blur: 3), photo("dup2", at: 101, aesthetics: 0.8), photo("dup3", at: 102, aesthetics: 0.5),
    photo("blurry", at: 50, blur: 3), photo("fine", at: 60), photo("dark", at: nil, dark: 0.9, bright: 0.4),
    photo("broken", at: 55, blur: 0, error: "cannot decode"),
]
private let tripDistances = distances(["dup1-dup2": 0.05, "dup2-dup3": 0.05, "dup1-dup3": 0.05])

@Test("GRP-6 GRP-7 GRP-9 JDG-1 JDG-15 ERR-2 without a judge: local picks, single-photo groups for flags, time order, no date last")
func makeGroupsLocal() {
    let groups = makeGroups(trip, s, judge: nil, thumbs: URL(fileURLWithPath: "/unused"), distance: tripDistances)
    #expect(groups.map { $0.photos.map(\.file) } == [["blurry"], ["dup1", "dup2", "dup3"], ["dark"]])
    #expect(groups.map(\.duplicates) == [false, true, false])
    #expect(groups.map(\.judge) == ["local", "local", "local"])
    #expect(groups.map(\.suggestKeep) == [[false], [false, true, false], [false]])
    #expect(groups[0].reasons == ["Looks blurry."])
    #expect(groups[1].reasons == [
        "Looks the same as photo 2, which scored better.", "Scored best of these photos.",
        "Looks the same as photo 2, which scored better.",
    ])
    #expect(groups[2].reasons == ["Mostly black: too dark. Mostly white: blown out."])
}

@Test("GRP-8 every photo starts as Keep, whatever the suggestion")
func groupsStartAsKeep() {
    let groups = makeGroups(trip, s, judge: nil, thumbs: URL(fileURLWithPath: "/unused"), distance: tripDistances)
    #expect(groups.allSatisfy { $0.keep.allSatisfy { $0 } })
    #expect(groups.flatMap(\.suggestKeep).contains(false))
}

@Test("REV-15 the highlight starts on the first photo suggested for Delete, or on the first photo")
func firstSuggestion() {
    let photos = [photo("a", at: 0).m, photo("b", at: 1).m]
    #expect(ReviewGroup(photos: photos, suggestKeep: [true, false], reasons: ["", ""], duplicates: true, judge: "local").firstSuggestion == 1)
    #expect(ReviewGroup(photos: photos, suggestKeep: [true, true], reasons: ["", ""], duplicates: true, judge: "local").firstSuggestion == 0)
}

@Test("GRP-9 photos taken at the same time go by path, so the groups do not depend on the input order")
func clustersTies() {
    // Six photos at two capture times. Every distance is the same, so every merge is a tie.
    let files = ["a", "b", "c", "d", "e", "f"]
    let base = files.enumerated().map { i, f in photo(f, at: i < 3 ? 0 : 5) }
    var table: [String: Double] = [:]
    for (a, b) in [("a", "b"), ("b", "c"), ("c", "d"), ("d", "e"), ("e", "f")] { table["\(a)-\(b)"] = 0.05 }
    let d = distances(table)
    let expected = names(clusters(base, s, distance: d), base)
    #expect(expected == [["a", "b"], ["c", "d"], ["e", "f"]])
    for _ in 0..<20 {
        let shuffled = base.shuffled()
        #expect(names(clusters(shuffled, s, distance: d), shuffled) == expected)
    }
}

@Test("GRP-9 groups with the same capture time, and groups without one, are in path order for every input order")
func makeGroupsTies() {
    let base = [
        photo("x1", at: 0, blur: 1), photo("x2", at: 0, blur: 1), photo("n2", at: nil, blur: 1), photo("n1", at: nil, blur: 1),
        photo("p", at: 7), photo("q", at: 7),
    ]
    for _ in 0..<20 {
        let groups = makeGroups(base.shuffled(), s, judge: nil, thumbs: URL(fileURLWithPath: "/unused"), distance: distances(["p-q": 0.01]))
        #expect(groups.map { $0.photos.map(\.file) } == [["x1"], ["x2"], ["p", "q"], ["n1"], ["n2"]])
    }
}

/// A judge that returns the verdicts it was given.
struct FakeJudge: GroupJudge {
    let name = "fake"
    var verdicts: [Verdict?]
    func judge(_ groups: [[Photo]], thumbs: URL) -> [Verdict?] { verdicts }
}

private let pairs = [photo("a1", at: 0), photo("a2", at: 1), photo("b1", at: 500, aesthetics: 0.9), photo("b2", at: 501)]
private let pairDistances = distances(["a1-a2": 0.01, "b1-b2": 0.01])

@Test("JDG-13 GRP-8 a verdict sets the suggestions and the reasons; every photo still starts as Keep")
func makeGroupsVerdict() {
    let judge = FakeJudge(verdicts: [Verdict(keep: [false, true], reasons: ["eyes closed", "best"]), nil])
    let groups = makeGroups(pairs, s, judge: judge, thumbs: URL(fileURLWithPath: "/unused"), distance: pairDistances)
    #expect(groups.map(\.judge) == ["fake", "local"])
    #expect(groups[0].suggestKeep == [false, true])
    #expect(groups[0].reasons == ["eyes closed", "best"])
    #expect(groups[1].suggestKeep == [true, false])
    #expect(groups.allSatisfy { $0.keep == [true, true] })
}

@Test("JDG-13 when the judge returns fewer verdicts than groups, the other groups get the local pick")
func makeGroupsShortVerdicts() {
    for verdicts in [[], [Verdict(keep: [true, true], reasons: ["x", "y"])]] {
        let groups = makeGroups(pairs, s, judge: FakeJudge(verdicts: verdicts), thumbs: URL(fileURLWithPath: "/unused"), distance: pairDistances)
        #expect(groups.map { $0.photos.map(\.file) } == [["a1", "a2"], ["b1", "b2"]])
        #expect(groups.map(\.judge) == (verdicts.isEmpty ? ["local", "local"] : ["fake", "local"]))
        #expect(groups[1].suggestKeep == [true, false])
    }
}
