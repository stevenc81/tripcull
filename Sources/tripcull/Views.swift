import QuickLook
import SwiftUI

struct RootView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        content
            .frame(minWidth: 900, minHeight: 600)
            .navigationTitle(model.folder?.lastPathComponent ?? "tripcull")
            .navigationSubtitle(subtitle)
            .dropDestination(for: URL.self) { urls, _ in
                guard let url = urls.first, model.phase != .working else { return false }
                model.open(url)
                return true
            }
            .quickLookPreview($model.preview, in: model.groupURLs)
            .onChange(of: model.preview) {  // the arrow keys in Quick Look move the highlight too
                if let url = model.preview, let i = model.groupURLs.firstIndex(of: url) { model.photo = i }
            }
            .alert("Can’t Open This", isPresented: Binding(get: { model.error != nil }, set: { if !$0 { model.error = nil } })) {
                Button("OK") {}
            } message: {
                Text(model.error ?? "")
            }
    }

    var subtitle: String {
        guard model.phase == .review, !model.groups.isEmpty else { return "" }
        return "\(plural(model.groups.count, "group")) · \(plural(model.toTrash.count, "photo")) to delete"
    }

    @ViewBuilder var content: some View {
        switch model.phase {
        case .welcome:
            ContentUnavailableView {
                Label("Choose a Trip Folder", systemImage: "photo.on.rectangle.angled")
            } description: {
                Text("tripcull finds duplicate and blurry photos, and you pick which ones to keep. You can also drop a folder here.")
            } actions: {
                Button("Choose Folder…") { model.chooseFolder() }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
            }
        case .working:
            VStack(spacing: 12) {
                ProgressView(value: model.progress)
                Text(model.status).foregroundStyle(.secondary)
                Button("Stop") { model.stop() }.keyboardShortcut(.cancelAction)
            }
            .frame(maxWidth: 360)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .review where model.photoCount == 0:
            ContentUnavailableView {
                Label("No Photos Found", systemImage: "photo")
            } description: {
                Text("This folder has no HEIC or JPEG photos." + (model.notice.map { " " + $0 } ?? ""))
            } actions: {
                Button("Choose Another Folder…") { model.chooseFolder() }
            }
        case .review where model.groups.isEmpty:
            ContentUnavailableView {
                Label("No Duplicates Found", systemImage: "checkmark.circle")
            } description: {
                Text(model.notice.map { "Nothing needs to be deleted. " + $0 } ?? "Every photo in this folder looks fine. Nothing needs to be deleted.")
            } actions: {
                Button("Choose Another Folder…") { model.chooseFolder() }
            }
        case .review:
            ReviewSplitView(model: model)
        case .done:
            ResultView(model: model)
        }
    }
}

struct ReviewSplitView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        NavigationSplitView {
            List(model.groups.indices, id: \.self, selection: $model.selection) { i in
                GroupRow(model: model, index: i)
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 240)
        } detail: {
            if let g = model.current { detail(g) }
        }
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button("Previous Group", systemImage: "chevron.up") { model.go(-1) }.disabled((model.current ?? 0) == 0)
                Button("Next Group", systemImage: "chevron.down") { model.go(1) }
                    .disabled((model.current ?? 0) >= model.groups.count - 1)
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Move \(model.toTrash.count) to Trash", systemImage: "trash") { model.confirming = true }
                    .labelStyle(.titleAndIcon)
                    .buttonStyle(.borderedProminent)
                    .disabled(model.toTrash.isEmpty)
                    .help("Move the photos marked Delete to the Trash (⌘⌫)")
            }
        }
        .alert("Move \(plural(model.toTrash.count, "photo")) to the Trash?", isPresented: $model.confirming) {
            // As in Empty Trash, Return confirms the action the user chose; Esc cancels (HIG, Alerts).
            Button("Move to Trash") { model.trash() }.keyboardShortcut(.defaultAction)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You can put them back from the Trash in Finder.")
        }
    }

    func detail(_ g: Int) -> some View {
        let group = model.groups[g]
        return VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Group \(g + 1) of \(model.groups.count)").font(.title2)
                Text(kind(group)).foregroundStyle(.secondary)
            }
            HStack(alignment: .bottom, spacing: 16) {  // captions line up; the row is centered below
                ForEach(group.photos.indices, id: \.self) { i in
                    PhotoCell(model: model, group: group, index: i)
                        .id(group.photos[i].file)
                }
            }
            .frame(maxHeight: .infinity)
            if let text = model.hint ?? model.notice {
                Label(text, systemImage: model.hint == nil ? "exclamationmark.triangle" : "info.circle").foregroundStyle(.secondary)
            }
        }
        .padding()
    }

    func kind(_ g: ReviewGroup) -> String {
        let how = "Click a photo or press Return to switch between Keep and Delete. Double-click or press Space to see it bigger."
        if !g.duplicates { return "This photo may be blurry, too dark or too bright. " + how }
        return "Similar photos. \(g.judge == "gemini" ? "Gemini" : "tripcull") suggested which to delete. " + how
    }
}

struct GroupRow: View {
    @ObservedObject var model: AppModel
    let index: Int
    @StateObject private var thumb = ImageLoader()

