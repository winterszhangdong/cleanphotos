import Combine
import Foundation
import Photos
import UIKit

struct SimilarCard: Identifiable, Equatable {
    var id: String { key }
    var key: String
    var photos: [PhotoItem]
    var recommendedId: String
    var sharpness: [String: Double]
    var earliest: Date

    static func == (lhs: SimilarCard, rhs: SimilarCard) -> Bool {
        lhs.key == rhs.key && lhs.recommendedId == rhs.recommendedId && lhs.sharpness == rhs.sharpness
            && lhs.photos.map(\.id) == rhs.photos.map(\.id)
    }
}

struct SimilarKeptUndo: Identifiable, Equatable {
    let id = UUID()
    let record: String
    let groupKey: String
    let sampleId: String
    let shownAt = Date()
}

/// 对比页这一刻在看的内容。`onList` 为假时是扫描拿掉之后留下的最后一张，底部胶囊不提交。
struct SimilarCompareDeck: Equatable {
    var sourceKey: String
    var photos: [PhotoItem]
    var marks: [String: SimilarMark]
    var recommendedId: String
    var sharpness: [String: Double]
    var onList: Bool
}

private struct RemainderHold {
    var photo: PhotoItem
    var mark: SimilarMark
}

/// 这一进程里只比对一次。切走再回来直接用上次的分组和哈希。
@MainActor
final class SimilarSession: ObservableObject {
    static let shared = SimilarSession()

    enum Phase: Equatable { case idle, comparing, ready }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var done = 0
    @Published private(set) var total = 0
    @Published private(set) var groups: [SimilarCard] = []
    @Published private(set) var marks: [String: [String: SimilarMark]] = [:]
    @Published private(set) var keptUndo: SimilarKeptUndo?
    @Published private(set) var moving = false

    /// 列表不显示不足两张的组。自己滑到只剩一张时组还在 `groups` 里，对比页继续停着。
    /// 扫描把组拿掉之后，最后一张只留在 `remainder`，不写回 `groups`。
    var listedGroups: [SimilarCard] {
        groups.filter { SimilarCompareSession.showsOnList(photoCount: $0.photos.count) }
    }

    /// 扫描拿掉、或 key 收短之后，对比页还留着的最后一张。不出现在列表上。
    @Published private var remainder: [String: RemainderHold] = [:]

    private var library: PhotoLibraryService?
    weak var entitlement: EntitlementStore?
    private var scanTask: Task<Void, Never>?
    private var libraryTick: AnyCancellable?
    private let store: SimilarHandledStore
    private var hidden: [String: SimilarCard] = [:]

    private struct TrashWatch {
        let token: UUID
        let record: String?
        let groupKey: String
        let ids: Set<String>
        let bannerId: UUID?
        var seenInTrash = false
        var bannerGone = false
    }

    private var watch: TrashWatch?
    private var watchTimeout: Task<Void, Never>?

    /// 对比页下滑已经从组里拿掉、还可能撤回的照片。
    private struct SwipeSlot {
        var photo: PhotoItem
        var mark: SimilarMark
        var groupKey: String
        var recommendedId: String
        var sharpness: [String: Double]
        var earliest: Date
        var fromRemainder: Bool = false
    }

    private var swiped: [String: SwipeSlot] = [:]

    init(store: SimilarHandledStore = .shared) {
        self.store = store
    }

    func start(_ library: PhotoLibraryService) {
        self.library = library
        if libraryTick == nil {
            libraryTick = library.objectWillChange.sink { [weak self] _ in
                Task { @MainActor in self?.syncTrashUndo() }
            }
        }
        guard scanTask == nil else { return }
        phase = .comparing
        scanTask = Task { await self.scan() }
    }

    func mark(groupKey: String, photoId: String, mark: SimilarMark) {
        if let card = groups.first(where: { $0.key == groupKey }),
           card.photos.contains(where: { $0.id == photoId }) {
            var map = marks[groupKey] ?? [:]
            guard map[photoId] != mark else { return }
            map[photoId] = mark
            marks[groupKey] = map
            return
        }
        guard mark == .keep else { return }
        let domain = domainRemainder
        guard let updated = SimilarCompareSession.keptRemainder(routeKey: groupKey, photoId: photoId, remainder: domain),
              let stored = SimilarCompareSession.remainderStored(routeKey: groupKey, remainder: domain),
              updated[stored.key]?.mark != stored.value.mark,
              var hold = remainder[stored.key] else { return }
        hold.mark = .keep
        remainder[stored.key] = hold
    }

    /// 路由上的组还在就用它；扫描换成新组时跟过去。组没了就用还留着的最后一张。
    func deck(routeKey: String) -> SimilarCompareDeck? {
        let refs = groups.map {
            SimilarGroupRef(key: $0.key, photoIds: $0.photos.map(\.id), recommendedId: $0.recommendedId)
        }
        let domain = domainRemainder
        let held = SimilarCompareSession.remainderStored(routeKey: routeKey, remainder: domain)?.value
        guard let match = SimilarCompareSession.compareMatch(
            routeKey: routeKey,
            groups: refs,
            hiddenIds: [],
            remainder: held
        ) else { return nil }
        if match.fromRemainder {
            guard let stored = SimilarCompareSession.remainderStored(routeKey: routeKey, remainder: domain),
                  let hold = remainder[stored.key],
                  hold.photo.id == stored.value.photoId else { return nil }
            return SimilarCompareDeck(
                sourceKey: routeKey,
                photos: [hold.photo],
                marks: [hold.photo.id: hold.mark],
                recommendedId: hold.photo.id,
                sharpness: [:],
                onList: false
            )
        }
        guard let card = groups.first(where: { $0.key == match.sourceKey }) else { return nil }
        let photos = card.photos.filter { match.photoIds.contains($0.id) }
        guard !photos.isEmpty else { return nil }
        return SimilarCompareDeck(
            sourceKey: card.key,
            photos: photos,
            marks: marks[card.key] ?? [:],
            recommendedId: card.recommendedId,
            sharpness: card.sharpness,
            onList: true
        )
    }

