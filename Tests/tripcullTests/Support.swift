import CoreGraphics
import Foundation
import Testing
@testable import tripcull

/// A photo for grouping tests, taken `t` seconds after a fixed time. It has no feature print.
func photo(
    _ file: String, at t: Double?, aesthetics: Double = 0, blur: Double? = 100, dark: Double = 0, bright: Double = 0,
    error: String? = nil
) -> Photo {
    let date = t.map { Date(timeIntervalSince1970: 1_700_000_000 + $0) }
    return Photo(m: Metrics(file: file, date: date, aesthetics: aesthetics, blur: blur, dark: dark, bright: bright, error: error))
}

/// A distance function from a table of file pairs ("a-b", names in order). Other pairs are far apart.
func distances(_ table: [String: Double]) -> (Photo, Photo) -> Double {
    { a, b in table[[a.m.file, b.m.file].sorted().joined(separator: "-")] ?? .infinity }
}

/// The groups as file names, to compare results whatever the input order was.
func names(_ groups: [[Int]], _ photos: [Photo]) -> [[String]] { groups.map { $0.map { photos[$0].m.file } } }

/// A new empty folder under the temp folder. Tests never work in a real photo folder.
func tempFolder() throws -> URL {
    let url = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
        .appendingPathComponent("tripcull-tests-" + UUID().uuidString)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

/// Writes a file with any content at `path` under `folder`, with its parent folders.
func touch(_ path: String, in folder: URL, _ content: String = "x") throws {
    let url = folder.appendingPathComponent(path)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(content.utf8).write(to: url)
}

/// An 8-bit gray image from a pixel function.
func grayImage(_ w: Int, _ h: Int, _ pixel: (Int, Int) -> UInt8) -> CGImage {
    var px = [UInt8](repeating: 0, count: w * h)
    for y in 0..<h { for x in 0..<w { px[y * w + x] = pixel(x, y) } }
    return CGImage(
        width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue), provider: CGDataProvider(data: Data(px) as CFData)!,
        decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
}

/// The options of a `.run` result.
func options(_ args: [String]) throws -> Options {
    guard case .run(let o) = try parseOptions(args) else { throw UsageError(message: "help") }
    return o
}

/// Collects values from callbacks on any thread.
final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var all: [Int] = []
    var values: [Int] { lock.withLock { all } }
    func add(_ v: Int) { lock.withLock { all.append(v) } }
}

/// Collects texts from callbacks on any thread.
final class Texts: @unchecked Sendable {
    private let lock = NSLock()
    private var all: [String] = []
    var values: [String] { lock.withLock { all } }
    func add(_ v: String) { lock.withLock { all.append(v) } }
}
