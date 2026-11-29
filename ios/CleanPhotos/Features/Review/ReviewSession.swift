import Foundation
import SwiftUI

struct RandomDayContext: Equatable, Hashable {
    let dayKey: String
    let relativeAge: String
    let placeName: String?
    let remainingUnseenDays: Int
}

struct ReviewLaunch: Identifiable, Hashable {
    let id = UUID()
    let scope: ReviewScope
    let startPhotoId: String?
    let dayId: String?
    var customItems: [PhotoItem]? = nil
    var randomDay: RandomDayContext? = nil
}

enum ReviewPage: Identifiable, Hashable {
    case photo(PhotoItem)
    case summary(DaySummary)

    var id: String {
        switch self {
        case .photo(let p): return LedgerPage.photo(p.id).key
        case .summary(let s): return LedgerPage.summary(s.dayId).key
        }
    }
}

/// 小结插页内容（Android BuildDaySummaryUseCase）。
struct DaySummary: Hashable {
    let dayId: String
    let date: Date
    let tally: DayTally
    let month: [MonthDayState]
    let monthDone: Int
    let monthWithPhotos: Int
    let nextDayId: String?
    let nextDayCoverId: String?
    let nextDayUnseen: Int
    let cells: [DayCellState]

    var favorited: Int { tally.favorited }
    var trashed: Int { tally.trashed }
    var kept: Int { tally.kept }
    var unfavorited: Int { tally.unfavorited }
    var bytesFreed: Int64 { tally.freedBytes }
    var isLastDay: Bool { nextDayId == nil }
}

/// 清理会话的 UI 适配层：状态全部在纯 Swift 的 `ReviewSessionCore`（与 Android ReviewViewModel 同规则、有单测），
/// 这里只把 key 映射回 PhotoItem / DaySummary，并把处理结果写进 PhotoLibraryService。
@MainActor
final class ReviewSessionModel: ObservableObject {
    @Published private(set) var pages = ReviewPageList()
    @Published private(set) var index: Int = 0
    @Published private(set) var currentKey: String?

    let scope: ReviewScope
    private let minSummaryPhotos: Int
    private var core: ReviewSessionCore
    private var photosById: [String: PhotoItem]
    private weak var library: PhotoLibraryService?
    private var lastPublishedRevision = -1
    private var isHydratingFull = false
    private var pendingOps: [ReviewSessionPendingOp] = []
    private var hydrateTask: Task<Void, Never>?
    private var monthIndex: [String: [String: [String]]]?
    private var monthIndexTask: Task<Void, Never>?