    /// 对比页下滑过阈值：眼前这一张立刻进垃圾桶，并从这一组拿掉。已经标成移走也删。
    /// 连着的下滑并进同一条撤回，4 秒从这一滑重算。底部胶囊提交是另一条，不走这里。
    @discardableResult
    func swipeTrash(groupKey: String, photoId: String, now: Date = Date()) -> Bool {
        guard !moving, let library else { return false }
        guard let cardIndex = groups.firstIndex(where: { $0.key == groupKey }),
              groups[cardIndex].photos.contains(where: { $0.id == photoId }) else {
            return trashRemainder(routeKey: groupKey, photoId: photoId, now: now)
        }
        let card = groups[cardIndex]
        var deck = SimilarCompareSession(
            photos: card.photos.map(\.id),
            marks: marks[groupKey] ?? [:],
            trashed: [],
            undo: currentBurst(at: now)
        )
        guard deck.trash(photoId, now: now, lifetime: UndoBanner.lifetime) else { return false }
        guard let photoIndex = card.photos.firstIndex(where: { $0.id == photoId }) else { return false }
        let priorRefund = currentBurstRefund(at: now) ?? .none
        let refund: QuotaRefund
        if let entitlement {
            switch entitlement.tryConsume(count: 1, now: now) {
            case .allowed(_, let r):
                refund = r
            case .insufficient(let needed, _, _):
                entitlement.presentUnlock(from: .similarCompare, reason: .quotaReached(needed: needed))
                return false
            }
        } else {
            refund = .none
        }

        let photo = card.photos[photoIndex]
        let slot = SwipeSlot(
            photo: photo,
            mark: (marks[groupKey] ?? [:])[photoId] ?? .remove,
            groupKey: card.key,
            recommendedId: card.recommendedId,
            sharpness: card.sharpness,
            earliest: card.earliest
        )
        var nextGroups = groups
        var nextMarks = marks
        var photos = card.photos
        photos.remove(at: photoIndex)
        if photos.isEmpty {
            nextGroups.remove(at: cardIndex)
            nextMarks[groupKey] = nil
        } else {
            var updated = card
            updated.photos = photos
            nextGroups[cardIndex] = updated
            nextMarks[groupKey] = deck.marks
        }
        groups = nextGroups
        marks = nextMarks
        swiped[photoId] = slot
        let moved = library.moveToTrash(ids: [photoId], showUndo: false)
        if moved != 1 {
            if refund.totalCount > 0 { entitlement?.refund(refund, now: now) }
            swiped.removeValue(forKey: photoId)
            reinsert(slot)
            return false
        }
        let mergedRefund = priorRefund.merged(with: refund)
        library.presentUndo(
            .movedToTrash(deck.undo?.ids ?? [photoId]),
            sample: photoId,
            burst: true,
            quotaRefund: mergedRefund.totalCount > 0 ? mergedRefund : nil
        )
        return true
    }

    /// 组已经不在扫描结果里。上滑只改 remainder 的标记；这里把这一张送进垃圾桶，不新建一组。
    private func trashRemainder(routeKey: String, photoId: String, now: Date) -> Bool {
        guard !moving, let library else { return false }
        let domain = domainRemainder
        guard SimilarCompareSession.trashedRemainder(routeKey: routeKey, photoId: photoId, remainder: domain) != nil,
              let stored = SimilarCompareSession.remainderStored(routeKey: routeKey, remainder: domain),
              let hold = remainder[stored.key] else { return false }
        let priorRefund = currentBurstRefund(at: now) ?? .none
        let refund: QuotaRefund
        if let entitlement {
            switch entitlement.tryConsume(count: 1, now: now) {
            case .allowed(_, let r):
                refund = r
            case .insufficient(let needed, _, _):
                entitlement.presentUnlock(from: .similarCompare, reason: .quotaReached(needed: needed))
                return false
            }
        } else {
            refund = .none
        }

        let slot = SwipeSlot(
            photo: hold.photo,
            mark: hold.mark,
            groupKey: stored.key,
            recommendedId: hold.photo.id,
            sharpness: [:],
            earliest: hold.photo.creationDate,
            fromRemainder: true
        )
        remainder.removeValue(forKey: stored.key)
        swiped[photoId] = slot
        let moved = library.moveToTrash(ids: [photoId], showUndo: false)
        if moved != 1 {
            if refund.totalCount > 0 { entitlement?.refund(refund, now: now) }
            swiped.removeValue(forKey: photoId)
            reinsert(slot)
            return false
        }
        let burst = SimilarSwipeUndo.merge(currentBurst(at: now), id: photoId, now: now, lifetime: UndoBanner.lifetime)
        let mergedRefund = priorRefund.merged(with: refund)
        library.presentUndo(
            .movedToTrash(burst.ids),
            sample: photoId,
            burst: true,
            quotaRefund: mergedRefund.totalCount > 0 ? mergedRefund : nil
        )
        return true
    }

    private var domainRemainder: [String: CompareRemainder] {
        remainder.mapValues { CompareRemainder(photoId: $0.photo.id, mark: $0.mark) }
    }

