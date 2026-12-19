import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import tripcull

@Test("SEL-1 SEL-2 SEL-3 SEL-4 SEL-5 scan takes HEIC and JPEG files in any letter case, in path order, and skips the rest")
func scanSelects() throws {
    let dir = try tempFolder()
    defer { try? fm.removeItem(at: dir) }
    let files = [
        "b.JPG", "a.heic", "sub/c.jpeg", "Tripcull/z.jpg",  // taken; folder names match with case
        "notes.txt", "d.png", ".hidden.jpg", ".git/q.jpg", "rejects/x.jpg", "sub/tripcull/y.jpg", "lib.app/Contents/p.jpg",
    ]
    for f in files { try touch(f, in: dir) }
    try fm.createSymbolicLink(at: dir.appendingPathComponent("link.jpg"), withDestinationURL: dir.appendingPathComponent("b.JPG"))
    try fm.createSymbolicLink(at: dir.appendingPathComponent("linked"), withDestinationURL: dir.appendingPathComponent("sub"))
    let found = try #require(scan(dir))
    #expect(found.files == ["Tripcull/z.jpg", "a.heic", "b.JPG", "sub/c.jpeg"])
    #expect(found.failed == 0)
}

@Test("SEL-7 scan gives nil for a folder it cannot list, and counts an item it cannot read")
func scanFailures() throws {
    let dir = try tempFolder()
    defer {  // the folder first: its lock hides the subfolder
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.path)
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dir.appendingPathComponent("locked").path)
        try? fm.removeItem(at: dir)
    }
    try touch("a.jpg", in: dir)
    try touch("locked/b.jpg", in: dir)
    try fm.setAttributes([.posixPermissions: 0o000], ofItemAtPath: dir.appendingPathComponent("locked").path)
    let found = try #require(scan(dir))
    #expect(found.files == ["a.jpg"])
    #expect(found.failed == 1)
    try fm.setAttributes([.posixPermissions: 0o000], ofItemAtPath: dir.path)
    #expect(scan(dir) == nil)
    #expect(scan(dir.appendingPathComponent("missing")) == nil)
}

@Test("MEA-3 identity changes when the file is written again, and is nil for a missing file")
func fileIdentity() throws {
    let dir = try tempFolder()
    defer { try? fm.removeItem(at: dir) }
    try touch("a.jpg", in: dir)
    let url = dir.appendingPathComponent("a.jpg")
    let first = try #require(identity(url))
    #expect(identity(url) == first)
    try touch("a.jpg", in: dir, "longer content")
    #expect(identity(url) != first)
    #expect(identity(dir.appendingPathComponent("none.jpg")) == nil)
}

private func exif(_ date: String?, sub: String? = nil, offset: String? = nil) -> [CFString: Any] {
    var e: [CFString: Any] = [:]
    e[kCGImagePropertyExifDateTimeOriginal] = date
    e[kCGImagePropertyExifSubsecTimeOriginal] = sub
    e[kCGImagePropertyExifOffsetTimeOriginal] = offset
    return [kCGImagePropertyExifDictionary: e]
}

@Test("MEA-4 the capture time is the EXIF wall-clock time with subseconds, whatever the offset")
func captureDateReads() throws {
    let base = try #require(captureDate(exif("2025:06:01 23:59:58")))
    var utc = Calendar(identifier: .gregorian)
    utc.timeZone = TimeZone(identifier: "UTC")!
    #expect(utc.dateComponents([.year, .month, .day, .hour, .minute, .second], from: base)
        == DateComponents(year: 2025, month: 6, day: 1, hour: 23, minute: 59, second: 58))
    #expect(captureDate(exif("2025:06:01 23:59:58", sub: "25")) == base.addingTimeInterval(0.25))
    #expect(captureDate(exif("2025:06:01 23:59:58", offset: "+01:00")) == base)
}

@Test("MEA-4 no EXIF date gives no capture time")
func captureDateMissing() {
    #expect(captureDate([:]) == nil)
    #expect(captureDate(exif(nil)) == nil)
    #expect(captureDate(exif("yesterday")) == nil)
}

