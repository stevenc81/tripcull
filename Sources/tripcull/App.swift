import SwiftUI

let usage = """
    usage: tripcull [<folder>] [--judge gemini|local] [--model ID] [--report DIR] [--window SEC] [--distance D] [--blur B]

    Opens the tripcull window, on <folder> if given. tripcull finds duplicate photos (taken within
    --window seconds, look-alike distance under --distance) and photos that are blurry, too dark
    or blown out. You mark each photo Keep or Delete, and only the photos marked Delete go to the
    Trash. Gemini (through agy, model --model, default \(Options().model)) suggests what to keep;
    --judge local uses local scores only. --report DIR writes report.csv and pairs.csv there.
    """

enum ParseResult { case run(Options), help }

/// A bad argument: `Main` prints the message to stderr and exits with status 1.
struct UsageError: Error, Equatable { var message: String }

/// Reads the arguments (without the program name). It never prints or exits, so tests can call it.
func parseOptions(_ arguments: [String]) throws -> ParseResult {
    var o = Options()
    var args = arguments
    while !args.isEmpty {
        let a = args.removeFirst()
        func value() throws -> String {
            if args.isEmpty { throw UsageError(message: "\(a) needs a value") }
            return args.removeFirst()
        }
        func number() throws -> Double {
            // Double() also reads "nan", "inf" and "-5": none of them is a usable limit (CLI-6).
            guard let n = Double(try value()), n.isFinite, n >= 0 else { throw UsageError(message: "\(a) needs a number that is 0 or more") }
            return n
        }
        switch a {
        case "-h", "--help": return .help
        case "--judge":
            o.judge = try value()
            if !["gemini", "local"].contains(o.judge) { throw UsageError(message: "unknown judge: \(o.judge)") }
        case "--model": o.model = try value()
        case "--report": o.reportDir = URL(fileURLWithPath: try value())
        case "--window": o.settings.window = try number()
        case "--distance": o.settings.distance = try number()
        case "--blur": o.settings.blur = try number()
        case "--test-render": o.renderDir = URL(fileURLWithPath: try value())
        default:
            if a.hasPrefix("-psn_") { continue }  // older macOS adds this when Finder launches an app
            if a.hasPrefix("-") || o.folder != nil { throw UsageError(message: usage) }
            o.folder = URL(fileURLWithPath: a)
        }
    }
    return .run(o)
}

@main
enum Main {
    /// The options of this launch. `--help` and a bad argument print and exit here.
    static let options: Options = {
        do {
            switch try parseOptions(Array(CommandLine.arguments.dropFirst())) {
            case .run(let o): return o
            case .help:
                print(usage)
                exit(0)
            }
        } catch {
            warn((error as? UsageError)?.message ?? "\(error)")
            exit(1)
        }
    }()

    static func main() {
        if let dir = options.renderDir {
            // Test hook: no Dock icon and no visible window, just PNGs.
            NSApplication.shared.setActivationPolicy(.prohibited)
            Task { @MainActor in
                await renderScreens(AppDelegate.model, to: dir)
                exit(0)
            }
            NSApp.run()
        }
        // tripcull reads its own arguments; AppKit must not try to open them as documents.
        UserDefaults.standard.register(defaults: ["NSTreatUnknownArgumentsAsOpen": "NO"])
        TripcullApp.main()
    }
}

struct TripcullApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var model = AppDelegate.model

    var body: some Scene {
        Window("tripcull", id: "main") {
            RootView(model: model)
        }
        .defaultLaunchBehavior(.presented)  // open at launch even if it was closed last time
        // Twice the minimum size in each direction, so photos show in detail; never larger than the screen.
        .defaultWindowPlacement { _, context in
            let screen = context.defaultDisplay.visibleRect.size
            return WindowPlacement(size: CGSize(width: min(1800, screen.width), height: min(1200, screen.height)))
        }
        .commands {
            WindowOpener(model: model)
            CommandGroup(replacing: .newItem) {
                Button("Open Folder…") { model.chooseFolder() }
                    .keyboardShortcut("o")
                    .disabled(model.phase == .working)
            }
            CommandGroup(after: .saveItem) {
                Button("Quick Look") { model.quickLook(model.photo) }
                    .keyboardShortcut("y")
                    .disabled(model.phase != .review || model.current == nil)
                Button("Move to Trash") { model.confirming = true }
                    .keyboardShortcut(.delete, modifiers: .command)
                    .disabled(model.phase != .review || model.toTrash.isEmpty)
            }
        }
    }
}

