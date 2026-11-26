import Photos
import SwiftUI

/// 「随机一天」整段流程宿主（单层挂载：封皮页 ↔ 清理页互不叠放，始终只有一套左缘返回手势）。
struct RandomDayFlowView: View {
    var initialCandidate: RandomDayCandidate? = nil
    var initialPlace: PlaceName? = nil
    let onClose: @MainActor @Sendable () -> Void

    @EnvironmentObject private var library: PhotoLibraryService
    @EnvironmentObject private var language: LanguageStore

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

    @State private var phase: Phase?
    @State private var browseStack = RandomDayBrowseStack<DrawnDay>()
    @State private var drawnHistory: Set<String> = []
    @State private var lastDayKey: String?
    @State private var placeTask: Task<Void, Never>?

    private var chinese: Bool { language.isChineseUI }
    private var locale: Locale { language.effectiveLocale }

    var body: some View {
        ZStack {
            DarkroomColors.room.ignoresSafeArea()
            switch phase {
            case .cover(let drawn):
                RandomDayCoverView(
                    drawn: drawn,
                    itemsById: library.allById,
                    locale: locale,
                    chinese: chinese,
                    canGoBack: browseStack.canGoBack,
                    onOpen: { openReview(drawn) },
                    onForward: { goForward() },
                    onBack: { goBack() },
                    onClose: onClose
                )
            case .review(let drawn, let launch):
                ReviewView(launch: launch, library: library) {
                    drawNew(resetStack: true)
                }
                .id(drawn.id)
                .environment(\.reviewClose, ReviewCloseAction(
                    handler: { _, _ in onClose() },
                    immediate: onClose
                ))
                .environment(\.reviewSharedEntry, false)
                .environment(\.reviewTransitioning, false)
            case .empty:
                emptyState
                    .edgeSwipeBack(enabled: true, onCommit: onClose)
            case nil:
                EmptyView()
            }
        }
        .onAppear {
            if phase == nil { startInitial() }
        }
        .onDisappear {
            placeTask?.cancel()
            placeTask = nil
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

    private func drawNew(resetStack: Bool) {
        placeTask?.cancel()
        let candidates = library.randomDayCandidates()
        var rng = SystemRandomNumberGenerator()
        guard let picked = RandomDayRules.pickNext(
            from: candidates,
            excluding: drawnHistory,
            lastDayKey: lastDayKey,
            today: Date(),
            using: &rng
        ) else {
            phase = .empty
            return
        }

        // 全部已抽过一轮时重置历史，但保留本次刚抽到的这一天避免连续撞车
        if !drawnHistory.isEmpty && candidates.allSatisfy({ drawnHistory.contains($0.dayKey) }) {
            drawnHistory.removeAll(keepingCapacity: true)
        }
        drawnHistory.insert(picked.dayKey)
        lastDayKey = picked.dayKey

        let drawn = DrawnDay(candidate: picked, place: nil)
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
}
