import SwiftUI
import Photos
import AVFoundation

// MARK: - Home

struct PhotosHomeView: View {
    var body: some View {
        NavigationStack {
            List {
                Section("Delete clutter") {
                    link("Screenshots", "camera.viewfinder", info: "All screenshots, newest first.") {
                        AssetGridScreen(title: "Screenshots", loader: PhotoScanner.screenshots)
                    }
                    link("Screen recordings", "record.circle", info: nil) {
                        AssetGridScreen(title: "Screen recordings", loader: PhotoScanner.screenRecordings)
                    }
                    link("Receipts & documents", "doc.text.viewfinder", info: nil) {
                        AssetGridScreen(title: "Receipts & documents",
                                        info: "Photos of receipts, notes, whiteboards and papers, found by Apple's on-device image analysis. Usually only needed once.",
                                        loader: PhotoScanner.utilityShots)
                    }
                    link("Blurry & poor shots", "camera.metering.unknown", info: nil) {
                        AssetGridScreen(title: "Blurry & poor shots",
                                        info: "Photos with a very low quality score: blurry, dark, pocket shots. Review before deleting.",
                                        loader: PhotoScanner.poorShots)
                    }
                }

                Section("Keep the best, remove the rest") {
                    link("Exact duplicates", "square.on.square", info: nil) {
                        GroupsScreen(title: "Exact duplicates",
                                     info: "Identical copies of the same photo. The highest-resolution copy is kept.",
                                     scanner: PhotoScanner.duplicates)
                    }
                    link("Similar shots", "square.stack.3d.down.right", info: nil) {
                        GroupsScreen(title: "Similar shots",
                                     info: "Several shots of the same moment taken within two minutes. The best-looking one (or your favourite) is kept.",
                                     scanner: PhotoScanner.similar)
                    }
                    link("Burst leftovers", "square.stack", info: nil) {
                        GroupsScreen(title: "Burst leftovers",
                                     info: "Unused frames from burst shots. The frame you picked is kept.",
                                     scanner: PhotoScanner.bursts)
                    }
                }

                Section("Biggest space hogs") {
                    link("Large videos", "film", info: nil) {
                        AssetGridScreen(title: "Large videos (50 MB+)", loader: PhotoScanner.largeVideos)
                    }
                    link("Slo-mo & time-lapse", "slowmo", info: nil) {
                        AssetGridScreen(title: "Slo-mo & time-lapse", loader: PhotoScanner.slowMo)
                    }
                    link("RAW / ProRAW photos", "camera.aperture", info: nil) {
                        AssetGridScreen(title: "RAW photos",
                                        info: "RAW and ProRAW files are often 25–75 MB each.",
                                        loader: PhotoScanner.rawPhotos)
                    }
                }

                Section {
                    link("Compress videos", "arrow.down.right.and.arrow.up.left", info: nil) {
                        AssetGridScreen(title: "Compress videos",
                                        info: "Re-saves videos in efficient HEVC. 4K → 1080p often saves 60–80%. Originals are deleted only after the smaller copy is saved; slo-mo and HDR effects may be lost.",
                                        action: .compress, loader: PhotoScanner.compressibleVideos)
                    }
                    link("Live Photos → still", "livephoto.slash", info: nil) {
                        AssetGridScreen(title: "Live Photos → still",
                                        info: "Removes the 3-second video hidden in each Live Photo and keeps the photo, date, location and favourite. Album membership is not copied.",
                                        action: .liveToStill, loader: PhotoScanner.livePhotos)
                    }
                } header: {
                    Text("Shrink without deleting")
                } footer: {
                    Text("Deleted items go to Photos › Recently Deleted. Empty it there to actually free the space.")
                }
            }
            .navigationTitle("Photos & videos")
        }
    }

    private func link<D: View>(_ title: String, _ icon: String, info: String?,
                               @ViewBuilder destination: @escaping () -> D) -> some View {
        NavigationLink(destination: LazyView(destination)) {
            Label(title, systemImage: icon)
        }
    }
}

/// Builds the destination only when opened, so scans don't start early.
struct LazyView<Content: View>: View {
    let build: () -> Content
    init(_ build: @escaping () -> Content) { self.build = build }
    var body: Content { build() }
}