    init(scope: ReviewScope, items: [PhotoItem], startIndex: Int, library: PhotoLibraryService? = nil, minSummaryPhotos: Int = ReviewRules.daySummaryMinPhotos) {
        self.scope = scope
        self.minSummaryPhotos = minSummaryPhotos
        self.library = library
        if items.count <= ReviewSessionBootstrap.eagerThreshold {
            var byId: [String: PhotoItem] = [:]; byId.reserveCapacity(items.count)
            for p in items { byId[p.id] = p }
            photosById = byId
            let ledgerPhotos = items.map { LedgerPhoto(id: $0.id, day: Self.dayKey($0.creationDate), size: 0) }
            let start = items.indices.contains(startIndex) ? items[startIndex].id : items.first?.id
            core = ReviewSessionCore(photos: ledgerPhotos, startId: start, minSummaryPhotos: minSummaryPhotos)
            publish()
        } else {
            // 首帧只建当前整天与左右邻近窗口的小账本，避免打开清理页瞬间同步遍历几千张图卡住转场起跑。
            let safeStart = items.indices.contains(startIndex) ? startIndex : 0
            let startId = items[safeStart].id
            let windowRange = ReviewSessionBootstrap.windowRange(
                count: items.count,
                startIndex: safeStart,
                dayAt: { Self.dayKey(items[$0].creationDate) }
            )
            var initialById = library?.allById ?? [:]
            for idx in windowRange {
                let p = items[idx]
                if initialById[p.id] == nil { initialById[p.id] = p }
            }
            photosById = initialById
            let windowPhotos = windowRange.map { idx in
                let p = items[idx]
                return LedgerPhoto(id: p.id, day: Self.dayKey(p.creationDate), size: 0)
            }
            core = ReviewSessionCore(photos: windowPhotos, startId: startId, minSummaryPhotos: minSummaryPhotos)
            isHydratingFull = true
            publish()

            let itemsSnapshot = items
            let knownByIdSnapshot = initialById
            hydrateTask = Task.detached(priority: .userInitiated) { [weak self] in
                var missing: [PhotoItem] = []
                var ledgerPhotos: [LedgerPhoto] = []
                ledgerPhotos.reserveCapacity(itemsSnapshot.count)
                for p in itemsSnapshot {
                    if Task.isCancelled { return }
                    if knownByIdSnapshot[p.id] == nil {
                        missing.append(p)
                    }
                    ledgerPhotos.append(LedgerPhoto(id: p.id, day: ReviewSessionModel.dayKey(p.creationDate), size: 0))
                }
                if Task.isCancelled { return }
                let fullCore = ReviewSessionCore(photos: ledgerPhotos, startId: startId, minSummaryPhotos: minSummaryPhotos)
                if Task.isCancelled { return }
                let missingSnapshot = missing
                await self?.applyFullCore(fullCore, missingItems: missingSnapshot)
            }
        }

        if let library, !library.allById.isEmpty {
            let allByIdSnapshot = library.allById
            monthIndexTask = Task.detached(priority: .utility) { [weak self] in
                var built: [String: [String: [String]]] = [:]
                for (id, item) in allByIdSnapshot {
                    if Task.isCancelled { return }
                    let day = ReviewSessionModel.dayKey(item.creationDate)
                    let month = String(day.prefix(7))
                    built[month, default: [:]][day, default: []].append(id)
                }
                if Task.isCancelled { return }
                let result = built
                await self?.applyMonthIndex(result)
            }
        }
    }

    private func applyFullCore(_ fullCore: ReviewSessionCore, missingItems: [PhotoItem]) {
        guard isHydratingFull else { return }
        for item in missingItems where photosById[item.id] == nil {
            photosById[item.id] = item
        }
        var hydrated = fullCore
        if !pendingOps.isEmpty {
            hydrated.replay(pendingOps)
            pendingOps.removeAll(keepingCapacity: false)
        }
        core = hydrated
        isHydratingFull = false
        publish(forcePagesRefresh: true)
    }

    private func applyMonthIndex(_ index: [String: [String: [String]]]) {
        self.monthIndex = index
        if core.summaryDayInPages != nil {
            publish(forceSummaryRefresh: true)
        }
    }

    deinit {
        hydrateTask?.cancel()
        monthIndexTask?.cancel()
    }

    typealias CellState = DayCellState

    var currentPhoto: PhotoItem? {
        guard pages.indices.contains(index), case .photo(let p) = pages[index] else { return nil }
        return p
    }

    var isOnSummary: Bool {
        guard pages.indices.contains(index), case .summary = pages[index] else { return false }
        return true
    }

    var isCompleted: Bool { !isHydratingFull && core.isCompleted }

    /// 「yyyy-MM-dd」（本地时区）。纯整数拼接，避免 String(format:) 走 snprintf_l。
    nonisolated static func dayKey(_ date: Date) -> String {
        // 没有拍摄时间：「未知日期」（不生成小结，与 Android DayKey.UNKNOWN 一致）
        if DayKeyRule.isUnknown(date) { return ReviewRules.unknownDay }
        let t = date.timeIntervalSinceReferenceDate
        _ = DayKeyCache.observer
        DayKeyCache.lock.lock()
        if !PerfLegacy.on, let v = DayKeyCache.map[t] { DayKeyCache.lock.unlock(); return v }
        DayKeyCache.lock.unlock()
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        let y = max(0, c.year ?? 0)
        let m = max(0, c.month ?? 0)
        let d = max(0, c.day ?? 0)
        let yStr = y >= 1000 ? "\(y)" : (y >= 100 ? "0\(y)" : (y >= 10 ? "00\(y)" : "000\(y)"))
        let mStr = m < 10 ? "0\(m)" : "\(m)"
        let dStr = d < 10 ? "0\(d)" : "\(d)"
        let v = "\(yStr)-\(mStr)-\(dStr)"
        DayKeyCache.lock.lock()
        if DayKeyCache.map.count > 50_000 { DayKeyCache.map.removeAll(keepingCapacity: true) }
        DayKeyCache.map[t] = v
        DayKeyCache.lock.unlock()
        return v
    }

