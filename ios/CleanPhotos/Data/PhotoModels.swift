import Foundation
import Photos

/// 线程安全的文件大小缓存：只在真正要显示/统计大小时才查 PHAssetResource，并按修改时间与尺寸校验落盘复用。
final class AssetSizeCache: @unchecked Sendable {
    static let shared = AssetSizeCache()
    struct Info: Sendable { let bytes: Int64; let name: String?; let originalFilename: String? }
    private struct StoredEntry {
        var stamp: AssetStamp
        var info: Info
    }

    private var map: [String: StoredEntry] = [:]
    private let lock = NSLock()
    private var diskLoaded = false
    private var dirty = false
    private var persistWorkItem: DispatchWorkItem?
    private let ioQueue = DispatchQueue(label: "cleanphotos.assetfactscache.io", qos: .utility)

    private static let fileSizeSelector = NSSelectorFromString("fileSize")
    private static let cacheFileURL: URL? = FileManager.default
        .urls(for: .cachesDirectory, in: .userDomainMask)
        .first?
        .appendingPathComponent("asset_facts_v1.bin")

    static func stamp(for asset: PHAsset) -> AssetStamp {
        let modMs = Int64(((asset.modificationDate?.timeIntervalSince1970 ?? 0) * 1000).rounded())
        return AssetStamp(
            modMillis: modMs,
            pixelWidth: Int32(clamping: asset.pixelWidth),
            pixelHeight: Int32(clamping: asset.pixelHeight)
        )
    }

    func loadFromDiskIfNeeded() {
        lock.lock()
        let already = diskLoaded
        lock.unlock()
        guard !already, let url = Self.cacheFileURL else { return }
        let decoded: [String: AssetFactRecord]
        if let data = try? Data(contentsOf: url) {
            decoded = AssetFactsCacheCodec.decode(data)
        } else {
            decoded = [:]
        }
        lock.lock()
        if !diskLoaded {
            for (id, rec) in decoded where map[id] == nil {
                let stem = AssetFilenameRule.displayStem(rec.originalFilename)
                map[id] = StoredEntry(
                    stamp: rec.stamp,
                    info: Info(bytes: rec.bytes, name: stem, originalFilename: rec.originalFilename)
                )
            }
            diskLoaded = true
        }
        lock.unlock()
    }

    /// 用图库最新资产列表校验磁盘/内存缓存，剔除已改过或已删除的条目。
    func reconcile(assets: [PHAsset], pruneMissing: Bool) {
        loadFromDiskIfNeeded()
        var stamps: [(id: String, stamp: AssetStamp)] = []
        stamps.reserveCapacity(assets.count)
        for asset in assets {
            stamps.append((asset.localIdentifier, Self.stamp(for: asset)))
        }
        let validIds: Set<String>? = (pruneMissing && !assets.isEmpty) ? Set(stamps.map(\.id)) : nil

        lock.lock()
        var changed = false
        for pair in stamps {
            if let existing = map[pair.id], existing.stamp != pair.stamp {
                map.removeValue(forKey: pair.id)
                changed = true
            }
        }
        if let validIds {
            for key in Array(map.keys) where !validIds.contains(key) {
                map.removeValue(forKey: key)
                changed = true
            }
        }
        if changed {
            dirty = true
            schedulePersistLocked()
        }
        lock.unlock()
    }

    /// 一次性锁内筛选尚未缓存（或修改时间/像素尺寸已变化）的资产。
    func uncachedAssets(in items: [PhotoItem]) -> [(id: String, asset: PHAsset)] {
        loadFromDiskIfNeeded()
        var missing: [(id: String, asset: PHAsset)] = []
        lock.lock()
        for item in items {
            let s = Self.stamp(for: item.asset)
            if let entry = map[item.id], entry.stamp == s {
                continue
            }
            missing.append((item.id, item.asset))
        }
        lock.unlock()
        return missing
    }

    func bytesSnapshot() -> [String: Int64] {
        lock.lock()
        defer { lock.unlock() }
        var out: [String: Int64] = [:]
        out.reserveCapacity(map.count)
        for (id, entry) in map {
            out[id] = entry.info.bytes
        }
        return out
    }

    func screenshotNameIdsSnapshot(in ids: [String]) -> Set<String> {
        lock.lock()
        defer { lock.unlock() }
        var out = Set<String>()
        for id in ids {
            if let file = map[id]?.info.originalFilename,
               ScopeRules.filenameLooksLikeScreenshot(file) {
                out.insert(id)
            }
        }
        return out
    }