// MARK: - Thumbnails

struct AssetThumb: View {
    let asset: PHAsset
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Color.gray.opacity(0.15)
            if let image { Image(uiImage: image).resizable().scaledToFill() }
        }
        .task(id: asset.localIdentifier) {
            let opts = PHImageRequestOptions()
            opts.deliveryMode = .opportunistic
            opts.isNetworkAccessAllowed = true
            PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: 300, height: 300),
                                                  contentMode: .aspectFill, options: opts) { img, _ in
                if let img { DispatchQueue.main.async { self.image = img } }
            }
        }
    }
}

struct SelectableTile: View {
    let item: AssetItem
    let selected: Bool
    var keep = false

    var label: String {
        let size = Fmt.bytes(item.size)
        if keep { return "Keep • \(size)" }
        if item.note == "saves" { return "saves \(size)" }
        if let n = item.note, !n.hasPrefix("score") { return "\(n) • \(size)" }
        return size
    }

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay(AssetThumb(asset: item.asset))
            .clipped()
            .overlay(alignment: .topTrailing) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(selected ? Color.blue : Color.white)
                    .shadow(radius: 2)
                    .padding(4)
            }
            .overlay(alignment: .bottomLeading) {
                Text(label)
                    .font(.caption2).bold()
                    .padding(.horizontal, 4).padding(.vertical, 2)
                    .background(keep ? Color.green.opacity(0.85) : Color.black.opacity(0.55))
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .padding(4)
            }
            .opacity(selected ? 0.7 : 1)
    }
}

struct ActionBar: View {
    let title: String
    let enabled: Bool
    let message: String?
    var working: Double? = nil
    let action: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            if let working {
                ProgressView(value: working)
            }
            if let message {
                Text(message).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            Button(role: .destructive, action: action) {
                Text(title).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!enabled || working != nil)
        }
        .padding()
        .background(.bar)
    }
}

