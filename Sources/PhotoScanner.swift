import Photos
import UIKit
import Vision
import AVFoundation
import UniformTypeIdentifiers

typealias Progress = (Double) -> Void

struct AssetItem: Identifiable {
    let id: String
    let asset: PHAsset
    /// Bytes this item would free (whole file, or just the part that would be removed).
    let size: Int64
    var note: String?

    init(_ asset: PHAsset, size: Int64? = nil, note: String? = nil) {
        self.id = asset.localIdentifier
        self.asset = asset
        self.size = size ?? PhotoScanner.fileSize(asset)
        self.note = note
    }
}

struct AssetGroup: Identifiable {
    let id = UUID()
    /// First item is the suggested keeper.
    var items: [AssetItem]
}

struct LibrarySummary {
    var photoCount = 0, videoCount = 0
    var photoBytes: Int64 = 0, videoBytes: Int64 = 0
    var screenshotCount = 0, screenshotBytes: Int64 = 0
    var recordingCount = 0, recordingBytes: Int64 = 0
    var liveCount = 0, liveVideoBytes: Int64 = 0
    var rawCount = 0, rawBytes: Int64 = 0
    var bigVideoCount = 0, bigVideoBytes: Int64 = 0
    var slowmoCount = 0, slowmoBytes: Int64 = 0
}

enum PhotoAccess {
    static func request() async -> Bool {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        return status == .authorized || status == .limited
    }
}

enum PhotoScanner {

    // MARK: - Basics