/// Not a menu: hands SwiftUI's openWindow action to the model, so AppKit callbacks can show the window.
struct WindowOpener: Commands {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        let open = openWindow
        model.showWindow = { open(id: "main") }
        return EmptyCommands()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    static let model = AppModel(Main.options)

    func applicationDidFinishLaunching(_ note: Notification) {
        // Run from Terminal, the binary is not inside an app bundle; make it a normal app anyway.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { Self.model.handle($0) ? nil : $0 }
        if let folder = Self.model.options.folder { Self.model.open(folder) }
        // A launch that opens a folder (Dock, Open With) makes SwiftUI skip the window; show it anyway.
        DispatchQueue.main.async { if !NSApp.windows.contains(where: \.isVisible) { Self.model.showWindow?() } }
    }

    /// A folder dropped on the Dock icon or opened with "Open With".
    func application(_ app: NSApplication, open urls: [URL]) {
        Self.model.showWindow?()
        if let url = urls.first { Self.model.open(url) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { true }

    /// Ends running agy calls, so none outlives tripcull (PRV-6).
    func applicationWillTerminate(_ note: Notification) { Self.model.stop() }
}

/// Test hook: draws every screen, in Light and Dark Mode, into PNGs in `dir` without showing a window.
@MainActor func renderScreens(_ model: AppModel, to dir: URL) async {
    try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
    func shot(_ name: String) {
        for (mode, look) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1300, height: 820), styleMask: [.titled, .closable, .resizable, .fullSizeContentView], backing: .buffered, defer: true)
            w.appearance = NSAppearance(named: look)
            let v = NSHostingView(rootView: RootView(model: model))
            v.sceneBridgingOptions = [.toolbars, .title]
            w.contentView = v
            v.layoutSubtreeIfNeeded()
            guard let frame = v.superview, let rep = frame.bitmapImageRepForCachingDisplay(in: frame.bounds) else { continue }
            frame.cacheDisplay(in: frame.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("\(name)-\(mode).png"))
        }
    }
    shot("welcome")
    model.phase = .working
    model.progress = 0.4
    model.status = "Checking 287 photos…"
    shot("progress")
    guard let folder = model.options.folder else { return }
    model.phase = .welcome
    model.open(folder)
    while model.phase == .working { try? await Task.sleep(for: .milliseconds(200)) }
    for p in model.groups.flatMap(\.photos) {
        for side in [1600, 96] { if let url = model.url(p) { _ = model.load(url, model.key(p, side), side) } }
    }
    for i in model.groups.indices {
        model.selection = i
        shot("group-\(i + 1)")
    }
    if !model.groups.isEmpty {  // without a group, these names would hold another screen
        model.selection = 0
        model.hint = "Each group keeps at least one photo. Mark another photo Keep first."
        shot("group-1-hint")
        model.hint = nil
        model.notice = "Gemini is not available (agy was not found), so local scores chose what to keep."
        shot("group-1-notice")
    }
    model.notice = nil
    let groups = model.groups
    model.groups = []
    let count = model.photoCount
    model.photoCount = max(count, 1)  // a sample count: with 0 photos, `empty` would be the no-photos screen
    shot("empty")
    model.photoCount = 0
    shot("no-photos")
    model.photoCount = count
    model.groups = groups
    model.result = TrashResult(moved: 7, skipped: ["IMG_0000.HEIC: changed or moved after tripcull checked it"])
    model.phase = .done
    shot("result")
}