    func cells(for photo: PhotoItem) -> [DayCellState] {
        core.ledger.dayCells(day: Self.dayKey(photo.creationDate), current: photo.id)
    }

    func positionInDay(_ photo: PhotoItem) -> Int {
        (core.ledger.photosOfDay(Self.dayKey(photo.creationDate)).firstIndex { $0.id == photo.id } ?? 0) + 1
    }

    @discardableResult
    func applyVertical(
        favorite: Bool,
        unfavorite: Bool,
        trash: Bool,
        library: PhotoLibraryService,
        quotaRefund: QuotaRefund? = nil
    ) -> Int {
        guard let photo = currentPhoto else { return 0 }
        let applied: Int
        let outcome: ReviewOutcome
        if favorite {
            applied = library.favorite(ids: [photo.id], showUndo: true, quotaRefund: quotaRefund)
            outcome = .favorited
        } else if unfavorite {
            applied = library.unfavorite(ids: [photo.id], showUndo: true)
            outcome = .unfavorited
        } else {
            applied = library.moveToTrash(ids: [photo.id], showUndo: true, quotaRefund: quotaRefund)
            outcome = .trashed
        }
        guard applied > 0 else { return 0 }
        library.markSeen([photo.id])
        core.act(photo.id, outcome)
        if isHydratingFull { pendingOps.append(.act(photoId: photo.id, outcome: outcome)) }
        if let next = ReviewSessionCore.photoId(of: core.currentKey) { library.markSeen([next]) }
        publish()
        return applied
    }

    func reinsert(_ photo: PhotoItem) {
        core.undo(photo.id)
        if isHydratingFull { pendingOps.append(.undo(photoId: photo.id)) }
        publish()
    }

    /// 压缩成功：当前页换成成品，不前进到下一张。
    func replaceCurrent(with photo: PhotoItem) {
        guard let current = currentPhoto, current.id != photo.id else { return }
        photosById[photo.id] = photo
        let ledgerPhoto = LedgerPhoto(id: photo.id, day: Self.dayKey(photo.creationDate), size: 0)
        core.replace(current.id, with: ledgerPhoto)
        if isHydratingFull { pendingOps.append(.replace(oldId: current.id, newPhoto: ledgerPhoto)) }
        publish()
    }

    func goNext() { move(+1) }
    func goPrevious() { move(-1) }

    private func move(_ d: Int) {
        let j = index + d
        guard core.pages.indices.contains(j) else { return }
        let key = core.pages[j].key
        core.settle(on: key)
        if isHydratingFull { pendingOps.append(.settle(key: key)) }
        publish()
    }

    // MARK: - 映射

    /// 页序只交出 ledger 的 key 列表，照片页按下标取时才映射（见 ReviewPageList）；小结页（最多一两张）在这里算好。
    /// 之前每次收藏 / 翻页都把整个会话（几千张）重新映射、拷贝一遍，正好落在松手那一帧。
    private func publish(forceSummaryRefresh: Bool = false, forcePagesRefresh: Bool = false) {
        let summaryDay = core.summaryDayInPages
        if !forcePagesRefresh && !forceSummaryRefresh && summaryDay == nil && core.pagesRevision == lastPublishedRevision {
            index = core.currentIndex ?? 0
            currentKey = core.currentKey
            return
        }
        var summaries: [String: DaySummary] = [:]
        if let summaryDay {
            var monthCache: [String: (days: [MonthDayState], done: Int, withPhotos: Int)] = [:]
            summaries[summaryDay] = buildSummary(summaryDay, library: library, monthCache: &monthCache)
        }
        pages = ReviewPageList(keys: core.pages, photos: photosById, summaries: summaries)
        lastPublishedRevision = core.pagesRevision
        index = core.currentIndex ?? 0
        currentKey = core.currentKey
    }