    static func fetch(_ type: PHAssetMediaType? = nil, predicate: NSPredicate? = nil,
                      ascending: Bool = false, includeBursts: Bool = false) -> [PHAsset] {
        let opts = PHFetchOptions()
        opts.predicate = predicate
        opts.includeAllBurstAssets = includeBursts
        opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: ascending)]
        let result: PHFetchResult<PHAsset>
        if let type { result = PHAsset.fetchAssets(with: type, options: opts) }
        else { result = PHAsset.fetchAssets(with: opts) }
        var out: [PHAsset] = []
        out.reserveCapacity(result.count)
        result.enumerateObjects { asset, _, _ in out.append(asset) }
        return out
    }

    static func subtype(_ s: PHAssetMediaSubtype) -> NSPredicate {
        NSPredicate(format: "(mediaSubtypes & %d) != 0", Int(s.rawValue))
    }

    static func size(of r: PHAssetResource) -> Int64 {
        (r.value(forKey: "fileSize") as? NSNumber)?.int64Value ?? 0
    }

    static func fileSize(_ asset: PHAsset) -> Int64 {
        PHAssetResource.assetResources(for: asset).reduce(0) { $0 + size(of: $1) }
    }

    static func isRaw(_ resources: [PHAssetResource]) -> Bool {
        resources.contains { UTType($0.uniformTypeIdentifier)?.conforms(to: .rawImage) == true }
    }

    static func isScreenRecording(_ resources: [PHAssetResource]) -> Bool {
        resources.first?.originalFilename.hasPrefix("RPReplay") == true
    }

    static func thumbnail(_ asset: PHAsset, side: CGFloat) -> CGImage? {
        let opts = PHImageRequestOptions()
        opts.isSynchronous = true
        opts.deliveryMode = .highQualityFormat
        opts.resizeMode = .fast
        opts.isNetworkAccessAllowed = false
        var result: CGImage?
        PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: side, height: side),
                                              contentMode: .aspectFit, options: opts) { img, _ in
            result = img?.cgImage
        }
        return result
    }

    static func resolutionLabel(_ a: PHAsset) -> String {
        let short = min(a.pixelWidth, a.pixelHeight)
        if short >= 2000 { return "4K" }
        if short >= 1000 { return "1080p" }
        if short >= 700 { return "720p" }
        return "\(short)p"
    }

    // MARK: - Overview

    static func deviceStorage() -> (total: Int64, free: Int64)? {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        guard let v = try? url.resourceValues(forKeys: [.volumeTotalCapacityKey,
                                                        .volumeAvailableCapacityForImportantUsageKey]),
              let total = v.volumeTotalCapacity,
              let free = v.volumeAvailableCapacityForImportantUsage else { return nil }
        return (Int64(total), free)
    }

    static func summary(progress: @escaping Progress) -> LibrarySummary {
        var s = LibrarySummary()
        let assets = fetch()
        let total = max(assets.count, 1)
        for (i, a) in assets.enumerated() {
            autoreleasepool {
                let res = PHAssetResource.assetResources(for: a)
                let bytes = res.reduce(0) { $0 + size(of: $1) }
                if a.mediaType == .image {
                    s.photoCount += 1; s.photoBytes += bytes
                    if a.mediaSubtypes.contains(.photoScreenshot) { s.screenshotCount += 1; s.screenshotBytes += bytes }
                    if a.mediaSubtypes.contains(.photoLive) {
                        s.liveCount += 1
                        s.liveVideoBytes += res.filter { $0.type == .pairedVideo || $0.type == .fullSizePairedVideo }
                            .reduce(0) { $0 + size(of: $1) }
                    }
                    if isRaw(res) { s.rawCount += 1; s.rawBytes += bytes }
                } else if a.mediaType == .video {
                    s.videoCount += 1; s.videoBytes += bytes
                    if isScreenRecording(res) { s.recordingCount += 1; s.recordingBytes += bytes }
                    if bytes >= 100 * 1024 * 1024 { s.bigVideoCount += 1; s.bigVideoBytes += bytes }
                    if a.mediaSubtypes.contains(.videoHighFrameRate) || a.mediaSubtypes.contains(.videoTimelapse) {
                        s.slowmoCount += 1; s.slowmoBytes += bytes
                    }
                }
            }
            if i % 50 == 0 { progress(Double(i) / Double(total)) }
        }
        progress(1)
        return s
    }

    // MARK: - Delete clutter

    static func screenshots(progress: @escaping Progress) -> [AssetItem] {
        fetch(.image, predicate: subtype(.photoScreenshot)).map { AssetItem($0) }
    }

    static func screenRecordings(progress: @escaping Progress) -> [AssetItem] {
        fetch(.video).compactMap { a in
            isScreenRecording(PHAssetResource.assetResources(for: a)) ? AssetItem(a) : nil
        }
    }

    /// Receipts, documents, whiteboards, notes: photos Apple's on-device model marks as "utility".
    static func utilityShots(progress: @escaping Progress) -> [AssetItem] {
        scoreScan(progress: progress) { score, utility in utility }
    }

    /// Blurry, dark, accidental shots with a very low aesthetic score.
    static func poorShots(progress: @escaping Progress) -> [AssetItem] {
        scoreScan(progress: progress) { score, utility in !utility && score < -0.3 }
    }

    private static func scoreScan(progress: @escaping Progress,
                                  keep: (Float, Bool) -> Bool) -> [AssetItem] {
        let assets = fetch(.image).filter { !$0.mediaSubtypes.contains(.photoScreenshot) }
        let total = max(assets.count, 1)
        var out: [AssetItem] = []
        for (i, a) in assets.enumerated() {
            autoreleasepool {
                if let r = aesthetics(a), keep(r.score, r.utility) {
                    out.append(AssetItem(a, note: String(format: "score %.2f", r.score)))
                }
            }
            if i % 20 == 0 { progress(Double(i) / Double(total)) }
        }
        progress(1)
        return out
    }

    static func aesthetics(_ asset: PHAsset) -> (score: Float, utility: Bool)? {
        guard let cg = thumbnail(asset, side: 512) else { return nil }
        let request = VNCalculateImageAestheticsScoresRequest()
        do { try VNImageRequestHandler(cgImage: cg, options: [:]).perform([request]) } catch { return nil }
        guard let obs = request.results?.first as? VNImageAestheticsScoresObservation else { return nil }
        return (obs.overallScore, obs.isUtility)
    }

    // MARK: - Big space hogs

    static func largeVideos(progress: @escaping Progress) -> [AssetItem] {
        fetch(.video).map { AssetItem($0, note: resolutionLabel($0)) }
            .filter { $0.size >= 50 * 1024 * 1024 }
            .sorted { $0.size > $1.size }
    }

    static func slowMo(progress: @escaping Progress) -> [AssetItem] {
        let p = NSCompoundPredicate(orPredicateWithSubpredicates: [subtype(.videoHighFrameRate), subtype(.videoTimelapse)])
        return fetch(.video, predicate: p).map { a in
            AssetItem(a, note: a.mediaSubtypes.contains(.videoTimelapse) ? "Time-lapse" : "Slo-mo")
        }.sorted { $0.size > $1.size }
    }

    static func rawPhotos(progress: @escaping Progress) -> [AssetItem] {
        fetch(.image).compactMap { a in
            isRaw(PHAssetResource.assetResources(for: a)) ? AssetItem(a, note: "RAW") : nil
        }.sorted { $0.size > $1.size }
    }

    // MARK: - Groups (keep the best, remove the rest)

    /// Pixel-identical copies (saved twice, forwarded back, re-downloaded).
    static func duplicates(progress: @escaping Progress) -> [AssetGroup] {
        let assets = fetch(.image)
        let total = max(assets.count, 1)
        var buckets: [String: [PHAsset]] = [:]
        for (i, a) in assets.enumerated() {
            autoreleasepool {
                if let cg = thumbnail(a, side: 64), let h = dHash(cg), h != 0 {
                    let aspect = a.pixelHeight > 0
                        ? Int((Double(a.pixelWidth) / Double(a.pixelHeight) * 50).rounded()) : 0
                    buckets["\(h)-\(aspect)", default: []].append(a)
                }
            }
            if i % 25 == 0 { progress(Double(i) / Double(total)) }
        }
        progress(1)
        return buckets.values.filter { $0.count > 1 }.map { group in
            let sorted = group.sorted { a, b in
                let pa = a.pixelWidth * a.pixelHeight, pb = b.pixelWidth * b.pixelHeight
                if pa != pb { return pa > pb }
                return (a.creationDate ?? .distantFuture) < (b.creationDate ?? .distantFuture)
            }
            return AssetGroup(items: sorted.map { AssetItem($0) })
        }.sorted { $0.items.count > $1.items.count }
    }

    /// Shots of the same scene taken within two minutes of each other. Keeps the best-looking one.
    static func similar(progress: @escaping Progress) -> [AssetGroup] {
        let assets = fetch(.image, ascending: true).filter { !$0.mediaSubtypes.contains(.photoScreenshot) }
        let total = max(assets.count, 1)
        var groups: [[PHAsset]] = []
        var current: [PHAsset] = []
        var lastPrint: VNFeaturePrintObservation?

        func flush() { if current.count > 1 { groups.append(current) }; current = [] }

        for (i, a) in assets.enumerated() {
            autoreleasepool {
                guard let cg = thumbnail(a, side: 300), let fp = featurePrint(cg) else { return }
                var close = false
                if let prev = current.last, let lp = lastPrint,
                   let d1 = prev.creationDate, let d2 = a.creationDate, d2.timeIntervalSince(d1) < 120 {
                    var distance: Float = .greatestFiniteMagnitude
                    try? fp.computeDistance(&distance, to: lp)
                    close = distance < 0.45
                }
                if !close { flush() }
                current.append(a)
                lastPrint = fp
            }
            if i % 20 == 0 { progress(Double(i) / Double(total)) }
        }
        flush()
        progress(1)
        return groups.map { AssetGroup(items: rankByQuality($0)) }
    }

    /// Leftover frames from burst shots (the picked frame is kept).
    static func bursts(progress: @escaping Progress) -> [AssetGroup] {
        let all = fetch(.image, includeBursts: true).filter { $0.burstIdentifier != nil }
        let byBurst = Dictionary(grouping: all) { $0.burstIdentifier ?? "" }
        return byBurst.values.filter { $0.count > 1 }.map { frames in
            let sorted = frames.sorted { a, b in
                func pick(_ x: PHAsset) -> Int {
                    if x.burstSelectionTypes.contains(.userPick) { return 0 }
                    if x.representsBurst { return 1 }
                    if x.burstSelectionTypes.contains(.autoPick) { return 2 }
                    return 3
                }
                return pick(a) < pick(b)
            }
            return AssetGroup(items: sorted.map { AssetItem($0) })
        }.sorted { $0.items.count > $1.items.count }
    }

    static func rankByQuality(_ assets: [PHAsset]) -> [AssetItem] {
        let scored = assets.map { a -> (PHAsset, Float) in
            (a, a.isFavorite ? 10 : (aesthetics(a)?.score ?? -1))
        }
        return scored.sorted { $0.1 > $1.1 }.map { AssetItem($0.0, note: String(format: "score %.2f", $0.1)) }
    }

    static func featurePrint(_ cg: CGImage) -> VNFeaturePrintObservation? {
        let request = VNGenerateImageFeaturePrintRequest()
        try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([request])
        return request.results?.first as? VNFeaturePrintObservation
    }

    static func dHash(_ cg: CGImage) -> UInt64? {
        let w = 9, h = 8
        var pixels = [UInt8](repeating: 0, count: w * h)
        let ok = pixels.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                      bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard ok else { return nil }
        var hash: UInt64 = 0
        for y in 0..<h {
            for x in 0..<(w - 1) {
                hash <<= 1
                if pixels[y * w + x] > pixels[y * w + x + 1] { hash |= 1 }
            }
        }
        return hash
    }

    // MARK: - Shrink without deleting

    /// Live Photos: `size` is just the hidden video part that converting would remove.
    static func livePhotos(progress: @escaping Progress) -> [AssetItem] {
        fetch(.image, predicate: subtype(.photoLive)).map { a in
            let videoBytes = PHAssetResource.assetResources(for: a)
                .filter { $0.type == .pairedVideo || $0.type == .fullSizePairedVideo }
                .reduce(0) { $0 + size(of: $1) }
            return AssetItem(a, size: videoBytes, note: "saves")
        }.filter { $0.size > 0 }
    }

    static func compressibleVideos(progress: @escaping Progress) -> [AssetItem] {
        fetch(.video).map { AssetItem($0, note: resolutionLabel($0)) }
            .filter { $0.size >= 20 * 1024 * 1024 }
            .sorted { $0.size > $1.size }
    }

    /// Saves a still copy of each Live Photo (same date, place, favorite). Returns the originals to delete.
    static func liveToStill(_ assets: [PHAsset], progress: @escaping Progress) async throws -> [PHAsset] {
        var prepared: [(PHAsset, URL)] = []
        let opts = PHAssetResourceRequestOptions()
        opts.isNetworkAccessAllowed = true
        for (i, asset) in assets.enumerated() {
            let res = PHAssetResource.assetResources(for: asset)
            guard let photo = res.first(where: { $0.type == .fullSizePhoto }) ?? res.first(where: { $0.type == .photo })
            else { continue }
            let ext = (photo.originalFilename as NSString).pathExtension
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .appendingPathExtension(ext.isEmpty ? "heic" : ext)
            do {
                try await PHAssetResourceManager.default().writeData(for: photo, toFile: url, options: opts)
                prepared.append((asset, url))
            } catch { continue }
            progress(Double(i + 1) / Double(max(assets.count, 1)))
        }
        guard !prepared.isEmpty else { return [] }
        try await PHPhotoLibrary.shared().performChanges {
            for (asset, url) in prepared {
                let req = PHAssetCreationRequest.forAsset()
                let o = PHAssetResourceCreationOptions()
                o.shouldMoveFile = true
                req.addResource(with: .photo, fileURL: url, options: o)
                req.creationDate = asset.creationDate
                req.location = asset.location
                req.isFavorite = asset.isFavorite
            }
        }
        return prepared.map(\.0)
    }

    /// Re-encodes videos to HEVC. Only keeps results that are at least 15% smaller.
    static func compressVideos(_ assets: [PHAsset], preset: String,
                               progress: @escaping Progress) async -> (originals: [PHAsset], saved: Int64, skipped: Int) {
        var made: [(PHAsset, URL)] = []
        var saved: Int64 = 0
        var skipped = 0
        for (i, asset) in assets.enumerated() {
            defer { progress(Double(i + 1) / Double(max(assets.count, 1))) }
            let opts = PHVideoRequestOptions()
            opts.isNetworkAccessAllowed = true
            opts.version = .current
            opts.deliveryMode = .highQualityFormat
            let avAsset: AVAsset? = await withCheckedContinuation { c in
                PHImageManager.default().requestAVAsset(forVideo: asset, options: opts) { a, _, _ in
                    c.resume(returning: a)
                }
            }
            guard let avAsset, let export = AVAssetExportSession(asset: avAsset, presetName: preset) else {
                skipped += 1; continue
            }
            let out = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).appendingPathExtension("mov")
            do { try await export.export(to: out, as: .mov) } catch { skipped += 1; continue }
            let newSize = Int64((try? out.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
            let oldSize = fileSize(asset)
            if newSize == 0 || Double(newSize) > Double(oldSize) * 0.85 {
                try? FileManager.default.removeItem(at: out)
                skipped += 1
                continue
            }
            made.append((asset, out))
            saved += oldSize - newSize
        }
        guard !made.isEmpty else { return ([], 0, skipped) }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                for (asset, url) in made {
                    let req = PHAssetCreationRequest.forAsset()
                    let o = PHAssetResourceCreationOptions()
                    o.shouldMoveFile = true
                    req.addResource(with: .video, fileURL: url, options: o)
                    req.creationDate = asset.creationDate
                    req.location = asset.location
                    req.isFavorite = asset.isFavorite
                }
            }
        } catch {
            return ([], 0, assets.count)
        }
        return (made.map(\.0), saved, skipped)
    }

    // MARK: - Delete

    /// iOS shows its own confirmation. Items go to "Recently Deleted".
    static func delete(_ assets: [PHAsset]) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.deleteAssets(assets as NSArray)
        }
    }
}