@Test("MEA-6 dark is the share of pixels below 15, bright the share above 245")
func exposureShares() {
    let s = pixelStats(grayImage(100, 100) { x, _ in x < 25 ? 14 : x < 50 ? 15 : x < 75 ? 245 : 246 })
    #expect(s.dark == 0.25)
    #expect(s.bright == 0.25)
}

@Test("MEA-7 an image under 64 px wide or high gets no blur score")
func blurNeedsSize() {
    #expect(pixelStats(grayImage(63, 200) { _, _ in 128 }).blur == nil)
    #expect(pixelStats(grayImage(200, 63) { _, _ in 128 }).blur == nil)
    #expect(pixelStats(grayImage(64, 64) { _, _ in 128 }).blur == 0)
}

@Test("MEA-7 the blur score is high for detail, 0 for a flat or smooth image")
func blurScores() throws {
    let checker = try #require(pixelStats(grayImage(128, 128) { x, y in (x + y) % 2 == 0 ? 0 : 255 }).blur)
    #expect(checker > 10_000)
    #expect(pixelStats(grayImage(128, 128) { _, _ in 128 }).blur == 0)
    #expect(pixelStats(grayImage(128, 128) { x, y in UInt8(x + y) }).blur == 0)  // an even ramp has no second difference
}

@Test("MEA-7 the weaker direction counts, unless it has no detail at all")
func blurDirections() throws {
    // Strong detail across x, weak detail across y (second difference ±8, variance 64): the weak one counts.
    let shaken = try #require(pixelStats(grayImage(128, 128) { x, y in (x % 2 == 0 ? 0 : 200) + (y % 2 == 0 ? 0 : 4) }).blur)
    #expect(abs(shaken - 64) < 1)
    // Stripes have no detail across y at all: the strong direction counts.
    let stripes = try #require(pixelStats(grayImage(128, 128) { x, _ in x % 2 == 0 ? 0 : 200 }).blur)
    #expect(stripes > 10_000)
}

/// A JPEG file with a checkered image, `w` by `h` pixels.
func writeTestJPEG(_ w: Int, _ h: Int, to url: URL) -> Bool {
    writeJPEG(grayImage(w, h) { x, y in (x / 8 + y / 8) % 2 == 0 ? 40 : 220 }, to: url)
}

@Test("MEA-2 MEA-3 MEA-5 MEA-8 MEA-9 analyze measures a photo, and saves the thumbnail only when it gets a folder for it")
func analyzePhoto() async throws {
    let dir = try tempFolder()
    defer { try? fm.removeItem(at: dir) }
    let thumbs = dir.appendingPathComponent("thumbs")
    #expect(writeTestJPEG(2048, 512, to: dir.appendingPathComponent("trip/a.jpg")))
    let local = await analyze("a.jpg", in: dir.appendingPathComponent("trip"), thumbs: nil)
    #expect(!fm.fileExists(atPath: thumbs.path))
    #expect(local.m.error == nil)
    #expect(local.print != nil)
    #expect(local.m.id == identity(dir.appendingPathComponent("trip/a.jpg")))
    #expect(local.m.date == nil)  // the test image has no EXIF date
    #expect(try #require(local.m.blur) > 10)
    _ = await analyze("a.jpg", in: dir.appendingPathComponent("trip"), thumbs: thumbs)
    let src = try #require(CGImageSourceCreateWithURL(thumbURL("a.jpg", thumbs) as CFURL, nil))
    let thumb = try #require(CGImageSourceCreateImageAtIndex(src, 0, nil))
    #expect(thumb.width == 1024 && thumb.height == 256)
}

