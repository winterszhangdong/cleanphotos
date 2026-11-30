import Photos
import SwiftUI

/// 「随机一天」整段流程宿主。清理页盖在当天封皮上，返回时直接露出原封皮。
struct RandomDayFlowView: View {
    var initialCandidate: RandomDayCandidate? = nil
    var initialPlace: PlaceName? = nil
    var onGoToTrash: @MainActor @Sendable () -> Void = {}
    let onClose: @MainActor @Sendable () -> Void

    @EnvironmentObject private var library: PhotoLibraryService
    @EnvironmentObject private var language: LanguageStore
    @EnvironmentObject private var entitlement: EntitlementStore
    @Environment(\.compressQueue) private var compressQueue

    struct DrawnDay: Identifiable, Equatable {
        let id = UUID()
        let candidate: RandomDayCandidate
        var place: PlaceName?
    }

    private enum Phase {
        case cover(DrawnDay)
        case review(DrawnDay, ReviewLaunch)
        case empty
    }

    private struct PreparedDraw {
        let day: DrawnDay
        let resetsHistory: Bool
        let sourceVersion: UInt64
    }

    @State private var phase: Phase?
    @State private var reviewBackdrop = EdgeBackBackdrop()
    @State private var browseStack = RandomDayBrowseStack<DrawnDay>()
    @State private var preparedDraw: PreparedDraw?
    @State private var drawnHistory: Set<String> = []
    @State private var lastDayKey: String?
    @State private var placeTask: Task<Void, Never>?

    private var chinese: Bool { language.isChineseUI }
    private var locale: Locale { language.effectiveLocale }
    private var isReviewing: Bool {
        if case .review = phase { return true }
        return false
    }
    private var hasBlockingModal: Bool {
        (compressQueue?.hasActiveModal(in: .randomDay) ?? false) || entitlement.hasPresentedSheet(in: .randomDay)
    }
    private var filmDays: [DrawnDay] {
        guard let preparedDraw else { return browseStack.items }
        return browseStack.items + [preparedDraw.day]
    }

    var body: some View {
        ZStack {
            // 各页的暗底跟着页面一起滑，宿主的固定底色会遮住正在露出的首页。
            switch phase {
            case .cover(let drawn), .review(let drawn, _):
                EdgeBackParallaxHost(backdrop: reviewBackdrop) {
                    RandomDayCoverView(
                        drawn: drawn,
                        filmDays: filmDays,
                        filmIndex: browseStack.index,
                        itemsById: library.allById,
                        locale: locale,
                        chinese: chinese,
                        onOpen: { openReview(drawn) },
                        onForward: { goForward() },
                        onBack: { goBack() },
                        onClose: onClose,
                        edgeBackEnabled: !isReviewing,
                        edgeBackBlocked: { hasBlockingModal }
                    )
                }
                .task(id: drawn.id) {
                    // 先让屏外的下一天装入缩略图，真正翻到它时才记进抽签历史。
                    if !browseStack.canGoForward && preparedDraw == nil {
                        preparedDraw = prepareDraw()
                    }
                }
            case .empty:
                emptyState
                    .edgeSwipeBack(enabled: true, isBlocked: { hasBlockingModal }, onCommit: onClose)
            case nil:
                DarkroomColors.room.ignoresSafeArea()
            }

            if case .review(let drawn, let launch) = phase {
                ReviewView(launch: launch, library: library, edgeBackBackdrop: reviewBackdrop) {
                    drawNew(resetStack: true)
                }
                .id(drawn.id)
                .environment(\.reviewClose, ReviewCloseAction(
                    handler: { _, _ in returnToCover(drawn) },
                    immediate: { returnToCover(drawn) },
                    returnToPhotos: onClose,
                    goToTrash: onGoToTrash
                ))
                .environment(\.reviewSharedEntry, false)
                .environment(\.reviewTransitioning, false)
            }
        }
        .darkroomCompressOverlay(scope: .randomDay, isActive: true, hasBottomBar: false, onGoToTrash: onGoToTrash)
        .onAppear {
            if phase == nil { startInitial() }
        }
        .onDisappear {
            placeTask?.cancel()
            placeTask = nil
            compressQueue?.dismissConfirm(scope: .randomDay)
            entitlement.dismissUnlock(scope: .randomDay)
        }
    }