    func storeBatch(_ entries: [(id: String, stamp: AssetStamp, info: Info)]) {
        guard !entries.isEmpty else { return }
        lock.lock()
        for entry in entries {
            map[entry.id] = StoredEntry(stamp: entry.stamp, info: entry.info)
        }
        dirty = true
        schedulePersistLocked()
        lock.unlock()
    }

    func flushToDiskIfNeeded() {
        guard !PerfDryRun.on else { return }
        lock.lock()
        let shouldWrite = dirty
        persistWorkItem?.cancel()
        persistWorkItem = nil
        lock.unlock()
        guard shouldWrite else { return }
        ioQueue.async { [weak self] in
            self?.writeSnapshotToDisk()
        }
    }

    func bytes(for asset: PHAsset) -> Int64 { info(for: asset).bytes }

    /// 已经算过的大小（没算过返回 nil，不触发 PHAssetResource 查询）。
    func cachedBytes(_ id: String) -> Int64? {
        lock.lock(); defer { lock.unlock() }
        return map[id]?.info.bytes
    }

    /// 已经算过的原始文件名（含扩展名）。没算过返回 nil，不查 PHAssetResource。
    func cachedOriginalFilename(_ id: String) -> String? {
        lock.lock(); defer { lock.unlock() }
        return map[id]?.info.originalFilename
    }

    /// 已经查过的文件信息（含文件名与字节数）。没查过返回 nil，不触发 PHAssetResource 查询。
    func cachedInfo(_ id: String) -> Info? {
        lock.lock(); defer { lock.unlock() }
        return map[id]?.info
    }

    /// 异步查询文件信息，避免在主线程视图求值期间同步调用 PHAssetResource。
    func loadInfo(for asset: PHAsset) async -> Info {
        if let cached = cachedInfo(asset.localIdentifier) {
            return cached
        }
        return await Task.detached(priority: .userInitiated) {
            self.info(for: asset)
        }.value
    }

    /// 原始文件名（不含扩展名）；清理页元信息行用，和大小一次查出（PHAssetResource 在主线程上每张几毫秒）。
    func name(for asset: PHAsset) -> String? { info(for: asset).name }

    func info(for asset: PHAsset) -> Info {
        loadFromDiskIfNeeded()
        let id = asset.localIdentifier
        let s = Self.stamp(for: asset)
        lock.lock()
        if let entry = map[id], entry.stamp == s {
            lock.unlock()
            return entry.info
        }
        lock.unlock()
        let v = Self.compute(asset)
        lock.lock()
        map[id] = StoredEntry(stamp: s, info: v)
        dirty = true
        schedulePersistLocked()
        lock.unlock()
        return v
    }

    /// 后台预热（比如清理页接下来几张），不阻塞主线程。
    func prefetch(_ assets: [PHAsset]) {
        guard !assets.isEmpty else { return }
        DispatchQueue.global(qos: .utility).async {
            for a in assets {
                autoreleasepool { _ = self.info(for: a) }
            }
        }
    }

    static func compute(_ asset: PHAsset) -> Info {
        let resources = PHAssetResource.assetResources(for: asset)
        let original = resources.first?.originalFilename
        let name = AssetFilenameRule.displayStem(original)
        guard let r = resources.first(where: { $0.type == .photo || $0.type == .fullSizePhoto || $0.type == .video }) ?? resources.first else {
            return Info(bytes: 0, name: name, originalFilename: original)
        }
        // fileSize 是非公开属性：先确认还在，免得哪个系统版本去掉后 value(forKey:) 抛 NSUnknownKeyException 直接崩
        guard r.responds(to: fileSizeSelector) else { return Info(bytes: 0, name: name, originalFilename: original) }
        let bytes = (r.value(forKey: "fileSize") as? NSNumber)?.int64Value ?? 0
        return Info(bytes: bytes, name: name, originalFilename: original)
    }

    private func schedulePersistLocked() {
        guard !PerfDryRun.on else { return }
        persistWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.writeSnapshotToDisk()
        }
        persistWorkItem = item
        ioQueue.asyncAfter(deadline: .now() + 1.0, execute: item)
    }

    private func writeSnapshotToDisk() {
        guard !PerfDryRun.on, let url = Self.cacheFileURL else { return }
        lock.lock()
        guard dirty else {
            lock.unlock()
            return
        }
        var records: [String: AssetFactRecord] = [:]
        records.reserveCapacity(map.count)
        for (id, entry) in map {
            records[id] = AssetFactRecord(
                stamp: entry.stamp,
                bytes: entry.info.bytes,
                originalFilename: entry.info.originalFilename
            )
        }
        dirty = false
        lock.unlock()

        let data = AssetFactsCacheCodec.encode(records)
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }
}