@Test("MEA-2 a file that is not a HEIC or JPEG image inside gets an error, whatever its name says")
func analyzeErrors() async throws {
    let dir = try tempFolder()
    defer { try? fm.removeItem(at: dir) }
    try touch("text.jpg", in: dir, "not an image")
    let png = try #require(CGImageDestinationCreateWithURL(dir.appendingPathComponent("png.heic") as CFURL, "public.png" as CFString, 1, nil))
    CGImageDestinationAddImage(png, grayImage(80, 80) { _, _ in 128 }, nil)
    #expect(CGImageDestinationFinalize(png))
    #expect(await analyze("png.heic", in: dir, thumbs: nil).m.error == "not a HEIC or JPEG photo")
    #expect(await analyze("text.jpg", in: dir, thumbs: nil).m.error != nil)
    #expect(await analyze("missing.jpg", in: dir, thumbs: nil).m.error == "cannot open")
}

@Test("MEA-1 analyzeAll reports progress once for each photo and keeps the order")
func analyzeAllProgress() async throws {
    let dir = try tempFolder()
    defer { try? fm.removeItem(at: dir) }
    let files = (1...10).map { "p\($0).jpg" }
    for f in files { try touch(f, in: dir, "not an image") }
    let seen = Counter()
    let photos = await analyzeAll(files, in: dir, thumbs: nil) { seen.add($0) }
    #expect(photos.map(\.m.file) == files)
    #expect(seen.values.sorted() == Array(1...10))
}

@Test("JDG-7 writeJPEG and writeSheetImage report a file that cannot be written")
func jpegFailures() throws {
    let dir = try tempFolder()
    defer { try? fm.removeItem(at: dir) }
    let img = grayImage(16, 16) { _, _ in 128 }
    #expect(writeJPEG(img, to: dir.appendingPathComponent("new/ok.jpg")))
    #expect(!writeJPEG(img, to: URL(fileURLWithPath: "/dev/null/no.jpg")))
    let thumb = dir.appendingPathComponent("new/ok.jpg")
    #expect(writeSheetImage([thumb, thumb], to: dir.appendingPathComponent("sheet.jpg")))
    #expect(!writeSheetImage([thumb, thumb], to: URL(fileURLWithPath: "/dev/null/sheet.jpg")))
    #expect(!writeSheetImage([thumb, dir.appendingPathComponent("missing.jpg")], to: dir.appendingPathComponent("sheet2.jpg")))
}

@Test("JDG-6 PRV-4 a contact sheet has up to 3 photos in a row, and none of the photos' metadata")
func sheetImage() throws {
    let dir = try tempFolder()
    defer { try? fm.removeItem(at: dir) }
    // A thumbnail that carries a GPS position and a capture time.
    let thumb = dir.appendingPathComponent("t.jpg")
    let d = try #require(CGImageDestinationCreateWithURL(thumb as CFURL, "public.jpeg" as CFString, 1, nil))
    let meta: [CFString: Any] = [
        kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 51.5, kCGImagePropertyGPSLatitudeRef: "N"],
        kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2025:06:01 10:00:00"],
    ]
    CGImageDestinationAddImage(d, grayImage(64, 32) { _, _ in 128 }, meta as CFDictionary)
    #expect(CGImageDestinationFinalize(d))
    let before = try #require(CGImageSourceCreateWithURL(thumb as CFURL, nil))
    #expect((CGImageSourceCopyPropertiesAtIndex(before, 0, nil) as? [CFString: Any])?[kCGImagePropertyGPSDictionary] != nil)

    let sheet = dir.appendingPathComponent("G1.jpg")
    #expect(writeSheetImage([thumb, thumb, thumb, thumb], to: sheet))
    let src = try #require(CGImageSourceCreateWithURL(sheet as CFURL, nil))
    let props = try #require(CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any])
    #expect(props[kCGImagePropertyPixelWidth] as? Int == 3 * 512)
    #expect(props[kCGImagePropertyPixelHeight] as? Int == 2 * 512)
    #expect(props[kCGImagePropertyGPSDictionary] == nil)
    #expect((props[kCGImagePropertyExifDictionary] as? [CFString: Any])?[kCGImagePropertyExifDateTimeOriginal] == nil)
}
