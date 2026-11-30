import SwiftUI

enum AppTab: Hashable {
    case photos, favorites, trash
}

struct MainTabView: View {
    private struct RandomDayLaunch: Identifiable {
        let id = UUID()
        let initialCandidate: RandomDayCandidate?
        let initialPlace: PlaceName?
    }

    @State private var tab: AppTab = .photos
    @State private var reviewLaunch: ReviewLaunch?
    @State private var randomDayLaunch: RandomDayLaunch?
    @State private var hideTabBar = false
    @State private var dimTabBar = false
    @State private var similarCompareOpen = false
    @EnvironmentObject private var library: PhotoLibraryService
    @EnvironmentObject private var language: LanguageStore
    @EnvironmentObject private var entitlement: EntitlementStore
    @EnvironmentObject private var freedBytes: FreedBytesStore
    @Environment(\.compressQueue) private var compressQueue

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var edgeBackVisibility = EdgeBackBackdrop.shared.visibility
    /// 共享元素过渡（120Hz 原生图层 + 背景缩放）
    @StateObject private var transition = PhotoTransitionController()
    @State private var reviewSourceTab: AppTab = .photos
    @State private var screen: CGSize = .zero
    @State private var safe: EdgeInsets = EdgeInsets()
    @State private var reviewSeed: ReviewImageStore.Visual?
    @State private var preparingReview = false

