import CoreGraphics
import Foundation
import ImageIO
import Vision

/// Long edge of the thumbnail all pixel measures run on. Blur numbers only compare at a fixed size.
let thumbSide = 1024

let fm = FileManager.default

/// Per-photo measurements, shown in the CSV report.
struct Metrics {
    var file: String  // path relative to the folder
    var date: Date?  // EXIF wall-clock time, stored as if UTC (see captureDate)
    var id: FileID?  // the move to Trash checks the file is still this one
    var aesthetics: Double = 0  // Vision overallScore, about -1...1
    var utility = false  // Vision isUtility (receipts, screenshots); reported, never a reject reason
    var blur: Double?  // second-derivative variance of the most detailed tiles; low = blurry, nil = too small to measure
    var dark: Double = 0  // share of pixels with luminance < 15
    var bright: Double = 0  // share of pixels with luminance > 245
    var error: String?
}

struct Photo {
    var m: Metrics
    var print: FeaturePrintObservation?
}

/// The HEIC and JPEG files under `folder` (SEL-1 to SEL-5), and the number of items that could
/// not be read. nil when the folder itself cannot be listed (SEL-7).
func scan(_ folder: URL) -> (files: [String], failed: Int)? {
    let skip: Set = ["rejects", "tripcull"]  // output folders of older tripcull versions
    let keys: [URLResourceKey] = [.isDirectoryKey, .isRegularFileKey]
    var failed = 0
    guard (try? fm.contentsOfDirectory(atPath: folder.path)) != nil,
        let e = fm.enumerator(
            at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles, .skipsPackageDescendants],
            errorHandler: { _, _ in
                failed += 1
                return true  // go on with the rest
            })
    else { return nil }
    var files: [String] = []
    for case let url as URL in e {
        guard let rv = try? url.resourceValues(forKeys: Set(keys)) else {
            failed += 1
            continue
        }
        if rv.isDirectory == true {
            if skip.contains(url.lastPathComponent) { e.skipDescendants() }
        } else if rv.isRegularFile == true, ["heic", "jpg", "jpeg"].contains(url.pathExtension.lowercased()) {
            files.append(relativePath(url, in: folder))  // a symlink is not a regular file
        }
    }
    return (files.sorted(), failed)
}

func relativePath(_ url: URL, in folder: URL) -> String {
    // By path components, not characters: "/" and a following combining mark are one Character.
    url.standardizedFileURL.pathComponents.dropFirst(folder.standardizedFileURL.pathComponents.count).joined(separator: "/")
}

/// Measures all photos, 8 at a time; `progress` gets the number done so far.
func analyzeAll(_ files: [String], in folder: URL, thumbs: URL?, progress: @escaping (Int) -> Void) async -> [Photo] {
    var out = [Photo?](repeating: nil, count: files.count)
    await withTaskGroup(of: (Int, Photo).self) { tg in
        var next = 0, done = 0
        func add() {
            guard next < files.count, !Task.isCancelled else { return }
            let i = next
            next += 1
            tg.addTask { (i, await analyze(files[i], in: folder, thumbs: thumbs)) }
        }
        for _ in 0..<8 { add() }
        for await (i, p) in tg {
            out[i] = p
            done += 1
            progress(done)
            add()
        }
    }
    return out.compactMap { $0 }  // fewer than all only when stopped
}

/// Measures one photo. With `thumbs`, it also saves the thumbnail there as JPEG, for the Gemini judge.
func analyze(_ file: String, in folder: URL, thumbs: URL?) async -> Photo {
    var m = Metrics(file: file)
    let url = folder.appendingPathComponent(file)
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else {
        m.error = "cannot open"
        return Photo(m: m)
    }
    m.id = identity(url)
    guard isPhoto(src) else {
        m.error = "not a HEIC or JPEG photo"
        return Photo(m: m)
    }
    let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] ?? [:]
    m.date = captureDate(props)
    let opts: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true,  // embedded HEIC thumbnails are too small
        kCGImageSourceCreateThumbnailWithTransform: true,  // apply EXIF orientation
        kCGImageSourceThumbnailMaxPixelSize: thumbSide,
    ]
    guard let img = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else {
        m.error = "cannot decode"
        return Photo(m: m)
    }
    (m.blur, m.dark, m.bright) = pixelStats(img)
    // A thumbnail that fails to save shows up later: its group's contact sheet fails (JDG-7).
    if let thumbs { _ = writeJPEG(img, to: thumbURL(file, thumbs)) }
    var print: FeaturePrintObservation?
    do {
        print = try await GenerateImageFeaturePrintRequest().perform(on: img)
        let a = try await CalculateImageAestheticsScoresRequest().perform(on: img)
        m.aesthetics = Double(a.overallScore)
        m.utility = a.isUtility
    } catch {
        m.error = "vision: \(error.localizedDescription)"
    }
    return Photo(m: m, print: print)
}