    private func currentBurst(at now: Date) -> SimilarSwipeUndo? {
        guard let banner = library?.undoBanner, banner.burst,
              case .movedToTrash(let ids) = banner.kind,
              now.timeIntervalSince(banner.shownAt) < UndoBanner.lifetime else { return nil }
        return SimilarSwipeUndo(ids: ids, shownAt: banner.shownAt)
    }

    private func currentBurstRefund(at now: Date) -> QuotaRefund? {
        guard let banner = library?.undoBanner, banner.burst,
              case .movedToTrash = banner.kind,
              now.timeIntervalSince(banner.shownAt) < UndoBanner.lifetime else { return nil }
        return banner.quotaRefund
    }

    /// 移走的进垃圾桶。留下的还有至少两张时写已处理记录，组从列表消失。
    @discardableResult
    func commit(groupKey: String, presentationScope: UnlockPresentationScope = .main) -> Bool {
        guard !moving, let library, let card = groups.first(where: { $0.key == groupKey }) else { return false }
        let map = marks[groupKey] ?? [:]
        let removeIds = card.photos.map(\.id).filter { map[$0] != .keep }
        let keepIds = Set(card.photos.map(\.id).filter { map[$0] == .keep })
        let chargeCount = library.eligibleTrashCount(for: removeIds)
        let refund: QuotaRefund
        if chargeCount > 0, let entitlement {
            switch entitlement.tryConsume(count: chargeCount) {
            case .allowed(_, let r):
                refund = r
            case .insufficient(let needed, _, _):
                entitlement.presentUnlock(from: presentationScope, reason: .quotaReached(needed: needed))
                return false
            }
        } else {
            refund = .none
        }

        moving = true
        defer { moving = false }
        if !removeIds.isEmpty {
            let moved = library.moveToTrash(
                ids: removeIds,
                showUndo: true,
                quotaRefund: refund.totalCount > 0 ? refund : nil
            )
            if moved != removeIds.count {
                if moved > 0 {
                    library.undoLast()
                } else if refund.totalCount > 0 {
                    entitlement?.refund(refund)
                }
                return false
            }
        } else if library.undoBanner?.burst == true {
            // 提交盖住还没过期的下滑撤回。没有新的移走时，这条不再留着。
            library.clearUndo()
        }
        let record = SimilarRules.handledKey(remainingIds: keepIds)
        if let record { store.add(record) }
        hidden[card.key] = card
        groups.removeAll { $0.key == card.key }
        if removeIds.isEmpty, let record {
            keptUndo = SimilarKeptUndo(record: record, groupKey: card.key, sampleId: card.photos[0].id)
        } else if !removeIds.isEmpty {
            let banner = library.undoBanner
            var trashed = Set(removeIds)
            if case .movedToTrash(let ids) = banner?.kind { trashed = Set(ids) }
            watchTimeout?.cancel()
            watch = TrashWatch(
                token: UUID(),
                record: record,
                groupKey: card.key,
                ids: trashed,
                bannerId: banner?.id
            )
        }
        return true
    }

    func undoKept() {
        guard let undo = keptUndo else { return }
        if Date().timeIntervalSince(undo.shownAt) >= UndoBanner.lifetime {
            keptUndo = nil
            return
        }
        keptUndo = nil
        store.remove(undo.record)
        restore(undo.groupKey)
    }

    func expireKept(_ id: UUID) {
        guard keptUndo?.id == id else { return }
        keptUndo = nil
    }

