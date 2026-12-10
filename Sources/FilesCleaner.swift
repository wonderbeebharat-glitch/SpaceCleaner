import SwiftUI
import CryptoKit
import UniformTypeIdentifiers

struct FileItem: Identifiable {
    let id: URL
    let name: String
    let relativePath: String
    let size: Int64
    let lastUsed: Date
    var note: String?
}

enum FileMode: String, CaseIterable, Identifiable {
    case old = "Unused"
    case large = "Large"
    case duplicates = "Duplicates"
    case junk = "Junk"
    var id: String { rawValue }

    var explanation: String {
        switch self {
        case .old: return "Files not opened or changed for the chosen period."
        case .large: return "Every file over 25 MB, biggest first."
        case .duplicates: return "Files with exactly the same contents. The oldest copy is kept."
        case .junk: return "Leftover installers, archives you've probably already extracted, partial downloads and empty files."
        }
    }
}

@MainActor
final class FilesModel: ObservableObject {
    @Published var folder: URL?
    @Published var items: [FileItem] = []
    @Published var selected: Set<URL> = []
    @Published var mode: FileMode = .old
    @Published var days = 30
    @Published var loading = false
    @Published var message: String?
    private var accessing = false

    var selectedSize: Int64 { items.filter { selected.contains($0.id) }.reduce(0) { $0 + $1.size } }
    var totalSize: Int64 { items.reduce(0) { $0 + $1.size } }

    func pick(_ url: URL) {
        if let old = folder, accessing { old.stopAccessingSecurityScopedResource() }
        accessing = url.startAccessingSecurityScopedResource()
        folder = url
        Task { await scan() }
    }

    func scan() async {
        guard let folder else { return }
        loading = true
        message = nil
        let mode = self.mode
        let cutoff = Calendar.current.date(byAdding: .day, value: -days, to: Date()) ?? Date()
        let result = await Task.detached(priority: .userInitiated) {
            FileScanner.scan(folder, mode: mode, cutoff: cutoff)
        }.value
        items = result
        selected = mode == .duplicates ? Set(result.filter { $0.note != "keep" }.map(\.id)) : []
        loading = false
        if result.isEmpty { message = "Nothing found in this folder." }
    }

    func toggle(_ id: URL) {
        if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
    }

    func deleteSelected() {
        var deleted = 0, failed = 0
        var freed: Int64 = 0
        for item in items where selected.contains(item.id) {
            do {
                try FileManager.default.removeItem(at: item.id)
                deleted += 1
                freed += item.size
            } catch {
                failed += 1
            }
        }
        items.removeAll { !FileManager.default.fileExists(atPath: $0.id.path) }
        selected = []
        message = "Deleted \(deleted) file(s), \(Fmt.bytes(freed))." + (failed > 0 ? " \(failed) couldn't be deleted." : "")
    }
}

enum FileScanner {
    struct Entry { let url: URL; let rel: String; let size: Int64; let lastUsed: Date; let modified: Date }

    static let junkExtensions: Set<String> = ["zip", "rar", "7z", "tar", "gz", "tgz", "dmg", "pkg", "exe",
                                              "msi", "apk", "ipa", "iso", "crdownload", "part", "download",
                                              "tmp", "temp", "log"]