    /// 网格 / 收藏 / 小结里打开清理页都走这里：先算好共享元素，再挂上清理页。
    private var launchBinding: Binding<ReviewLaunch?> {
        Binding(get: { reviewLaunch }, set: { new in
            if let new { open(new) } else { closeImmediately() }
        })
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            DarkroomColors.room.ignoresSafeArea()

            PhotoTransitionBackdropHost(motion: transition.backdrop) {
                EdgeBackParallaxHost {
                    ZStack(alignment: .bottom) {
                        DarkroomColors.room.ignoresSafeArea()

                        // 照片页留在层级里。switch 会把视图拆掉，范围、只看没看过和滚动就跟着没了。
                        PhotosView(
                            reviewLaunch: launchBinding,
                            hideTabBar: $hideTabBar,
                            dimTabBar: $dimTabBar,
                            photosVisible: tab == .photos && ((reviewLaunch == nil && randomDayLaunch == nil) || transition.isActive || edgeBackVisibility.active),
                            onOpenTrash: { tab = .trash },
                            onOpenRandomDay: { candidate, place in openRandomDay(candidate: candidate, place: place) },
                            onSimilarCompareChanged: { similarCompareOpen = $0 }
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .opacity(tab == .photos ? 1 : 0)
                        .animation(nil, value: tab)
                        .allowsHitTesting(tab == .photos && reviewLaunch == nil && randomDayLaunch == nil)
                        .accessibilityHidden(tab != .photos)

                        if tab == .favorites {
                            FavoritesView(reviewLaunch: launchBinding, onGoReview: { tab = .photos })
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .allowsHitTesting(reviewLaunch == nil)
                        }
                        if tab == .trash {
                            TrashView(dimTabBar: $dimTabBar)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .allowsHitTesting(reviewLaunch == nil)
                        }

                        if !hideTabBar {
                            DarkroomTabBar(selection: $tab, trashCount: library.trashCount)
                                // 菜单打开时导航也压在 48% 暗幕下（DockScrim）
                                .overlay {
                                    // 照片页菜单 48%；垃圾桶清空确认对话框 64%（DialogScrim）
                                    Capsule().fill(tab == .trash ? DarkroomColors.dialogScrim : DarkroomColors.menuScrim)
                                        .opacity(dimTabBar ? 1 : 0)
                                        .padding(.bottom, DarkroomDimens.navBottom - 8)
                                        .animation(.timingCurve(0.2, 0, 0, 1, duration: DarkroomMotion.short), value: dimTabBar)
                                }
                                .allowsHitTesting(!dimTabBar)
                                .padding(.bottom, 8)
                                .transition(.move(edge: .bottom).combined(with: .opacity))
                        }
                    }
                }
            }
        }
        .background {
            GeometryReader { g in
                Color.clear
                    .onAppear { screen = full(g); safe = g.safeAreaInsets }
                    .onChange(of: g.size) { _, _ in screen = full(g); safe = g.safeAreaInsets }
            }
        }
        .darkroomUnlockOverlay(scope: .main)
        .darkroomCompressOverlay(
            scope: .main,
            isActive: reviewLaunch == nil && randomDayLaunch == nil && !similarCompareOpen,
            hasBottomBar: !hideTabBar
        ) {
            tab = .trash
        }
        .animation(DarkroomMotion.menuIn, value: hideTabBar)
        .ignoresSafeArea(.keyboard)
        // 清理页仍用 fullScreenCover 承载（挂在同一层级里时网格的 UIKit 滚动视图会吞掉上层按钮的点按），
        // 但关掉系统上滑动画、背景透明：120Hz 原生飞行层与暗房幕在 cover 内驱动，网格微缩在下面同步进行。
        .fullScreenCover(item: $reviewLaunch, onDismiss: reviewDismissed) { launch in
            ZStack {
                if let payload = transition.activePayload {
                    PhotoTransitionOverlay(
                        payload: payload,
                        backdrop: transition.backdrop,
                        onFirstFrame: { token in
                            transition.handleFirstFrame(token: token)
                        },
                        onFinished: { token in
                            transition.handleFinished(token: token) {
                                present(nil)
                            }
                        }
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                }
                ReviewView(launch: launch, library: library, seed: reviewSeed)
                    .environment(\.reviewClose, ReviewCloseAction(
                        handler: { id, visual in collapse(photoId: id, visual: visual) },
                        immediate: { closeImmediately() },
                        goToTrash: {
                            tab = .trash
                            closeImmediately()
                        }
                    ))
                    .environment(\.reviewSharedEntry, transition.enteredWithSharedTransition)
                    .environment(\.reviewTransitioning, transition.isActive)
                    .environment(\.reviewStageHidden, transition.reviewStageHidden)
                    .opacity(transition.reviewOpacity)
                    .animation(
                        transition.reviewOpacityAnimated
                            ? .timingCurve(0.2, 0, 0, 1, duration: PhotoOpenTransitionRules.expandDuration)
                            : nil,
                        value: transition.reviewOpacity
                    )
                    .allowsHitTesting(!transition.isActive)
            }
            .environmentObject(library)
            .environmentObject(language)
            .environmentObject(entitlement)
            .environmentObject(freedBytes)
            .environment(\.compressQueue, compressQueue)
            .environment(\.unlockPresentationScope, .review)
            .darkroomUnlockOverlay(scope: .review)
            .reduceMotionGate()
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .presentationBackground(.clear)
        }
        .fullScreenCover(item: $randomDayLaunch) { launch in
            RandomDayFlowView(
                initialCandidate: launch.initialCandidate,
                initialPlace: launch.initialPlace,
                onGoToTrash: {
                    tab = .trash
                    var tx = Transaction(animation: nil)
                    tx.disablesAnimations = true
                    withTransaction(tx) { randomDayLaunch = nil }
                }
            ) {
                var tx = Transaction(animation: nil)
                tx.disablesAnimations = true
                withTransaction(tx) { randomDayLaunch = nil }
            }
            .environmentObject(library)
            .environmentObject(language)
            .environmentObject(entitlement)
            .environmentObject(freedBytes)
            .environment(\.compressQueue, compressQueue)
            .environment(\.unlockPresentationScope, .randomDay)
            .darkroomUnlockOverlay(scope: .randomDay)
            .reduceMotionGate()
            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            .presentationBackground(.clear)
        }
        .task { await ScreenshotHarness.runIfNeeded(tab: $tab, reviewLaunch: launchBinding, library: library) }
        .task { await ScreenshotHarness.runPart4IfNeeded(tab: $tab, library: library) }
        .task {
            // 徽标对照截图：-cpBadgeShot N 把垃圾桶数量调到 N（不足从最前面挪进来、多了按最早放进去的还原；N=0 全部还原），
            // -cpTab trash|photos|favorites 选中项。只改 App 自己的垃圾桶状态，不动系统相册。
            guard AuditHooks.enabled, UserDefaults.standard.object(forKey: "cpBadgeShot") != nil else { return }
            let want = UserDefaults.standard.integer(forKey: "cpBadgeShot")
            for _ in 0..<100 where library.visiblePhotos.isEmpty || library.isPartial { try? await Task.sleep(for: .milliseconds(100)) }
            if library.trashCount < want {
                _ = library.moveToTrash(ids: Array(library.visiblePhotos.prefix(want - library.trashCount).map(\.id)), showUndo: false)
            } else if library.trashCount > want {
                _ = library.restoreFromTrash(ids: Array(library.trashItems.prefix(library.trashCount - want).map(\.id)), showUndo: false)
            }
            switch UserDefaults.standard.string(forKey: "cpTab") {
            case "trash": tab = .trash
            case "favorites": tab = .favorites
            default: tab = .photos
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .cleanphotosHarnessTab)) { note in
            guard ScrollProbe.enabled, let name = note.object as? String else { return }
            switch name {
            case "favorites": tab = .favorites
            case "trash": tab = .trash
            default: tab = .photos
            }
        }
        .task { ScrollProbeSweep.start() }
        .onReceive(NotificationCenter.default.publisher(for: .cleanphotosHarnessReviewVideo)) { _ in
            guard AuditHooks.enabled else { return }
            Task { await openFirstVideo() }
        }
        .task {
            guard AuditHooks.enabled, ProcessInfo.processInfo.arguments.contains("-cpReviewVideo") else { return }
            await openFirstVideo()
        }
        .task {
            // 性能测量：-cpAutoSwipe N 时启动后直接打开第一张进清理页（见 ReviewView.runAutoSwipe）。
            // 等到首批补全；仍是半截图库，或没有可见照片，就不打开。普通点按仍走 open 的闸门。
            guard PerfAutoSwipe.count > 0 else { return }
            for _ in 0..<100 where library.visiblePhotos.isEmpty || library.isPartial { try? await Task.sleep(for: .milliseconds(100)) }
            guard !library.isPartial, let first = library.visiblePhotos.first else { return }
            reviewSourceTab = tab
            transition.enterImmediate()
            present(ReviewLaunch(scope: .allPhotos, startPhotoId: first.id, dayId: nil))
        }
    }

    private func full(_ g: GeometryProxy) -> CGSize {
        CGSize(width: g.size.width + g.safeAreaInsets.leading + g.safeAreaInsets.trailing,
               height: g.size.height + g.safeAreaInsets.top + g.safeAreaInsets.bottom)
    }

    /// 大图在清理页里的位置：与 ReviewView.pageContent 相同的 fit + 上下安全区居中偏移。
    private func fitRect(for id: String) -> CGRect? {
        guard let item = library.item(id: id) else { return nil }
        let fitted = ZoomClamp.fit(pixelWidth: item.asset.pixelWidth, pixelHeight: item.asset.pixelHeight, screen: screen, top: safe.top, bottom: safe.bottom)
        let cy = screen.height / 2 + fitted.centerShiftY
        return CGRect(x: (screen.width - fitted.size.width) / 2, y: cy - fitted.size.height / 2, width: fitted.size.width, height: fitted.size.height)
    }

    /// 模拟器截图：等图库补全，再打开第一段还在相册里的视频。收藏过的不在「全部」队列里，改从收藏进。
    private func openFirstVideo() async {
        for _ in 0..<100 {
            if !library.isPartial, !library.allById.isEmpty { break }
            try? await Task.sleep(for: .milliseconds(100))
        }
        guard !library.isPartial,
              let video = library.allById.values.first(where: { $0.isVideo && !$0.isTrashed }) else { return }
        let scope: ReviewScope = video.isFavorite ? .favorites : .allPhotos
        open(ReviewLaunch(scope: scope, startPhotoId: video.id, dayId: nil))
    }

    private func open(_ launch: ReviewLaunch) {
        // 首屏 240 张还没补全时不建会话，否则账本会停在这批照片上。已打开的会话也不换队列。
        guard !preparingReview, !transition.isActive,
              ReviewOpenGate.allows(partial: library.isPartial, sessionOpen: reviewLaunch != nil || randomDayLaunch != nil) else { return }
        compressQueue?.dismissConfirm(scope: .main)
        let source = tab
        let providerKey = source == .favorites ? "favorites" : "photos"
        let id = launch.startPhotoId
        let thumb = id.flatMap { PhotoOpenTransition.shared.image(for: $0, provider: providerKey) }
        let page = screen
        let box = CGSize(width: page.width, height: page.height - safe.top - safe.bottom)
        // 缩略图的环境光在封面挂载前准备好，飞行层和落地页复用同一张位图。
        preparingReview = true
        Task { @MainActor in
            defer { preparingReview = false }
            var glow: UIImage?
            if let thumb, let fit = id.flatMap({ fitRect(for: $0) }),
               !ReviewImageStore.liveGlow, ReviewMath.isLetterboxed(fit.size, in: box) {
                glow = await Task.detached(priority: .userInitiated) {
                    ReviewImageStore.makeGlow(thumb, page: page)
                }.value
            }
            guard tab == source, !transition.isActive,
                  ReviewOpenGate.allows(partial: library.isPartial, sessionOpen: reviewLaunch != nil || randomDayLaunch != nil) else { return }
            showReview(launch, source: source, providerKey: providerKey, seed: thumb.map { .init(image: $0, glow: glow) })
        }
    }

    private func showReview(_ launch: ReviewLaunch, source: AppTab, providerKey: String, seed: ReviewImageStore.Visual?) {
        reviewSourceTab = source
        reviewSeed = seed
        if reduceMotion {
            transition.enterImmediate()
            present(launch)
            return
        }
        let id = launch.startPhotoId
        let from = id.flatMap { PhotoOpenTransition.shared.frame(for: $0, provider: providerKey) }
        let to = id.flatMap { fitRect(for: $0) }
        transition.beginExpand(photoId: id, visual: seed, from: from, to: to)
        present(launch)
    }

    private func collapse(photoId: String?, visual: ReviewImageStore.Visual?) {
        if reduceMotion {
            closeImmediately()
            return
        }
        let providerKey = reviewSourceTab == .favorites ? "favorites" : "photos"
        // 此时 backdrop.scale 仍为 1.0，查询到的是未缩放的静止网格坐标。
        let to = photoId.flatMap { PhotoOpenTransition.shared.frame(for: $0, provider: providerKey) }
        let from = photoId.flatMap { fitRect(for: $0) }
        let closingVisual = visual ?? photoId
            .flatMap { PhotoOpenTransition.shared.image(for: $0, provider: providerKey) }
            .map { ReviewImageStore.Visual(image: $0, glow: nil) }
        transition.beginCollapse(photoId: photoId, visual: closingVisual, from: from, to: to)
    }

    private func openRandomDay(candidate: RandomDayCandidate? = nil, place: PlaceName? = nil) {
        guard !transition.isActive,
              ReviewOpenGate.allows(partial: library.isPartial, sessionOpen: reviewLaunch != nil || randomDayLaunch != nil) else { return }
        compressQueue?.dismissConfirm(scope: .main)
        var tx = Transaction(animation: nil)
        tx.disablesAnimations = true
        withTransaction(tx) {
            randomDayLaunch = RandomDayLaunch(initialCandidate: candidate, initialPlace: place)
        }
    }

    /// 不要系统 cover 的上滑 / 下滑动画。
    private func present(_ launch: ReviewLaunch?) {
        var tx = Transaction(animation: nil)
        tx.disablesAnimations = true
        withTransaction(tx) { reviewLaunch = launch }
    }

    private func reviewDismissed() {
        guard reviewLaunch == nil else { return }
        compressQueue?.dismissConfirm(scope: .review)
        entitlement.dismissUnlock(scope: .review)
        transition.cancel()
        reviewSeed = nil
    }

    private func closeImmediately() {
        transition.cancel()
        present(nil)
    }
}

struct DarkroomTabBar: View {
    @Binding var selection: AppTab
    var trashCount: Int