    private func scan() async {
        guard let library else { return }
        await waitForLibrary(library)
        guard !Task.isCancelled else { return }

        let tScan0 = CFAbsoluteTimeGetCurrent()
        let snap = library.photosOrdered
        let handled = store.records()
        let isFullAccess = library.authorization == .authorized
        let validLibraryIds: Set<String>? = isFullAccess ? Set(library.allById.keys) : nil

        // 1) 后台构筑候选集、计算资产一致性标记，并命中磁盘 dHash 缓存
        let prep = await Task.detached(priority: .userInitiated) { () -> (
            refs: [SimilarPhotoRef],
            assetById: [String: PHAsset],
            stamps: [String: AssetStamp],
            candidates: [String],
            cachedHashes: [String: UInt64],
            missingHashItems: [(id: String, asset: PHAsset)],
            byId: [String: PhotoItem]
        ) in
            var refs: [SimilarPhotoRef] = []
            refs.reserveCapacity(snap.count)
            var assetById: [String: PHAsset] = [:]
            assetById.reserveCapacity(snap.count)
            var stamps: [String: AssetStamp] = [:]
            stamps.reserveCapacity(snap.count)
            var byId: [String: PhotoItem] = [:]
            byId.reserveCapacity(snap.count)

            for photo in snap {
                byId[photo.id] = photo
                guard photo.asset.mediaType == .image, !photo.isFavorite, !photo.isTrashed else { continue }
                guard photo.creationDate.timeIntervalSince1970 > 0 else { continue }
                let w = photo.asset.pixelWidth
                let h = photo.asset.pixelHeight
                let pixels = (w > 0 && h > 0) ? Int64(w) * Int64(h) : 0
                refs.append(SimilarPhotoRef(id: photo.id, takenAt: photo.creationDate, pixelCount: pixels, byteSize: 0))
                assetById[photo.id] = photo.asset
                stamps[photo.id] = AssetSizeCache.stamp(for: photo.asset)
            }

            let candidates = Self.uniqueIds(SimilarRules.hashCandidateIds(refs))
            var candStamps: [String: AssetStamp] = [:]
            candStamps.reserveCapacity(candidates.count)
            for id in candidates {
                if let stamp = stamps[id] { candStamps[id] = stamp }
            }
            let cachedHashes = SimilarDiskCache.shared.cachedHashes(for: candStamps)
            var missingHashItems: [(id: String, asset: PHAsset)] = []
            for id in candidates where cachedHashes[id] == nil {
                if let asset = assetById[id] {
                    missingHashItems.append((id, asset))
                }
            }
            return (refs, assetById, stamps, candidates, cachedHashes, missingHashItems, byId)
        }.value
        guard !Task.isCancelled else { return }

        total = prep.candidates.count
        done = prep.cachedHashes.count

        // 2) 仅对缓存未命中的候选照片并发计算 dHash（进度每 50ms 节流刷新）
        let tHash0 = CFAbsoluteTimeGetCurrent()
        let baseHashDone = prep.cachedHashes.count
        let computedHashes = await SimilarImaging.hash(items: prep.missingHashItems) { [weak self] completed in
            let nextDone = baseHashDone + completed
            Task { @MainActor [weak self] in
                guard let self, nextDone > self.done else { return }
                self.done = min(nextDone, self.total)
            }
        }
        guard !Task.isCancelled else { return }
        let hashMs = Int((CFAbsoluteTimeGetCurrent() - tHash0) * 1000)

        // 3) 初步分组 → 先剔除已处理组 → 再查磁盘清晰度缓存
        let sharpPrep = await Task.detached(priority: .userInitiated) { () -> (
            allHashes: [String: UInt64],
            handledSets: [Set<String>],
            activePrelim: [SimilarGrouping],
            memberIds: [String],
            cachedSharp: [String: Double],
            missingSharpItems: [(id: String, asset: PHAsset)]
        ) in
            let allHashes = prep.cachedHashes.merging(computedHashes) { _, new in new }
            let handledSets = SimilarRules.parseHandledKeys(handled)
            let preliminary = SimilarRules.group(prep.refs, hashes: allHashes)
            let activePrelim = preliminary.filter {
                !SimilarRules.isSuppressed(groupIds: $0.ids, handledSets: handledSets)
            }
            let memberIds = Self.uniqueIds(activePrelim.flatMap(\.ids))
            var memberStamps: [String: AssetStamp] = [:]
            memberStamps.reserveCapacity(memberIds.count)
            for id in memberIds {
                if let stamp = prep.stamps[id] { memberStamps[id] = stamp }
            }
            let cachedSharp = SimilarDiskCache.shared.cachedSharpness(for: memberStamps)
            var missingSharpItems: [(id: String, asset: PHAsset)] = []
            for id in memberIds where cachedSharp[id] == nil {
                if let asset = prep.assetById[id] {
                    missingSharpItems.append((id, asset))
                }
            }
            return (allHashes, handledSets, activePrelim, memberIds, cachedSharp, missingSharpItems)
        }.value
        guard !Task.isCancelled else { return }

        total = prep.candidates.count + sharpPrep.memberIds.count
        done = prep.candidates.count + sharpPrep.cachedSharp.count

        // 4) 仅对未命中的未处理组成员算 512px 清晰度
        let tSharp0 = CFAbsoluteTimeGetCurrent()
        let baseSharpDone = prep.candidates.count + sharpPrep.cachedSharp.count
        let computedSharp = await SimilarImaging.sharpness(items: sharpPrep.missingSharpItems) { [weak self] completed in
            let nextDone = baseSharpDone + completed
            Task { @MainActor [weak self] in
                guard let self, nextDone > self.done else { return }
                self.done = min(nextDone, self.total)
            }
        }
        guard !Task.isCancelled else { return }
        let sharpMs = Int((CFAbsoluteTimeGetCurrent() - tSharp0) * 1000)

        // 5) 按需给清晰度与像素并列的平局成员查 byteSize，完成最终推荐分组并持久化缓存
        let finalize = await Task.detached(priority: .userInitiated) { () -> (
            grouped: [SimilarGrouping],
            tieFetchCount: Int
        ) in
            let allSharp = sharpPrep.cachedSharp.merging(computedSharp) { _, new in new }
            let cachedBytes = AssetSizeCache.shared.bytesSnapshot()
            var scored = prep.refs
            var refIndexById: [String: Int] = [:]
            refIndexById.reserveCapacity(sharpPrep.memberIds.count)
            let memberSet = Set(sharpPrep.memberIds)
            for i in scored.indices {
                let id = scored[i].id
                if let bytes = cachedBytes[id] {
                    scored[i].byteSize = bytes
                }
                if memberSet.contains(id) {
                    refIndexById[id] = i
                }
            }

            var refsById: [String: SimilarPhotoRef] = [:]
            refsById.reserveCapacity(refIndexById.count)
            for (id, idx) in refIndexById {
                refsById[id] = scored[idx]
            }

            let tieIds = SimilarRules.tieBreakerIds(
                groups: sharpPrep.activePrelim,
                refsById: refsById,
                sharpness: allSharp
            )
            var tieFetchCount = 0
            for id in tieIds where cachedBytes[id] == nil {
                guard let asset = prep.assetById[id], let idx = refIndexById[id] else { continue }
                scored[idx].byteSize = AssetSizeCache.shared.bytes(for: asset)
                tieFetchCount += 1
            }

            let grouped = SimilarRules.group(scored, hashes: sharpPrep.allHashes, sharpness: allSharp)
                .filter { !SimilarRules.isSuppressed(groupIds: $0.ids, handledSets: sharpPrep.handledSets) }

            SimilarDiskCache.shared.merge(
                hashes: computedHashes,
                sharpness: computedSharp,
                stamps: prep.stamps,
                validLibraryIds: validLibraryIds,
                pruneMissing: isFullAccess
            )

            return (grouped, tieFetchCount)
        }.value
        guard !Task.isCancelled else { return }

        done = total
        publish(finalize.grouped, photos: prep.byId)
        phase = .ready

        let totalMs = Int((CFAbsoluteTimeGetCurrent() - tScan0) * 1000)
        PerfLog.mark(
            "similarScan",
            "cand=\(prep.candidates.count) hashHit=\(prep.cachedHashes.count) hashMiss=\(prep.missingHashItems.count) hashMs=\(hashMs) members=\(sharpPrep.memberIds.count) sharpHit=\(sharpPrep.cachedSharp.count) sharpMiss=\(sharpPrep.missingSharpItems.count) sharpMs=\(sharpMs) tieBytes=\(finalize.tieFetchCount) groups=\(finalize.grouped.count) totalMs=\(totalMs)"
        )
    }

