// Draws the app icon: an SF Symbol on a rounded square, in the macOS icon grid. Usage: swift icon.swift out.png
import AppKit

let side = 1024.0, inset = 100.0  // Apple's grid: an 824 pt shape on a 1024 pt canvas
let img = NSImage(size: NSSize(width: side, height: side), flipped: false) { _ in
    let shape = NSRect(x: inset, y: inset, width: side - 2 * inset, height: side - 2 * inset)
    NSColor.systemBlue.setFill()
    NSBezierPath(roundedRect: shape, xRadius: 185, yRadius: 185).fill()
    let config = NSImage.SymbolConfiguration(pointSize: 420, weight: .regular)
        .applying(.init(paletteColors: [.white]))
    if let symbol = NSImage(systemSymbolName: "photo.stack", accessibilityDescription: nil)?.withSymbolConfiguration(config) {
        let s = symbol.size
        symbol.draw(in: NSRect(x: (side - s.width) / 2, y: (side - s.height) / 2, width: s.width, height: s.height))
    }
    return true
}
let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