struct PhotoItem: Identifiable, Hashable {
    let id: String
    let asset: PHAsset
    let creationDate: Date
    var isUnseen: Bool
    var isFavorite: Bool
    var isTrashed: Bool
    /// 视频走和照片同一套网格。时长只在视频上有意义。
    var isVideo: Bool = false
    var duration: TimeInterval = 0
    /// PHAsset.mediaSubtypes 含 .photoScreenshot。相册标题和文件名另算，不在这里。
    var systemScreenshot: Bool = false
    /// 文件大小按需取（PHAssetResource 每张要几毫秒，加载时整库算一遍会卡十几秒），结果进 AssetSizeCache。
    var byteSize: Int64 { AssetSizeCache.shared.bytes(for: asset) }

    func hash(into hasher: inout Hasher) { hasher.combine(id) }
    static func == (lhs: PhotoItem, rhs: PhotoItem) -> Bool { lhs.id == rhs.id }
}

enum SectionHeaderKind: Hashable {
    case day, month, none
}

struct PhotoDaySection: Identifiable, Hashable {
    let id: String
    let date: Date
    /// 网格上露出来的缩略图。全部不截断；那年今天默认前 8 张。
    let items: [PhotoItem]
    /// 这一组在当前过滤后的全部照片（含没画出来的），全选和进清理页用它。
    let allItems: [PhotoItem]
    /// 统计池里的张数：当前范围，还没叠「只看没看过」。
    let totalCount: Int
    /// 统计池里还没看过的张数。
    let unseenCount: Int
    /// 被 8 张上限挡住的其余照片。不截断、按月、平铺为空。
    var overflow: [PhotoItem] = []
    var header: SectionHeaderKind = .day

    var isDone: Bool { unseenCount == 0 }
    var seenCount: Int { totalCount - unseenCount }
}

/// 某一范围已经算好的列表。左右滑时邻居页直接用它，不用等停稳再重算。
struct ScopePage {
    var groups: [PhotoYearGroup]
    var flat: [PhotoItem]
    var scopeCount: Int
    var visibleCount: Int
    var visibleBytes: Int64
}

struct PhotoYearGroup: Identifiable, Hashable {
    let id: String
    let year: Int
    let days: [PhotoDaySection]
}

struct ReviewFilingReceipt: Equatable {
    let row: FilingLogRow
    let albumId: String
    let addedMembership: Bool
    let favorite: FavoriteEntry?
    let previousLog: FilingLogRow?
}

enum UndoKind: Equatable {
    case filed(ReviewFilingReceipt)
    case favorited([String])
    case unfavorited([String])
    case movedToTrash([String])
    case restored([String])
}

struct UndoBanner: Equatable, Identifiable {
    /// 撤回条存活时长（PhotoLibraryService 的计时和胶囊底部倒计时线共用）。
    static let lifetime: Double = 4
    let id = UUID()
    let kind: UndoKind
    let sampleId: String?
    /// 出现时间：胶囊被暂时藏起（拖动 / 详情）再露出时，倒计时线从剩余时间接着走，而不是重新满格。会话结束页按它算还剩多久再关。
    let shownAt = Date()
    let startedAt = ContinuousClock.now
    var duration: TimeInterval = Self.lifetime
    func canUndo(at now: ContinuousClock.Instant = .now) -> Bool {
        ReviewRules.canUndo(elapsed: startedAt.duration(to: now), duration: duration)
    }
    /// 清理页单张操作的副文案（「可释放 2.4 MB」/「9月21日 · 第 3 张」）；照片页批量没有副文案。
    var subtitle: String? = nil
    /// true = 清理页单张（主文案「已收藏」），false = 批量（「已收藏 N 张」）。
    var single: Bool = false
    /// 显式主文案（如单条压缩完成）。
    var customTitle: String? = nil
    /// 压缩撤回只恢复垃圾桶里的原片，不把清理页拉回原片。
    var keepPage: Bool = false
    /// 对比页连着下滑合成的这一条。下一次下滑还在期限内就并进同一条，并重算 4 秒。
    var burst: Bool = false
    /// 对应这次操作扣减的免费整理额度，撤回时原数退还。
    var quotaRefund: QuotaRefund? = nil

    var isAmber: Bool {
        switch kind {
        case .favorited, .unfavorited: return true
        default: return false
        }
    }
}

/// 首页排序（Android PhotoSortOrder）。
enum PhotoSortOrder: String {
    case newestFirst, oldestFirst
}