    private func waitForLibrary(_ library: PhotoLibraryService) async {
        var idleEmpty = 0
        while !Task.isCancelled {
            if library.isLoading || library.isPartial {
                idleEmpty = 0
                try? await Task.sleep(nanoseconds: 50_000_000)
                continue
            }
            if !library.photosOrdered.isEmpty { return }
            let access = library.authorization == .authorized || library.authorization == .limited
            if !access {
                try? await Task.sleep(nanoseconds: 50_000_000)
                continue
            }
            idleEmpty += 1
            if idleEmpty >= 20 { return }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
    }

    private func publish(_ grouped: [SimilarGrouping], photos: [String: PhotoItem]) {
        let previousGroups = groups
        let previousMarks = marks
        var cards: [SimilarCard] = []
        var nextMarks = previousMarks
        for group in grouped {
            let items = group.ids.compactMap { photos[$0] }
            guard items.count >= 2 else { continue }
            let card = SimilarCard(
                key: group.key,
                photos: items,
                recommendedId: group.recommendedId,
                sharpness: group.sharpness,
                earliest: group.earliest
            )
            cards.append(card)
            if nextMarks[card.key] == nil {
                let ids = items.map(\.id)
                nextMarks[card.key] = SimilarCompareSession.migratedMarks(
                    previous: previousMarks,
                    photoIds: ids,
                    recommendedId: card.recommendedId
                ) ?? Dictionary(uniqueKeysWithValues: ids.map { id in
                    (id, id == card.recommendedId ? SimilarMark.keep : .remove)
                })
            }
        }
        let live = Set(cards.map(\.key))
        nextMarks = nextMarks.filter { live.contains($0.key) }
        let previousRefs = previousGroups.map {
            SimilarGroupRef(key: $0.key, photoIds: $0.photos.map(\.id), recommendedId: $0.recommendedId)
        }
        let nextRefs = cards.map {
            SimilarGroupRef(key: $0.key, photoIds: $0.photos.map(\.id), recommendedId: $0.recommendedId)
        }
        let nextDomain = SimilarCompareSession.soleRemainder(
            previous: previousRefs,
            next: nextRefs,
            hiddenIds: Set(swiped.keys),
            marks: previousMarks,
            kept: domainRemainder
        )
        var lookup: [String: PhotoItem] = [:]
        for card in previousGroups {
            for photo in card.photos { lookup[photo.id] = photo }
        }
        for hold in remainder.values { lookup[hold.photo.id] = hold.photo }
        var nextRemainder: [String: RemainderHold] = [:]
        for (key, item) in nextDomain {
            guard let photo = lookup[item.photoId] else { continue }
            nextRemainder[key] = RemainderHold(photo: photo, mark: item.mark)
        }
        // 先写下最后一张，再换组。对比页不会在两组都空的那一帧被关掉。
        remainder = nextRemainder
        marks = nextMarks
        groups = cards
    }

    private func restore(_ key: String) {
        guard let card = hidden.removeValue(forKey: key) else { return }
        groups.removeAll { $0.key == key }
        groups.append(card)
        groups.sort { a, b in
            if a.earliest != b.earliest { return a.earliest > b.earliest }
            return a.key < b.key
        }
    }

    private func syncTrashUndo() {
        syncSwipeUndo()
        guard var watch, let library else { return }
        let trash = Set(library.trashItems.map(\.id))
        if watch.ids.allSatisfy({ trash.contains($0) }) { watch.seenInTrash = true }
        let bannerGone = watch.bannerId == nil || library.undoBanner?.id != watch.bannerId
        if bannerGone && !watch.bannerGone {
            watch.bannerGone = true
            armWatchTimeout(watch.token)
        }
        self.watch = watch
        // 见过它们进了垃圾桶、又全部离开：撤回已经生效。没见过之前不在这里判断，
        // 移走后的列表刷新是异步的，刚提交时它们还不在 trashItems 里。
        if watch.seenInTrash && watch.ids.allSatisfy({ !trash.contains($0) }) {
            undoTrashWatch()
        }
    }

    private func armWatchTimeout(_ token: UUID) {
        watchTimeout?.cancel()
        watchTimeout = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled, self.watch?.token == token, let library = self.library else { return }
            let trash = Set(library.trashItems.map(\.id))
            let pending = self.watch?.ids ?? []
            if pending.allSatisfy({ !trash.contains($0) }) {
                // 横幅已经没了，照片也不在垃圾桶列表里：包括撤回发生在列表刷新之前的情况。
                self.undoTrashWatch()
            } else if self.watch?.token == token {
                self.watch = nil
            }
        }
    }

    /// 撤回把下滑的照片移出垃圾桶时放回这一组。横幅过期或被提交盖住，则不再放回。
    private func syncSwipeUndo() {
        guard let library, !swiped.isEmpty else { return }
        let returned = swiped.keys.filter { !library.trash.contains($0) }.sorted { a, b in
            photoOrder(swiped[a]!.photo, swiped[b]!.photo)
        }
        for id in returned {
            guard let slot = swiped.removeValue(forKey: id) else { continue }
            reinsert(slot)
        }
        guard !swiped.isEmpty else { return }
        let banner = library.undoBanner
        let covered = banner == nil || banner?.burst != true
        if covered && swiped.keys.allSatisfy({ library.trash.contains($0) }) {
            swiped.removeAll()
        }
    }