    private var emptyState: some View {
        EmptyStateArea {
            EmptyTitleAndBody(
                RandomDayCopy.emptyTitle(zh: chinese),
                RandomDayCopy.emptyBody(zh: chinese)
            )
            PaperButton(title: RandomDayCopy.backToPhotos(zh: chinese), action: onClose)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(DarkroomColors.room.ignoresSafeArea())
    }

    private func startInitial() {
        if let seed = initialCandidate,
           !library.photosForRandomDay(orderedIds: seed.orderedPhotoIds).isEmpty {
            drawnHistory.insert(seed.dayKey)
            lastDayKey = seed.dayKey
            let drawn = DrawnDay(candidate: seed, place: initialPlace)
            browseStack.reset(with: drawn)
            phase = .cover(drawn)
            if drawn.place == nil {
                resolvePlace(for: drawn)
            }
            return
        }
        drawNew(resetStack: true)
    }

    private func goForward() {
        if let next = browseStack.stepForward() {
            placeTask?.cancel()
            lastDayKey = next.candidate.dayKey
            phase = .cover(next)
            if next.place == nil {
                resolvePlace(for: next)
            }
            return
        }
        drawNew(resetStack: false)
    }

    private func goBack() {
        guard let prev = browseStack.stepBack() else { return }
        placeTask?.cancel()
        lastDayKey = prev.candidate.dayKey
        phase = .cover(prev)
        if prev.place == nil {
            resolvePlace(for: prev)
        }
    }

    private func prepareDraw() -> PreparedDraw? {
        let candidates = library.randomDayCandidates()
        var rng = SystemRandomNumberGenerator()
        guard let picked = RandomDayRules.pickNext(
            from: candidates,
            excluding: drawnHistory,
            lastDayKey: lastDayKey,
            today: Date(),
            using: &rng
        ) else { return nil }
        return PreparedDraw(
            day: DrawnDay(candidate: picked, place: nil),
            resetsHistory: !drawnHistory.isEmpty && candidates.allSatisfy { drawnHistory.contains($0.dayKey) },
            sourceVersion: library.sourceVersion
        )
    }

    private func drawNew(resetStack: Bool) {
        placeTask?.cancel()
        // 图库在封皮打开期间更新后重抽，保证新的日期和张数从最新图库取。
        let prepared = !resetStack && preparedDraw?.sourceVersion == library.sourceVersion ? preparedDraw : nil
        preparedDraw = nil
        guard let next = prepared ?? prepareDraw() else {
            phase = .empty
            return
        }

        // 全部已抽过一轮时重置历史，但保留本次刚抽到的这一天避免连续撞车
        if next.resetsHistory {
            drawnHistory.removeAll(keepingCapacity: true)
        }
        let drawn = next.day
        drawnHistory.insert(drawn.candidate.dayKey)
        lastDayKey = drawn.candidate.dayKey
        if resetStack {
            browseStack.reset(with: drawn)
        } else {
            browseStack.push(drawn)
        }
        phase = .cover(drawn)
        resolvePlace(for: drawn)
    }

    private func resolvePlace(for drawn: DrawnDay) {
        placeTask?.cancel()
        let assets = drawn.candidate.orderedPhotoIds.compactMap { library.allById[$0]?.asset }
        let targetId = drawn.id
        placeTask = Task {
            let resolved = await PlaceLookupService.shared.resolveDayPlace(assets: assets)
            guard !Task.isCancelled, let resolved else { return }
            await MainActor.run {
                browseStack.updateFirst(where: { $0.id == targetId }) { $0.place = resolved }
                if case .cover(var current) = phase, current.id == targetId {
                    current.place = resolved
                    phase = .cover(current)
                }
            }
        }
    }

    private func openReview(_ drawn: DrawnDay) {
        let items = library.photosForRandomDay(orderedIds: drawn.candidate.orderedPhotoIds)
        guard let first = items.first else {
            drawNew(resetStack: true)
            return
        }
        let candidates = library.randomDayCandidates()
        let otherUnseen = candidates.reduce(0) { sum, c in
            guard c.dayKey != drawn.candidate.dayKey else { return sum }
            return sum + (c.unseenCount > 0 ? 1 : 0)
        }
        let ctx = RandomDayContext(
            dayKey: drawn.candidate.dayKey,
            relativeAge: RandomDayRules.relativeAge(from: drawn.candidate.date, to: Date(), chinese: chinese),
            placeName: drawn.place?.localized(zh: chinese),
            remainingUnseenDays: otherUnseen
        )
        let launch = ReviewLaunch(
            scope: .allPhotos,
            startPhotoId: first.id,
            dayId: drawn.candidate.dayKey,
            customItems: items,
            randomDay: ctx
        )
        var tx = Transaction(animation: nil)
        tx.disablesAnimations = true
        withTransaction(tx) {
            phase = .review(drawn, launch)
        }
    }

    private func returnToCover(_ drawn: DrawnDay) {
        guard case .review(let current, _) = phase, current.id == drawn.id else { return }
        compressQueue?.dismissConfirm(scope: .randomDay)
        entitlement.dismissUnlock(scope: .randomDay)
        var tx = Transaction(animation: nil)
        tx.disablesAnimations = true
        withTransaction(tx) {
            phase = .cover(browseStack.current ?? drawn)
        }
    }
}