    static func entries(_ root: URL) -> [Entry] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey, .totalFileAllocatedSizeKey,
                                      .contentAccessDateKey, .contentModificationDateKey]
        guard let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: keys,
                                                     options: [.skipsHiddenFiles]) else { return [] }
        let rootPath = root.standardizedFileURL.path
        var out: [Entry] = []
        for case let url as URL in e {
            guard let v = try? url.resourceValues(forKeys: Set(keys)), v.isRegularFile == true else { continue }
            let modified = v.contentModificationDate ?? .distantPast
            // iOS doesn't always record "last opened", so use whichever of opened/modified is newer.
            let lastUsed = max(v.contentAccessDate ?? .distantPast, modified)
            let size = Int64(v.totalFileAllocatedSize ?? v.fileSize ?? 0)
            var rel = url.standardizedFileURL.path
            if rel.hasPrefix(rootPath) { rel = String(rel.dropFirst(rootPath.count)) }
            out.append(Entry(url: url, rel: rel, size: size, lastUsed: lastUsed, modified: modified))
        }
        return out
    }

    static func item(_ e: Entry, note: String? = nil) -> FileItem {
        FileItem(id: e.url, name: e.url.lastPathComponent, relativePath: e.rel, size: e.size,
                 lastUsed: e.lastUsed, note: note)
    }

    static func scan(_ root: URL, mode: FileMode, cutoff: Date) -> [FileItem] {
        let all = entries(root)
        switch mode {
        case .old:
            return all.filter { $0.lastUsed < cutoff }.sorted { $0.size > $1.size }.map { item($0) }

        case .large:
            return all.filter { $0.size >= 25 * 1024 * 1024 }.sorted { $0.size > $1.size }.map { item($0) }

        case .junk:
            return all.compactMap { e -> FileItem? in
                let ext = e.url.pathExtension.lowercased()
                if e.size == 0 { return item(e, note: "empty") }
                if junkExtensions.contains(ext) { return item(e, note: ext) }
                return nil
            }.sorted { $0.size > $1.size }

        case .duplicates:
            var out: [FileItem] = []
            let bySize = Dictionary(grouping: all.filter { $0.size > 0 }) { $0.size }
            for (_, sameSize) in bySize where sameSize.count > 1 {
                let byHash = Dictionary(grouping: sameSize) { sha256($0.url) ?? UUID().uuidString }
                for (_, copies) in byHash where copies.count > 1 {
                    let sorted = copies.sorted { $0.modified < $1.modified }
                    out.append(item(sorted[0], note: "keep"))
                    out.append(contentsOf: sorted.dropFirst().map { item($0, note: "copy of \(sorted[0].url.lastPathComponent)") })
                }
            }
            return out
        }
    }

    static func sha256(_ url: URL) -> String? {
        guard let h = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? h.close() }
        var hasher = SHA256()
        while true {
            let chunk: Data? = autoreleasepool { try? h.read(upToCount: 1 << 20) }
            guard let chunk, !chunk.isEmpty else { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

struct FilesCleanerView: View {
    @StateObject private var model = FilesModel()
    @State private var showPicker = false
    @State private var confirmDelete = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        showPicker = true
                    } label: {
                        Label(model.folder?.lastPathComponent ?? "Choose a folder to scan", systemImage: "folder.badge.gearshape")
                    }
                    Picker("Find", selection: $model.mode) {
                        ForEach(FileMode.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: model.mode) { _, _ in Task { await model.scan() } }

                    if model.mode == .old {
                        Picker("Not used for", selection: $model.days) {
                            Text("30 days").tag(30)
                            Text("60 days").tag(60)
                            Text("90 days").tag(90)
                            Text("1 year").tag(365)
                        }
                        .onChange(of: model.days) { _, _ in Task { await model.scan() } }
                    }
                } footer: {
                    Text(model.mode.explanation + " Tip: choose \"On My iPhone\" or your Downloads folder in the Files browser. Other apps' private storage can't be reached by any iPhone app.")
                }

                if model.loading {
                    Section { ProgressView("Scanning…") }
                } else if !model.items.isEmpty {
                    Section {
                        ForEach(model.items) { item in
                            Button { model.toggle(item.id) } label: { row(item) }
                                .tint(.primary)
                        }
                    } header: {
                        Text("\(model.items.count) files • \(Fmt.bytes(model.totalSize))")
                    }
                }
            }
            .navigationTitle("Files")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Select all") { model.selected = Set(model.items.map(\.id)) }
                        .disabled(model.items.isEmpty)
                }
            }
            .safeAreaInset(edge: .bottom) {
                if model.folder != nil {
                    ActionBar(title: model.selected.isEmpty ? "Select files"
                                     : "Delete \(model.selected.count) • \(Fmt.bytes(model.selectedSize))",
                              enabled: !model.selected.isEmpty, message: model.message) {
                        confirmDelete = true
                    }
                }
            }
            .fileImporter(isPresented: $showPicker, allowedContentTypes: [.folder]) { result in
                if case .success(let url) = result { model.pick(url) }
            }
            .confirmationDialog("Delete \(model.selected.count) file(s) permanently?",
                                isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete \(Fmt.bytes(model.selectedSize))", role: .destructive) { model.deleteSelected() }
            } message: {
                Text("Files deleted here are removed right away and can't be recovered from this app.")
            }
        }
    }

    private func row(_ item: FileItem) -> some View {
        HStack {
            Image(systemName: model.selected.contains(item.id) ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(model.selected.contains(item.id) ? Color.blue : Color.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).lineLimit(1)
                Text(detail(item)).font(.caption).foregroundStyle(item.note == "keep" ? Color.green : Color.secondary).lineLimit(1)
            }
            Spacer()
            Text(Fmt.bytes(item.size)).font(.caption).monospacedDigit()
        }
    }

    private func detail(_ item: FileItem) -> String {
        var parts = [item.relativePath]
        if let n = item.note { parts.append(n == "keep" ? "kept" : n) }
        parts.append("last used \(Fmt.date.string(from: item.lastUsed))")
        return parts.joined(separator: " • ")
    }
}