    private func reinsert(_ slot: SwipeSlot) {
        if slot.fromRemainder {
            remainder[slot.groupKey] = RemainderHold(photo: slot.photo, mark: slot.mark)
            return
        }
        var next = groups
        if let idx = next.firstIndex(where: { $0.key == slot.groupKey }) {
            var card = next[idx]
            if !card.photos.contains(where: { $0.id == slot.photo.id }) {
                card.photos.append(slot.photo)
                card.photos.sort(by: photoOrder)
            }
            next[idx] = card
        } else {
            next.append(SimilarCard(
                key: slot.groupKey,
                photos: [slot.photo],
                recommendedId: slot.recommendedId,
                sharpness: slot.sharpness,
                earliest: slot.earliest
            ))
            next.sort { a, b in
                if a.earliest != b.earliest { return a.earliest > b.earliest }
                return a.key < b.key
            }
        }
        groups = next
        var map = marks[slot.groupKey] ?? [:]
        map[slot.photo.id] = slot.mark
        marks[slot.groupKey] = map
    }

    private func photoOrder(_ a: PhotoItem, _ b: PhotoItem) -> Bool {
        if a.creationDate != b.creationDate { return a.creationDate < b.creationDate }
        return a.id < b.id
    }

    private func undoTrashWatch() {
        guard let watch else { return }
        if let record = watch.record { store.remove(record) }
        let key = watch.groupKey
        self.watch = nil
        watchTimeout?.cancel()
        restore(key)
    }

    nonisolated private static func uniqueIds(_ ids: [String]) -> [String] {
        var seen = Set<String>()
        seen.reserveCapacity(ids.count)
        return ids.filter { seen.insert($0).inserted }
    }
}

/// 相似哈希与清晰度磁盘缓存（按 `AssetStamp` 校验一致性，避免重复解码）。
final class SimilarDiskCache: @unchecked Sendable {
    static let shared = SimilarDiskCache()

    private var map: [String: SimilarCacheRecord] = [:]
    private let lock = NSLock()
    private var diskLoaded = false
    private var dirty = false
    private var persistWorkItem: DispatchWorkItem?
    private let ioQueue = DispatchQueue(label: "cleanphotos.similarcache.io", qos: .utility)

    private static let cacheFileURL: URL? = FileManager.default
        .urls(for: .cachesDirectory, in: .userDomainMask)
        .first?
        .appendingPathComponent("similar_cache_v1.bin")

    func loadFromDiskIfNeeded() {
        lock.lock()
        let already = diskLoaded
        lock.unlock()
        guard !already, let url = Self.cacheFileURL else { return }
        let decoded: [String: SimilarCacheRecord]
        if let data = try? Data(contentsOf: url) {
            decoded = SimilarCacheCodec.decode(data)
        } else {
            decoded = [:]
        }
        lock.lock()
        if !diskLoaded {
            for (id, rec) in decoded where map[id] == nil {
                map[id] = rec
            }
            diskLoaded = true
        }
        lock.unlock()
    }

    func cachedHashes(for stamps: [String: AssetStamp]) -> [String: UInt64] {
        loadFromDiskIfNeeded()
        var out: [String: UInt64] = [:]
        out.reserveCapacity(stamps.count)
        lock.lock()
        var changed = false
        for (id, stamp) in stamps {
            guard let rec = map[id] else { continue }
            if rec.stamp == stamp {
                if let hash = rec.dHash { out[id] = hash }
            } else {
                map.removeValue(forKey: id)
                changed = true
            }
        }
        if changed {
            dirty = true
            schedulePersistLocked()
        }
        lock.unlock()
        return out
    }

    func cachedSharpness(for stamps: [String: AssetStamp]) -> [String: Double] {
        loadFromDiskIfNeeded()
        var out: [String: Double] = [:]
        out.reserveCapacity(stamps.count)
        lock.lock()
        var changed = false
        for (id, stamp) in stamps {
            guard let rec = map[id] else { continue }
            if rec.stamp == stamp {
                if let score = rec.sharpness { out[id] = score }
            } else {
                map.removeValue(forKey: id)
                changed = true
            }
        }
        if changed {
            dirty = true
            schedulePersistLocked()
        }
        lock.unlock()
        return out
    }

    func merge(
        hashes: [String: UInt64],
        sharpness: [String: Double],
        stamps: [String: AssetStamp],
        validLibraryIds: Set<String>?,
        pruneMissing: Bool
    ) {
        loadFromDiskIfNeeded()
        lock.lock()
        var changed = false
        for (id, hash) in hashes {
            guard let stamp = stamps[id] else { continue }
            if var rec = map[id], rec.stamp == stamp {
                if rec.dHash != hash {
                    rec.dHash = hash
                    map[id] = rec
                    changed = true
                }
            } else {
                map[id] = SimilarCacheRecord(stamp: stamp, dHash: hash, sharpness: nil)
                changed = true
            }
        }
        for (id, score) in sharpness {
            guard let stamp = stamps[id] else { continue }
            if var rec = map[id], rec.stamp == stamp {
                if rec.sharpness != score {
                    rec.sharpness = score
                    map[id] = rec
                    changed = true
                }
            } else {
                map[id] = SimilarCacheRecord(stamp: stamp, dHash: hashes[id], sharpness: score)
                changed = true
            }
        }
        if pruneMissing, let validLibraryIds, !validLibraryIds.isEmpty {
            for key in Array(map.keys) where !validLibraryIds.contains(key) {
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
        let snapshot = map
        dirty = false
        lock.unlock()

        let data = SimilarCacheCodec.encode(snapshot)
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }
}

private final class SimilarCursor: @unchecked Sendable {
    private let lock = NSLock()
    private var index = 0
    func next() -> Int {
        lock.lock()
        defer { lock.unlock() }
        let value = index
        index += 1
        return value
    }
}

private final class SimilarCancelFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }
    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }
}