/// Device, inode, size and modification time: tells whether a path still holds the same file.
struct FileID: Equatable {
    var device: Int, inode: Int, size: Int, modified: Double
}

func identity(_ url: URL) -> FileID? {
    guard let a = try? fm.attributesOfItem(atPath: url.path), let device = a[.systemNumber] as? Int,
        let inode = a[.systemFileNumber] as? Int, let size = a[.size] as? Int, let date = a[.modificationDate] as? Date
    else { return nil }
    return FileID(device: device, inode: inode, size: size, modified: date.timeIntervalSince1970)
}

/// True when ImageIO reads the file as HEIC or JPEG, whatever its name says.
func isPhoto(_ src: CGImageSource) -> Bool {
    ["public.heic", "public.jpeg"].contains(CGImageSourceGetType(src) as String? ?? "")
}

/// The capture time of MEA-4. Wall-clock time, so phones with and without EXIF offsets line up.
/// File times are not trusted.
func captureDate(_ props: [CFString: Any]) -> Date? {
    guard let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any],
        let s = exif[kCGImagePropertyExifDateTimeOriginal] as? String
    else { return nil }
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = TimeZone(identifier: "UTC")
    f.dateFormat = "yyyy:MM:dd HH:mm:ss"
    var d = f.date(from: s)
    if let sub = exif[kCGImagePropertyExifSubsecTimeOriginal] as? String, let frac = Double("0." + sub) {
        d = d?.addingTimeInterval(frac)
    }
    return d
}

/// The measures of MEA-6 and MEA-7. Why the blur score is built this way: the 3 most detailed
/// tiles count, so a sharp subject on a soft background still scores as sharp. The weaker direction
/// counts, so shake in one direction scores as blurry. A direction with no detail at all, like
/// stripes, is left out.
func pixelStats(_ img: CGImage) -> (blur: Double?, dark: Double, bright: Double) {
    let w = img.width, h = img.height
    var px = [UInt8](repeating: 0, count: w * h)
    px.withUnsafeMutableBytes { buf in
        let ctx = CGContext(
            data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
    }
    var dark = 0, bright = 0
    for p in px {
        if p < 15 { dark += 1 } else if p > 245 { bright += 1 }
    }
    let total = Double(max(1, w * h))
    guard w >= 64 && h >= 64 else { return (nil, Double(dark) / total, Double(bright) / total) }
    let n = 4
    var txs: [Double] = [], tys: [Double] = []
    for ty in 0..<n {
        for tx in 0..<n {
            let x0 = max(1, tx * w / n), x1 = min(w - 1, (tx + 1) * w / n)
            let y0 = max(1, ty * h / n), y1 = min(h - 1, (ty + 1) * h / n)
            if x0 >= x1 || y0 >= y1 { continue }
            var sx = 0.0, qx = 0.0, sy = 0.0, qy = 0.0, cnt = 0.0
            for y in y0..<y1 {
                let r = y * w
                for x in x0..<x1 {
                    let c = r + x
                    let lx = Double(Int(px[c - 1]) + Int(px[c + 1]) - 2 * Int(px[c]))
                    let ly = Double(Int(px[c - w]) + Int(px[c + w]) - 2 * Int(px[c]))
                    sx += lx
                    qx += lx * lx
                    sy += ly
                    qy += ly * ly
                    cnt += 1
                }
            }
            txs.append(qx / cnt - (sx / cnt) * (sx / cnt))
            tys.append(qy / cnt - (sy / cnt) * (sy / cnt))
        }
    }
    let top3 = { (v: [Double]) in v.sorted(by: >).prefix(3).reduce(0, +) / Double(min(3, v.count)) }
    let (bx, by) = (top3(txs), top3(tys))
    let blur = min(bx, by) >= 1 ? min(bx, by) : max(bx, by)
    return (blur, Double(dark) / total, Double(bright) / total)
}

func thumbURL(_ file: String, _ thumbs: URL) -> URL { thumbs.appendingPathComponent(file + ".jpg") }

/// False when the file could not be written.
func writeJPEG(_ img: CGImage, to url: URL) -> Bool {
    try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    guard let d = CGImageDestinationCreateWithURL(url as CFURL, "public.jpeg" as CFString, 1, nil) else { return false }
    CGImageDestinationAddImage(d, img, [kCGImageDestinationLossyCompressionQuality: 0.75] as CFDictionary)
    return CGImageDestinationFinalize(d)
}