    @Environment(\.locale) private var locale

    var body: some View {
        // b-darkroom .nav：三项紧挨（无间距），各 72×36
        HStack(spacing: 0) {
            tabItem(.photos, titleKey: "tab_photos")
            tabItem(.favorites, titleKey: "tab_favorites")
            tabItem(.trash, titleKey: "tab_trash", badge: trashCount)
        }
        // 下划线单独一层（Android AppBottomBar drawBehind 层）：切换时前沿走标准曲线 280ms 先到、后沿用落定弹簧跟上（拉伸滑过去）
        .overlay(alignment: .bottomLeading) { NavIndicator(selection: selection) }
        .padding(DarkroomDimens.navPadding)
        .frame(height: DarkroomDimens.navHeight)
        .background { DarkroomGlassCapsuleBackground() }
        .padding(.bottom, DarkroomDimens.navBottom - 8)
    }

    /// .ni（= Android AppBottomBar NavItem）：72×36、底部内边距 2、标签与徽标同一行居中、间距 4；
    /// 选中下划线 16×2、圆角 1、离项底 3。徽标 .nav .badge：高 16、最小宽 16、左右 4、圆角 8、相纸白 10% 底、
    /// Plex Mono 10 / 行高 16、dim 色、无描边 —— 跟在标签后面，不是右上角角标。
    @ViewBuilder
    private func tabItem(_ tab: AppTab, titleKey: String, badge: Int = 0) -> some View {
        let on = selection == tab
        Button { selection = tab } label: {
            HStack(alignment: .center, spacing: 4) {
                (PerfLegacy.on ? Text(LocalizedStringKey(titleKey)) : Text(L10n.string(titleKey, locale: locale)))
                    .font(DarkroomType.navLabel)
                    .fontWeight(on ? .medium : .regular)
                    .foregroundStyle(on ? DarkroomColors.paper : DarkroomColors.dim)
                    // 文字颜色 280ms 标准曲线渐变（Android animateColorAsState MEDIUM / Standard）
                    .animation(DarkroomMotion.standard, value: on)
                    .lineLimit(1)
                    .fixedSize()
                if badge > 0 {
                    OdometerText(value: Int64(badge), text: "\(badge)", font: DarkroomType.navBadge, color: DarkroomColors.dim)
                        .frame(height: 16)
                        .padding(.horizontal, 4)
                        .frame(minWidth: 16, minHeight: 16)
                        .background(DarkroomColors.badgeFill, in: Capsule())
                        .fixedSize()
                }
            }
            .frame(width: DarkroomDimens.navItemWidth, height: DarkroomDimens.navItemHeight - 2)
            .padding(.bottom, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// 选中下划线 16×2、圆角 1、离项底 3。左右两条边各自动画：往右走时右沿（前沿）用标准曲线 280ms、左沿（后沿）用 Settle 弹簧
/// （0.75 / 400），往左反过来 —— 与 Android AppBottomBar 的 left / right 两个 Animatable 一致。中途再切换从当前位置接着走。
private struct NavIndicator: View {
    let selection: AppTab
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var motion: Motion?
    @State private var settled: AppTab?

    private struct Motion: Equatable {
        let fromLeft: CGFloat, fromRight: CGFloat, toLeft: CGFloat, toRight: CGFloat
        let movingRight: Bool
        let start: Date
    }

    private static let leadDuration = DarkroomMotion.medium
    /// Settle 弹簧（ζ 0.75、ω 20）0.6s 后离终点 < 0.01%，停表。
    private static let trailDuration = 0.6

    private static func left(for tab: AppTab) -> CGFloat {
        let i: CGFloat = tab == .photos ? 0 : tab == .favorites ? 1 : 2
        return i * DarkroomDimens.navItemWidth + (DarkroomDimens.navItemWidth - DarkroomDimens.navIndicatorWidth) / 2
    }

    private static func edges(_ m: Motion, at now: Date) -> (CGFloat, CGFloat) {
        let t = now.timeIntervalSince(m.start)
        let lead = CGFloat(CubicBezier.standard(min(1, max(0, t) / leadDuration)))
        let trail = CGFloat(t >= trailDuration ? 1 : SpringToken.settle.value(at: t))
        let qLeft = m.movingRight ? trail : lead
        let qRight = m.movingRight ? lead : trail
        return (m.fromLeft + (m.toLeft - m.fromLeft) * qLeft, m.fromRight + (m.toRight - m.fromRight) * qRight)
    }

    var body: some View {
        TimelineView(.animation(paused: motion == nil)) { tl in
            let (l, r): (CGFloat, CGFloat) = {
                if let m = motion { return Self.edges(m, at: tl.date) }
                let x = Self.left(for: settled ?? selection)
                return (x, x + DarkroomDimens.navIndicatorWidth)
            }()
            RoundedRectangle(cornerRadius: DarkroomDimens.navIndicatorHeight / 2)
                .fill(DarkroomColors.paper)
                .frame(width: max(0, r - l), height: DarkroomDimens.navIndicatorHeight)
                .offset(x: l)
                .padding(.bottom, 3)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: selection) { old, new in
            let now = Date()
            let (curL, curR): (CGFloat, CGFloat) = {
                if let m = motion { return Self.edges(m, at: now) }
                let x = Self.left(for: settled ?? old)
                return (x, x + DarkroomDimens.navIndicatorWidth)
            }()
            settled = new
            if reduceMotion { motion = nil; return }
            let toL = Self.left(for: new)
            let m = Motion(fromLeft: curL, fromRight: curR, toLeft: toL, toRight: toL + DarkroomDimens.navIndicatorWidth,
                           movingRight: toL > curL, start: now)
            motion = m
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.trailDuration + 0.02) {
                if motion == m { motion = nil }
            }
        }
    }
}