private final class SimilarResultMap<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var map: [String: T]

    init(capacity: Int) {
        self.map = Dictionary(minimumCapacity: capacity)
    }

    func set(_ key: String, value: T) {
        lock.lock()
        map[key] = value
        lock.unlock()
    }

    func snapshot() -> [String: T] {
        lock.lock()
        defer { lock.unlock() }
        return map
    }
}

private final class SimilarProgressCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    private var lastNotifyTime: CFTimeInterval = 0

    func step(minInterval: CFTimeInterval = 0.05) -> Int? {
        lock.lock()
        defer { lock.unlock() }
        count += 1
        let now = CFAbsoluteTimeGetCurrent()
        if now - lastNotifyTime >= minInterval {
            lastNotifyTime = now
            return count
        }
        return nil
    }
}

/// 像素哈希和清晰度。独立 `PHImageManager` + 多核并发 + `autoreleasepool`。单张失败记成空，不让整页失败。
enum SimilarImaging {
    private nonisolated static let imageManager = PHImageManager()

    nonisolated static func hash(
        items: [(id: String, asset: PHAsset)],
        onProgress: @escaping @Sendable (Int) -> Void
    ) async -> [String: UInt64] {
        await run(items, onProgress: onProgress) { asset -> UInt64? in
            guard let image = requestHashImage(asset: asset) else { return nil }
            return SimilarPixels.dHash(image)
        }
    }

    nonisolated static func sharpness(
        items: [(id: String, asset: PHAsset)],
        onProgress: @escaping @Sendable (Int) -> Void
    ) async -> [String: Double] {
        await run(items, onProgress: onProgress) { asset -> Double? in
            guard let image = requestSharpnessImage(asset: asset) else { return nil }
            return SimilarPixels.sharpness(image)
        }
    }

    private nonisolated static func run<T: Sendable>(
        _ items: [(id: String, asset: PHAsset)],
        onProgress: @escaping @Sendable (Int) -> Void,
        work: @escaping @Sendable (PHAsset) -> T?
    ) async -> [String: T] {
        guard !items.isEmpty else { return [:] }
        let workers = SimilarRules.workerCount(
            processorCount: ProcessInfo.processInfo.activeProcessorCount,
            taskCount: items.count,
            maxWorkers: 8
        )
        let box = UncheckedBox(items)
        let cursor = SimilarCursor()
        let progress = SimilarProgressCounter()
        let cancelFlag = SimilarCancelFlag()
        let results = SimilarResultMap<T>(capacity: items.count)
        let group = DispatchGroup()
        let queue = DispatchQueue(label: "cleanphotos.similar", qos: .userInitiated, attributes: .concurrent)

        return await withTaskCancellationHandler {
            await withCheckedContinuation { (cont: CheckedContinuation<[String: T], Never>) in
                for _ in 0..<workers {
                    group.enter()
                    queue.async {
                        defer { group.leave() }
                        while !cancelFlag.isCancelled {
                            let index = cursor.next()
                            if index >= box.value.count { return }
                            let entry = box.value[index]
                            autoreleasepool {
                                if let val = work(entry.asset) {
                                    results.set(entry.id, value: val)
                                }
                            }
                            if let reported = progress.step() {
                                onProgress(reported)
                            }
                        }
                    }
                }
                group.notify(queue: DispatchQueue.global(qos: .userInitiated)) {
                    cont.resume(returning: results.snapshot())
                }
            }
        } onCancel: {
            cancelFlag.cancel()
        }
    }

    /// 三档取图计算 dHash：
    /// 1. 优先命中本地快速缩略图（256px），核对宽高比一致即刻采用；
    /// 2. 比例不一致（如正方形裁切缓存）则本地非精确下采样 96px；
    /// 3. 仍无本地原图时复用第 1 步缩略图避免触发 iCloud 下载，最后才请求网络小图。
    private nonisolated static func requestHashImage(asset: PHAsset) -> UIImage? {
        let fast = syncRequest(
            asset: asset,
            targetSize: CGSize(width: 256, height: 256),
            deliveryMode: .fastFormat,
            resizeMode: .fast,
            network: false
        )
        if let fast {
            let imgW = Double(fast.size.width * max(fast.scale, 1))
            let imgH = Double(fast.size.height * max(fast.scale, 1))
            if SimilarRules.aspectMatches(
                imageWidth: imgW,
                imageHeight: imgH,
                assetWidth: asset.pixelWidth,
                assetHeight: asset.pixelHeight
            ) {
                return fast
            }
        }
        if let hqLocal = syncRequest(
            asset: asset,
            targetSize: CGSize(width: 96, height: 96),
            deliveryMode: .highQualityFormat,
            resizeMode: .fast,
            network: false
        ) {
            return hqLocal
        }
        if let fast {
            return fast
        }
        return syncRequest(
            asset: asset,
            targetSize: CGSize(width: 96, height: 96),
            deliveryMode: .fastFormat,
            resizeMode: .fast,
            network: true
        )
    }