    var body: some View {
        let g = model.groups[index]
        let delete = g.keep.filter { !$0 }.count
        let suggested = g.suggestKeep.filter { !$0 }.count
        HStack(spacing: 10) {
            Group {
                if case .ready(let image) = thumb.state(model, g.photos[0], 96) {
                    Image(nsImage: image).resizable().scaledToFill()
                } else {
                    Color.secondary.opacity(0.2)
                }
            }
            .frame(width: 40, height: 40)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 2) {
                Text("Group \(index + 1)")
                Text(g.duplicates ? "\(plural(g.photos.count, "photo")) · " + (delete > 0 ? "\(delete) to delete" : suggested > 0 ? "\(suggested) suggested to delete" : "none to delete") : g.reasons[0])
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct PhotoCell: View {
    @ObservedObject var model: AppModel
    let group: ReviewGroup
    let index: Int
    @StateObject private var loader = ImageLoader()

    var body: some View {
        let file = group.photos[index].file
        let keep = group.keep[index]
        let reason = group.reasons[index]
        let suggestDelete = !group.suggestKeep[index]
        VStack(spacing: 8) {
            Group {
                switch loader.state(model, group.photos[index], 1600) {
                case .ready(let image):
                    Image(nsImage: image).resizable().scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .opacity(keep ? 1 : 0.4)
                        .overlay { highlight }
                        .overlay(alignment: .bottomTrailing) {
                            // A filled symbol stays readable on any photo without a material behind it.
                            Image(systemName: keep ? "checkmark.circle.fill" : "trash.circle.fill")
                                .font(.largeTitle)
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, keep ? AnyShapeStyle(.tint) : AnyShapeStyle(.gray))
                                .padding(10)
                        }
                case .loading:
                    ProgressView()
                case .failed:
                    Label("Can’t show this photo", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 200)
                        .overlay { highlight }
                }
            }
            .frame(maxWidth: .infinity)
            Label(keep ? "Keep" : "Delete", systemImage: keep ? "checkmark.circle.fill" : "trash")
                .font(.headline)
                .foregroundStyle(keep ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            // The judge's suggestion, in words and an orange symbol, so it never reads as the choice itself.
            Label("Suggested: Delete", systemImage: "sparkles")
                .font(.callout)
                .foregroundStyle(.orange)
                .opacity(suggestDelete ? 1 : 0)  // keeps the captions of a group lined up
            Text(reason).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).lineLimit(3, reservesSpace: true)
        }
        .contentShape(Rectangle())
        .help(file)
        .onTapGesture { model.click(index) }
        .simultaneousGesture(TapGesture(count: 2).onEnded { model.doubleClick(index) })
        .contextMenu {
            Button(keep ? "Mark as Delete" : "Mark as Keep") { model.toggle(index) }
            Button("Quick Look") { model.quickLook(index) }
            Button("Show in Finder") { model.showInFinder(index) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Photo \(index + 1) of \(group.photos.count), \(keep ? "Keep" : "Delete")\(suggestDelete ? ", suggested to delete" : ""). \(group.judge == "gemini" ? "Gemini: " : "")\(reason)")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.toggle(index) }
        .accessibilityAction(named: "Quick Look") { model.quickLook(index) }
    }
}

extension PhotoCell {
    /// The border of the highlighted photo, as Photos marks a selected photo.
    @ViewBuilder var highlight: some View {
        if model.photo == index { RoundedRectangle(cornerRadius: 8).strokeBorder(.tint, lineWidth: 4) }
    }
}

struct ResultView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let r = model.result ?? TrashResult()
        ContentUnavailableView {
            Label("Moved \(r.moved) \(r.moved == 1 ? "Photo" : "Photos") to the Trash", systemImage: "trash")
        } description: {
            if r.skipped.isEmpty {
                Text("You can put them back from the Trash in Finder.")
            } else {
                Text(([r.stopped].compactMap { $0 } + ["Skipped \(plural(r.skipped.count, "photo")):"] + r.skipped).joined(separator: "\n"))
            }
        } actions: {
            Button("Choose Another Folder…") { model.chooseFolder() }
            Button("Quit") { NSApp.terminate(nil) }.keyboardShortcut(.defaultAction)
        }
    }
}

/// Loads one photo off the main thread and redraws its view when it is ready.
final class ImageLoader: ObservableObject {
    enum State { case loading, ready(NSImage), failed }

    @Published private var loaded: (key: String, image: NSImage?)?
    private var pending: String?

    func state(_ model: AppModel, _ m: Metrics, _ side: Int) -> State {
        let key = model.key(m, side)  // includes the folder, so a photo from an older folder never shows
        if let l = loaded, l.key == key { return l.image.map(State.ready) ?? .failed }
        if let cached = model.cached(key) { return .ready(cached) }
        guard let url = model.url(m) else { return .failed }
        if pending != key {
            pending = key
            // `url` and `key` were read here, on the main thread: the load must not read the model.
            DispatchQueue.global().async {
                let image = model.load(url, key, side)
                DispatchQueue.main.async { if self.pending == key { self.loaded = (key, image) } }  // an older load is dropped
            }
        }
        return .loading
    }
}