struct ScanProgress: View {
    let progress: Double
    var body: some View {
        VStack(spacing: 12) {
            ProgressView(value: progress)
            Text("Scanning… \(Int(progress * 100))%").font(.footnote).foregroundStyle(.secondary)
            Text("Keep the app open. Large libraries can take a few minutes.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(32)
    }
}

// MARK: - Grid screen (delete / compress / convert)

enum GridAction { case delete, liveToStill, compress }

@MainActor
final class AssetListModel: ObservableObject {
    @Published var items: [AssetItem] = []
    @Published var selected: Set<String> = []
    @Published var loading = false
    @Published var loaded = false
    @Published var progress: Double = 0
    @Published var working: Double?
    @Published var message: String?
    @Published var preset = AVAssetExportPresetHEVC1920x1080

    let action: GridAction
    private let loader: (@escaping Progress) -> [AssetItem]

    init(action: GridAction, loader: @escaping (@escaping Progress) -> [AssetItem]) {
        self.action = action
        self.loader = loader
    }

    var selectedItems: [AssetItem] { items.filter { selected.contains($0.id) } }
    var selectedSize: Int64 { selectedItems.reduce(0) { $0 + $1.size } }
    var totalSize: Int64 { items.reduce(0) { $0 + $1.size } }

    var actionTitle: String {
        let n = selected.count
        if n == 0 { return "Select items" }
        switch action {
        case .delete: return "Delete \(n) • \(Fmt.bytes(selectedSize))"
        case .liveToStill: return "Convert \(n) • save \(Fmt.bytes(selectedSize))"
        case .compress: return "Compress \(n) video(s)"
        }
    }

    func load() async {
        guard await PhotoAccess.request() else {
            message = "Photo access is off. Turn it on in Settings › Apps › Space Cleaner › Photos › Full Access."
            loaded = true
            return
        }
        loading = true
        progress = 0
        let loader = self.loader
        let result = await Task.detached(priority: .userInitiated) {
            loader { p in Task { @MainActor in self.progress = p } }
        }.value
        items = result
        selected = []
        loading = false
        loaded = true
    }

    func toggle(_ id: String) {
        if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
    }

    func perform() async {
        let chosen = selectedItems
        guard !chosen.isEmpty else { return }
        let assets = chosen.map(\.asset)
        working = 0
        defer { working = nil }
        let report: Progress = { p in Task { @MainActor in self.working = p } }

        switch action {
        case .delete:
            do {
                try await PhotoScanner.delete(assets)
                message = "Deleted \(chosen.count) item(s), about \(Fmt.bytes(selectedSize)). Empty Recently Deleted to free it."
                removeGone()
            } catch {
                message = "Nothing deleted."
            }

        case .liveToStill:
            do {
                let originals = try await PhotoScanner.liveToStill(assets, progress: report)
                guard !originals.isEmpty else { message = "Couldn't convert these photos."; return }
                do {
                    try await PhotoScanner.delete(originals)
                    message = "Converted \(originals.count) Live Photo(s). Saved about \(Fmt.bytes(selectedSize)) after emptying Recently Deleted."
                } catch {
                    message = "Still copies were saved, but the originals were kept, so you now have both. Delete the originals in Photos."
                }
                removeGone()
            } catch {
                message = "Nothing changed: \(error.localizedDescription)"
            }

        case .compress:
            let r = await PhotoScanner.compressVideos(assets, preset: preset, progress: report)
            guard !r.originals.isEmpty else {
                message = "No video got meaningfully smaller, so nothing was changed."
                return
            }
            do {
                try await PhotoScanner.delete(r.originals)
                message = "Compressed \(r.originals.count) video(s), saving about \(Fmt.bytes(r.saved))."
                    + (r.skipped > 0 ? " \(r.skipped) skipped (already small)." : "")
            } catch {
                message = "Smaller copies were saved, but the originals were kept. Delete the originals in Photos."
            }
            removeGone()
        }
    }

    /// Drops items whose asset no longer exists.
    private func removeGone() {
        let ids = items.map(\.id)
        let alive = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        var aliveIDs = Set<String>()
        alive.enumerateObjects { a, _, _ in aliveIDs.insert(a.localIdentifier) }
        items.removeAll { !aliveIDs.contains($0.id) }
        selected = selected.intersection(aliveIDs)
    }
}

struct AssetGridScreen: View {
    let title: String
    let info: String?
    @StateObject private var model: AssetListModel
    private let columns = [GridItem(.adaptive(minimum: 105), spacing: 2)]

    init(title: String, info: String? = nil, action: GridAction = .delete,
         loader: @escaping (@escaping Progress) -> [AssetItem]) {
        self.title = title
        self.info = info
        _model = StateObject(wrappedValue: AssetListModel(action: action, loader: loader))
    }

    var body: some View {
        Group {
            if model.loading {
                ScanProgress(progress: model.progress)
            } else if model.loaded && model.items.isEmpty {
                ContentUnavailableView("Nothing found", systemImage: "checkmark.circle",
                                       description: Text(model.message ?? "Nothing in this category."))
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        if let info { Text(info).font(.footnote).foregroundStyle(.secondary) }
                        Text("\(model.items.count) items • \(Fmt.bytes(model.totalSize))")
                            .font(.subheadline).bold()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                    .padding(.top, 8)

                    LazyVGrid(columns: columns, spacing: 2) {
                        ForEach(model.items) { item in
                            SelectableTile(item: item, selected: model.selected.contains(item.id))
                                .onTapGesture { model.toggle(item.id) }
                        }
                    }
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if model.action == .compress {
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Picker("Quality", selection: $model.preset) {
                            Text("1080p HEVC (biggest saving)").tag(AVAssetExportPresetHEVC1920x1080)
                            Text("Same resolution, HEVC").tag(AVAssetExportPresetHEVCHighestQuality)
                        }
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                    }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                let all = !model.items.isEmpty && model.selected.count == model.items.count
                Button(all ? "Select none" : "Select all") {
                    model.selected = all ? [] : Set(model.items.map(\.id))
                }
                .disabled(model.items.isEmpty)
            }
        }
        .safeAreaInset(edge: .bottom) {
            if !model.items.isEmpty || model.message != nil {
                ActionBar(title: model.actionTitle, enabled: !model.selected.isEmpty,
                          message: model.message, working: model.working) {
                    Task { await model.perform() }
                }
            }
        }
        .task { if !model.loaded { await model.load() } }
    }
}

// MARK: - Groups screen (duplicates / similar / bursts)

@MainActor
final class GroupsModel: ObservableObject {
    @Published var groups: [AssetGroup] = []
    @Published var selected: Set<String> = []
    @Published var progress: Double = 0
    @Published var loading = false
    @Published var scanned = false
    @Published var message: String?

    private let scanner: (@escaping Progress) -> [AssetGroup]
    init(scanner: @escaping (@escaping Progress) -> [AssetGroup]) { self.scanner = scanner }

    var allItems: [AssetItem] { groups.flatMap(\.items) }
    var selectedSize: Int64 { allItems.filter { selected.contains($0.id) }.reduce(0) { $0 + $1.size } }

    func scan() async {
        guard await PhotoAccess.request() else {
            message = "Photo access is off. Turn it on in Settings › Apps › Space Cleaner › Photos › Full Access."
            return
        }
        loading = true
        progress = 0
        let scanner = self.scanner
        let result = await Task.detached(priority: .userInitiated) {
            scanner { p in Task { @MainActor in self.progress = p } }
        }.value
        groups = result
        selected = Set(result.flatMap { $0.items.dropFirst().map(\.id) })
        loading = false
        scanned = true
    }

    func toggle(_ id: String) {
        if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
    }

    func deleteSelected() async {
        let toDelete = allItems.filter { selected.contains($0.id) }
        guard !toDelete.isEmpty else { return }
        do {
            try await PhotoScanner.delete(toDelete.map(\.asset))
            let freed = toDelete.reduce(0) { $0 + $1.size }
            groups = groups.compactMap { g in
                var g = g
                g.items.removeAll { selected.contains($0.id) }
                return g.items.count > 1 ? g : nil
            }
            selected = []
            message = "Deleted \(toDelete.count) photo(s), about \(Fmt.bytes(freed))."
        } catch {
            message = "Nothing deleted."
        }
    }
}

struct GroupsScreen: View {
    let title: String
    let info: String
    @StateObject private var model: GroupsModel
    private let columns = [GridItem(.adaptive(minimum: 105), spacing: 2)]

    init(title: String, info: String, scanner: @escaping (@escaping Progress) -> [AssetGroup]) {
        self.title = title
        self.info = info
        _model = StateObject(wrappedValue: GroupsModel(scanner: scanner))
    }

    var body: some View {
        Group {
            if model.loading {
                ScanProgress(progress: model.progress)
            } else if !model.scanned {
                VStack(spacing: 16) {
                    Image(systemName: "sparkle.magnifyingglass").font(.system(size: 48))
                    Text(info).multilineTextAlignment(.center).foregroundStyle(.secondary)
                    Button("Start scan") { Task { await model.scan() } }
                        .buttonStyle(.borderedProminent)
                    if let m = model.message { Text(m).font(.footnote).foregroundStyle(.red) }
                }
                .padding()
            } else if model.groups.isEmpty {
                ContentUnavailableView("Nothing found", systemImage: "checkmark.circle",
                                       description: Text(model.message ?? ""))
            } else {
                ScrollView {
                    Text("\(model.groups.count) groups. Green = kept. Tap any photo to change what's deleted.")
                        .font(.footnote).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal).padding(.top, 8)
                    LazyVStack(alignment: .leading, spacing: 16) {
                        ForEach(model.groups) { group in
                            LazyVGrid(columns: columns, spacing: 2) {
                                ForEach(Array(group.items.enumerated()), id: \.element.id) { index, item in
                                    SelectableTile(item: item,
                                                   selected: model.selected.contains(item.id),
                                                   keep: index == 0 && !model.selected.contains(item.id))
                                        .onTapGesture { model.toggle(item.id) }
                                }
                            }
                        }
                    }
                    .padding(.vertical)
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            if model.scanned && (!model.groups.isEmpty || model.message != nil) {
                ActionBar(title: model.selected.isEmpty ? "Select photos"
                                 : "Delete \(model.selected.count) • \(Fmt.bytes(model.selectedSize))",
                          enabled: !model.selected.isEmpty, message: model.message) {
                    Task { await model.deleteSelected() }
                }
            }
        }
    }
}