    private func buildSummary(_ day: String, library: PhotoLibraryService?, monthCache: inout [String: (days: [MonthDayState], done: Int, withPhotos: Int)]) -> DaySummary {
        let ledger = core.ledger
        var tally = DayTally.of(ledger, day: day)
        // 只读内存已缓存的大小，不在翻页/处理时阻塞主线程查 PHAssetResource
        tally.freedBytes = ledger.photosOfDay(day).filter { ledger.outcomes[$0.id] == .trashed }
            .reduce(Int64(0)) { $0 + (AssetSizeCache.shared.cachedBytes($1.id) ?? 0) }
        let days = ledger.daysInOrder
        let nextDay = days.firstIndex(of: day).flatMap { $0 + 1 < days.count ? days[$0 + 1] : nil }
        let nextPhotos = nextDay.map { ledger.photosOfDay($0) } ?? []
        let seen = library?.seen.seenIds ?? []
        let unseen = nextPhotos.filter { !seen.contains($0.id) && !ledger.viewed.contains($0.id) }.count
        let monthKey = String(day.prefix(7))
        let month: (days: [MonthDayState], done: Int, withPhotos: Int)
        if let m = monthCache[monthKey] { month = m } else {
            var byDay: [String: [String]] = [:]
            var processed = Set<String>()
            if let monthBucket = monthIndex?[monthKey] {
                for (dayKey, ids) in monthBucket {
                    var validIds: [String] = []
                    for id in ids {
                        if let library, library.allById[id] == nil { continue }
                        validIds.append(id)
                        if let library, library.favorites.contains(id) || library.trash.contains(id) {
                            processed.insert(id)
                        }
                    }
                    if !validIds.isEmpty { byDay[dayKey] = validIds }
                }
            } else {
                for dayKey in days where dayKey.hasPrefix(monthKey) {
                    let ids = ledger.photosOfDay(dayKey).map(\.id)
                    if !ids.isEmpty { byDay[dayKey] = ids }
                    for id in ids {
                        if (library?.favorites.contains(id) ?? false)
                            || (library?.trash.contains(id) ?? false)
                            || ledger.outcomes[id] != nil {
                            processed.insert(id)
                        }
                    }
                }
            }
            month = MonthProgressBuilder.build(monthOf: day, photosByDay: byDay, processed: processed,
                                               seen: seen.union(ledger.viewed), today: Self.dayKey(Date()))
            monthCache[monthKey] = month
        }
        let date = ledger.photosOfDay(day).first.flatMap { photosById[$0.id]?.creationDate } ?? Date()
        return DaySummary(dayId: day, date: date, tally: tally, month: month.days, monthDone: month.done,
                          monthWithPhotos: month.withPhotos, nextDayId: nextDay, nextDayCoverId: nextPhotos.first?.id,
                          nextDayUnseen: unseen, cells: ledger.dayCells(day: day, current: nil))
    }
}

/// 清理会话的页序（RandomAccessCollection）：持有 ledger key 列表 + 照片字典（写时复制，O(1) 赋值），下标访问时才映射成 ReviewPage。
/// 会话里的照片与 ledger 同源（ReviewSessionModel.init 用同一组 items 建），照片 key 总能在字典里找到。
struct ReviewPageList: RandomAccessCollection {
    private let keys: [LedgerPage]
    private let photos: [String: PhotoItem]
    private let summaries: [String: DaySummary]

    init(keys: [LedgerPage] = [], photos: [String: PhotoItem] = [:], summaries: [String: DaySummary] = [:]) {
        self.photos = photos
        self.summaries = summaries
        self.keys = keys
    }

    var startIndex: Int { 0 }
    var endIndex: Int { keys.count }
    subscript(i: Int) -> ReviewPage {
        switch keys[i] {
        case .photo(let id): return .photo(photos[id]!)
        case .summary(let d): return .summary(summaries[d]!)
        }
    }
}

enum DayKeyCache {
    nonisolated(unsafe) static var map: [TimeInterval: String] = [:]
    static let lock = NSLock()
    nonisolated(unsafe) static let observer: NSObjectProtocol = NotificationCenter.default.addObserver(
        forName: .NSSystemTimeZoneDidChange, object: nil, queue: nil) { _ in
        lock.lock(); map.removeAll(); lock.unlock()
    }
}