    private nonisolated static func requestSharpnessImage(asset: PHAsset) -> UIImage? {
        if let local = syncRequest(
            asset: asset,
            targetSize: CGSize(width: 512, height: 512),
            deliveryMode: .highQualityFormat,
            resizeMode: .fast,
            network: false
        ) {
            return local
        }
        return syncRequest(
            asset: asset,
            targetSize: CGSize(width: 512, height: 512),
            deliveryMode: .highQualityFormat,
            resizeMode: .fast,
            network: true
        )
    }

    private nonisolated static func syncRequest(
        asset: PHAsset,
        targetSize: CGSize,
        deliveryMode: PHImageRequestOptionsDeliveryMode,
        resizeMode: PHImageRequestOptionsResizeMode,
        network: Bool
    ) -> UIImage? {
        let opts = PHImageRequestOptions()
        opts.deliveryMode = deliveryMode
        opts.resizeMode = resizeMode
        opts.isNetworkAccessAllowed = network
        opts.isSynchronous = true
        var image: UIImage?
        imageManager.requestImage(
            for: asset,
            targetSize: targetSize,
            contentMode: .aspectFit,
            options: opts
        ) { img, _ in
            image = img
        }
        return image
    }
}

enum SimilarPixels {
    private static let deviceRGB = CGColorSpaceCreateDeviceRGB()
    private static let deviceGray = CGColorSpaceCreateDeviceGray()

    static func dHash(_ image: UIImage) -> UInt64? {
        guard let luma = luma9x8(image) else { return nil }
        return SimilarRules.dHash(luma: luma)
    }

    /// 长边约 512px 的灰度图。解出来比这小就用原尺寸；不到 3×3 不算。
    /// 拉普拉斯方差对旋转与镜像不变，优先直绘原始 `CGImage` 到 8-bit 灰度缓冲区。
    static func sharpness(_ image: UIImage) -> Double? {
        if let cg = image.cgImage {
            return sharpnessFromCGImage(cg)
        }
        let orientedW = max(1, Int((image.size.width * max(image.scale, 1)).rounded()))
        let orientedH = max(1, Int((image.size.height * max(image.scale, 1)).rounded()))
        let long = max(orientedW, orientedH)
        let scale = long > 512 ? 512.0 / Double(long) : 1
        let w = max(1, Int((Double(orientedW) * scale).rounded()))
        let h = max(1, Int((Double(orientedH) * scale).rounded()))
        guard w >= 3, h >= 3 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: format)
        let rendered = renderer.image { _ in
            image.draw(in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        guard let fallbackCG = rendered.cgImage else { return nil }
        return sharpnessFromCGImage(fallbackCG)
    }

    private static func sharpnessFromCGImage(_ cg: CGImage) -> Double? {
        let rawW = cg.width
        let rawH = cg.height
        let long = max(rawW, rawH)
        guard long > 0 else { return nil }
        let scale = long > 512 ? 512.0 / Double(long) : 1.0
        let w = max(1, Int((Double(rawW) * scale).rounded()))
        let h = max(1, Int((Double(rawH) * scale).rounded()))
        guard w >= 3, h >= 3 else { return nil }
        var gray = [UInt8](repeating: 0, count: w * h)
        let drew = gray.withUnsafeMutableBytes { raw -> Bool in
            guard let base = raw.baseAddress,
                  let ctx = CGContext(
                    data: base,
                    width: w,
                    height: h,
                    bitsPerComponent: 8,
                    bytesPerRow: w,
                    space: deviceGray,
                    bitmapInfo: CGImageAlphaInfo.none.rawValue
                  ) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drew else { return nil }
        return SimilarRules.laplacianVariance(luma: gray, width: w, height: h)
    }

    private static func luma9x8(_ image: UIImage) -> [Int]? {
        let width = SimilarRules.dHashWidth
        let height = SimilarRules.dHashHeight
        let cgImage: CGImage
        let orientation: ImageOrientationTransform.Orientation
        if let cg = image.cgImage {
            cgImage = cg
            orientation = mapOrientation(image.imageOrientation)
        } else {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true
            let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format)
            let rendered = renderer.image { _ in
                image.draw(in: CGRect(x: 0, y: 0, width: width, height: height))
            }
            guard let fallback = rendered.cgImage else { return nil }
            cgImage = fallback
            orientation = .up
        }

        var buf = [UInt8](repeating: 0, count: width * height * 4)
        let drew = buf.withUnsafeMutableBytes { raw -> Bool in
            guard let base = raw.baseAddress,
                  let ctx = CGContext(
                    data: base,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: width * 4,
                    space: deviceRGB,
                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
                  ) else { return false }
            ctx.interpolationQuality = .medium
            let params = ImageOrientationTransform.drawParameters(
                orientation: orientation,
                targetWidth: CGFloat(width),
                targetHeight: CGFloat(height)
            )
            ctx.concatenate(params.transform)
            ctx.draw(cgImage, in: params.drawRect)
            return true
        }
        guard drew else { return nil }
        var out: [Int] = []
        out.reserveCapacity(width * height)
        var i = 0
        while i + 2 < buf.count {
            let r = Int(buf[i])
            let g = Int(buf[i + 1])
            let b = Int(buf[i + 2])
            out.append((r * 77 + g * 150 + b * 29) >> 8)
            i += 4
        }
        return out.count == width * height ? out : nil
    }

    private static func mapOrientation(_ o: UIImage.Orientation) -> ImageOrientationTransform.Orientation {
        switch o {
        case .up: return .up
        case .down: return .down
        case .left: return .left
        case .right: return .right
        case .upMirrored: return .upMirrored
        case .downMirrored: return .downMirrored
        case .leftMirrored: return .leftMirrored
        case .rightMirrored: return .rightMirrored
        @unknown default: return .up
        }
    }
}
