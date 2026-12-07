import SwiftUI
import Photos
import CoreImage
import os

/// 清理页（暗房）。对齐 Android `ReviewScreen` / `ReviewStage` / `ReviewStageState`：
/// - 自绘三页（上一张 / 当前 / 下一张）按 page id 放在同一个 ZStack，左右 1:1 跟手，松手 snappy 弹簧。
///   位移不写在这一页的状态上：手指和落定弹簧只改已经画好的图层，进度条和顶栏不跟着重算；
/// - 上下拖动整页（环境光 + 照片）像拎起的相纸：1 → 0.9、32pt 圆角、下滑去色压暗、上滑底部琥珀光 / 下滑暗角；
/// - 提示圆：上滑在底部、下滑在顶部；过阈值 32 → 56 实心 + 1.14 pop；
/// - 过阈值松手：离场层 250ms 飞向导航「收藏 / 垃圾桶」位置，当前页立刻换下一张（0.94 / 亮度 0.6 升起），不锁输入。
/// - 进入只留当天进度条。点一下照片才显示返回、日期、星期·时间、文件名 · 大小，再点一下收回。
///   视频播放中点一下只出返回、暂停键和进度行；日期和文件名仍等暂停。
///   左右或上下一拖就收回，松手不自动再出现。进度条不跟这面旗子走（教学期间仍按原规则藏起来）。
struct ReviewView: View {
    @EnvironmentObject private var library: PhotoLibraryService
    /// 撤回条在清理页里变化时敲这里。不走 library 的发布，底下的照片页就不会整棵重算。
    @ObservedObject private var undoPulse: UndoPulse
    @EnvironmentObject private var language: LanguageStore
    @EnvironmentObject private var entitlement: EntitlementStore
    @Environment(\.unlockPresentationScope) private var unlockScope
    @Environment(\.dismiss) private var dismiss
    @Environment(\.reviewClose) private var reviewClose
    @Environment(\.reviewSharedEntry) private var sharedEntry
    @Environment(\.reviewTransitioning) private var reviewTransitioning
    @Environment(\.reviewStageHidden) private var reviewStageHidden
    @State private var chromeVisible = true
    @State private var chromeFadeDuration = PhotoOpenTransitionRules.chromeFadeInDuration
    private let seed: ReviewImageStore.Visual?
    private let startPhotoId: String?
    private let randomDay: RandomDayContext?
    private let edgeBackBackdrop: EdgeBackBackdrop
    private let onShuffleDay: (() -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var session: ReviewSessionModel
    @StateObject private var images = ReviewImageStore()

    /// 左右 / 竖拖 / 缩放 / 提示圆 / 竖拖顶栏渐变各自独立驱动：手指移动和 120Hz 弹簧不让主视图重算，
    /// 进度条、顶栏、撤回条与静态页内容保持零重建。
    @State private var drag = ReviewDragModel()
    @State private var stageMotion = ReviewStageMotion()
    @State private var cueModel = ReviewCueModel()
    @State private var chromeAlpha = ReviewChromeAlphaModel()
    @State private var zoomedPhoto = false
    @State private var axis: DragAxis? = nil
    @State private var slop: CGFloat = 0
    /// 上滑移入垃圾桶的离场层（画在舞台里）。
    @State private var flights: [StageFlight] = []
    /// 下滑收进底片袋的飞入层：画在托盘上面，照片才看得见落进袋口。
    @State private var dockFlights: [DockFlight] = []
    /// 托盘停在命中格是为了哪一次飞入；新的手势开始或这次飞完就放开。
    @State private var dockHoldFlightId: UUID?
    /// 归入相册要等 PhotoKit 写完才换页。这期间照片已经飞向袋口，舞台上这一页先藏起来，不留在松手的位置。
    @State private var filingHiddenPageId: String?
    @State private var entry: EntryAnim?
    /// 撤回飞回的起点（整页中心相对屏幕中心）和起始缩放：垃圾桶是顶部的小点，底片袋是袋口那张小相纸。
    @State private var lastActed: (photo: PhotoItem, kind: ExitKind, target: CGPoint, scale: CGFloat)?
    /// 撤回飞回时被让位的那一页：随飞回前 30% 减速退到 0.94 / 亮度 0.35。
    @State private var receding: ReviewPage?
    /// 首次教学（has_seen_review_tutorial）：点「知道了」或完成任意一次翻页 / 滑动后永久关闭。
    @State private var tutorial = !ReviewPrefs.hasSeenTutorial
    /// 返回、日期、文件名。进入时关；点一下开，再点或开始拖动就关，松手不自动再开。
    @State private var showDetails = false
    /// 单击抬手后等 120ms 再改显隐。双击或拖动开始会取消；已经改过的，双击再无动画撤回去。
    /// 取消只走已经认出来的双击、拖动和捏合。不要用 `DragGesture(minimumDistance: 0)` 听下一指按下：
    /// 它会把这一下单击本身也当成第二下，详情刚要出现就被撤掉。
    @State private var detailsTask: Task<Void, Never>?
    @State private var initialDatePeek = false
    @State private var datePeekTask: Task<Void, Never>?
    @State private var tapUndo: (details: Bool, transport: Bool)?
    @State private var suppressDetailsUntil = Date.distantPast
    /// 双指缩放 / 双击放大（倍率与位移保存在 stageMotion 上，不触发主视图重算）。
    @State private var pinchBase: (zoom: CGFloat, offset: CGSize)?
    @State private var panBase: CGSize = .zero
    @State private var pinched = false
    /// 最后一张处理完、正在等离场播完回入口页。
    @State private var endingSession = false
    /// 会话结束页等撤回条到期再关：每次结束换一个，撤回后再结束时旧的那次到期不能把页面关掉。
    @State private var doneCloseToken: UUID?
    /// 已进入关闭流程，防止连点或收回结束重置状态时重入。
    @State private var closing = false
    /// 异步查询到的 RAW 标记刷新版本号（仅在发现新 RAW 资产时递增）。
    @State private var rawFlagsRev = 0
    /// 拖动 / 捏合是否还在进行：系统打断手势（来电、通知中心、控制中心、多指系统手势）时 SwiftUI 不调 onEnded，
    /// 只把 GestureState 复位 —— 靠它把拎起一半 / 拖了一半的照片弹回原位。
    @GestureState private var dragLive = false
    @GestureState private var pinchLive = false
    @StateObject private var playback = PlaybackEngine()
    @Environment(\.compressQueue) private var compressQueue
    /// 这次进入清理页记住的静音。默认静音，不写盘。实况照片不改这个开关。
    @State private var playbackMuted = true
    @State private var transportShown = false
    /// 拖动 / 翻页弹簧 / 离场期间，播放器留在离开的那一张上。
    @State private var playbackPinnedId: String?
    @State private var playbackUnsettled = false
    @State private var playbackHoldToken = 0
    /// 底部目标胶囊或「更多」打开的目标选择面板。
    @State private var pickerMode: ReviewTargetPickerMode? = nil
    /// 单次下滑手势期间锁定托盘槽位顺序，避免后台刷新中途跳位。
    @State private var dockTargetsSnapshot: [ReviewDropTarget] = []

    enum DragAxis { case horizontal, vertical, pan }

    init(
        launch: ReviewLaunch,
        library: PhotoLibraryService,
        seed: ReviewImageStore.Visual? = nil,
        edgeBackBackdrop: EdgeBackBackdrop = .shared,
        onShuffleDay: (() -> Void)? = nil
    ) {
        self.seed = seed
        self.startPhotoId = launch.startPhotoId
        self.randomDay = launch.randomDay
        self.edgeBackBackdrop = edgeBackBackdrop
        self.onShuffleDay = onShuffleDay
        let items: [PhotoItem]
        let start: Int
        if let custom = launch.customItems {
            items = custom
            start = 0
        } else {
            (items, start) = library.reviewQueue(scope: launch.scope, startingAt: launch.startPhotoId, dayId: launch.dayId, unfiledOnly: launch.unfiledOnly)
        }
        let minSummary = launch.randomDay != nil ? 1 : ReviewRules.daySummaryMinPhotos
        _session = StateObject(wrappedValue: ReviewSessionModel(scope: launch.scope, items: items, startIndex: start, library: library, minSummaryPhotos: minSummary))
        _undoPulse = ObservedObject(wrappedValue: library.undoPulse)
    }

    private var edgeBackEnabled: Bool { !reviewTransitioning && !endingSession && pickerMode == nil }
    private var hasBlockingModal: Bool {
        pickerMode != nil || (compressQueue?.hasActiveModal(in: unlockScope) ?? false) || entitlement.hasPresentedSheet(in: unlockScope)
    }

    private var activeDockTargets: [ReviewDropTarget] {
        dockTargetsSnapshot.isEmpty ? session.dropTargets : dockTargetsSnapshot
    }

    var body: some View {
        let _ = undoPulse.tick
        GeometryReader { outer in
            let insets = outer.safeAreaInsets
            let size = CGSize(width: outer.size.width + insets.leading + insets.trailing,
                              height: outer.size.height + insets.top + insets.bottom)
            // 竖拖和缩放只更新读取它们的叶视图；收藏飞行与余影由 Core Animation 合成。
            ZStack {
                DarkroomColors.room
                    .opacity(reviewStageHidden ? 0 : 1)
                // 会话最后一张处理完：页序空了，但离场层 / 余影要播完、撤回条还要能点（之前这里立刻换成空白「完成」页）
                if session.pages.isEmpty && flights.isEmpty && dockFlights.isEmpty && !endingSession {
                    emptyDone
                        .opacity(reviewStageHidden ? 0 : 1)
                    // 会话结束页上撤回条照样能点：照片飞回来，页面换回舞台
                    undoLayer(size: size, insets: insets)
                        .opacity(reviewStageHidden ? 0 : 1)
                } else {
                    stage(size: size, insets: insets)
                        .opacity(reviewStageHidden ? 0 : 1)
                        .contentShape(Rectangle())
                        .gesture(dragGesture(size: size, insets: insets).updating($dragLive) { _, live, _ in live = true })
                        .simultaneousGesture(pinchGesture(size: size, insets: insets).updating($pinchLive) { _, live, _ in live = true })
                        .onTapGesture(count: 2, coordinateSpace: .local) { loc in
                            detailsTask?.cancel()
                            detailsTask = nil
                            revertTapChrome()
                            suppressDetailsUntil = Date().addingTimeInterval(ReviewTapChrome.doubleTapWindow)
                            doubleTap(at: loc, size: size, insets: insets)
                        }
                        .onTapGesture(count: 1) { scheduleDetailsToggle() }
                        .modifier(StageAccessibility(
                            photo: session.isOnSummary ? nil : session.currentPhoto,
                            favorites: session.scope == .favorites,
                            label: session.currentPhoto.map { dateTitle($0.creationDate) + " " + timeLine($0.creationDate) } ?? "",
                            locale: language.effectiveLocale,
                            onTrash: { a11ySwipe(trash: true, size: size, insets: insets) },
                            onFavorite: { a11ySwipe(trash: false, size: size, insets: insets) },
                            onNext: { if page(at: session.index + 1) != nil { advance(-1, size: size) } },
                            onPrevious: { if page(at: session.index - 1) != nil { advance(1, size: size) } }))
                    chrome(size: size, insets: insets)
                    ReviewCueOverlay(
                        motion: stageMotion,
                        cue: cueModel,
                        isSummary: session.isOnSummary,
                        insets: insets
                    )
                    .allowsHitTesting(false)
                    .opacity(reviewStageHidden ? 0 : 1)
                    ReviewFilingDockTray(
                        motion: stageMotion,
                        targets: activeDockTargets,
                        isSummary: session.isOnSummary,
                        size: size,
                        insets: insets,
                        locale: language.effectiveLocale,
                        pipeline: library.thumbnails,
                        assetForId: { library.allById[$0]?.asset }
                    )
                    .opacity(reviewStageHidden ? 0 : 1)
                    ForEach(dockFlights) { f in
                        ReviewDockFlightView(flight: f, size: size)
                            .allowsHitTesting(false)
                    }
                    .opacity(reviewStageHidden ? 0 : 1)
                    targetPillLayer(size: size, insets: insets)
                        .opacity(reviewStageHidden ? 0 : 1)
                    edgeHint(size: size)
                        .opacity(reviewStageHidden ? 0 : 1)
                    undoLayer(size: size, insets: insets)
                        .opacity(reviewStageHidden ? 0 : 1)
                    if tutorialVisible {
                        ReviewTutorialOverlay(topInset: insets.top, bottomInset: insets.bottom, locale: language.effectiveLocale) { dismissTutorial() }
                            .opacity(reviewStageHidden ? 0 : 1)
                    }
                    if let mode = pickerMode {
                        ReviewTargetPickerSheet(
                            mode: mode,
                            scope: session.scope,
                            defaultTarget: session.defaultDropTarget,
                            albums: session.filingAlbums,
                            locale: language.effectiveLocale,
                            pipeline: library.thumbnails,
                            assetForId: { library.allById[$0]?.asset },
                            onSelectTarget: { target in
                                handlePickerTarget(target, mode: mode, size: size, insets: insets)
                            },
                            onCreateAlbum: { title in
                                handlePickerCreate(title: title, mode: mode, size: size, insets: insets)
                            },
                            onDismiss: {
                                pickerMode = nil
                            }
                        )
                        .transition(.opacity)
                        .zIndex(10)
                    }
                }
            }
            .frame(width: size.width, height: size.height)
            .ignoresSafeArea()
            .onAppear {
                library.reviewActive = true
                Task { await library.refreshArchivedAssets() }
                compressQueue?.setReviewFocusedPhoto(session.currentPhoto?.id)
                stageMotion.onZoomedChanged = { zoomedPhoto = $0 }
                if let id = startPhotoId, let seed { images.seed(id, seed) }
                markSeenCurrent()
                if sharedEntry && reviewTransitioning {
                    var tx = Transaction(animation: nil)
                    tx.disablesAnimations = true
                    withTransaction(tx) { chromeVisible = false }
                }
                if reviewTransitioning {
                    if let cur = session.currentPhoto {
                        let box = CGSize(width: size.width, height: size.height - insets.top - insets.bottom)
                        images.ensurePriority(cur, library: library, page: size, box: box)
                    }
                } else {
                    prepare(size: size, insets: insets)
                    loadCurrentPlayback()
                    if randomDay != nil && !tutorial {
                        startInitialDatePeek()
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        ReviewHaptics.prepare()
                        PlayerHostPool.warm()
                    }
                }
                if PerfAutoSwipe.count > 0 { runAutoSwipe(size: size, insets: insets) }
            }
            .onDisappear {
                detailsTask?.cancel()
                datePeekTask?.cancel()
                drag.stop()
                stageMotion.stop()
                cueModel.stop()
                compressQueue?.setReviewFocusedPhoto(nil)
                compressQueue?.dismissConfirm(scope: unlockScope)
                entitlement.dismissUnlock(scope: unlockScope)
                playbackHoldToken += 1
                playback.release()
                EmbeddedMotionCache.cancelPrefetch()
                LiveVideoCache.cancelPrefetch()
                images.cancelAll(library: library)
                FrameMonitor.shared.stop("review")
                library.endReview()
            }
            .onChange(of: reviewTransitioning) { wasTransitioning, isTransitioning in
                guard wasTransitioning, !isTransitioning, !reviewStageHidden, !closing else { return }
                chromeFadeDuration = PhotoOpenTransitionRules.chromeFadeInDuration
                chromeVisible = true
                prepare(size: size, insets: insets)
                loadCurrentPlayback()
                if randomDay != nil && !tutorial {
                    startInitialDatePeek()
                }
                ReviewHaptics.prepare()
                PlayerHostPool.warm()
            }
            .onChange(of: session.currentKey) { _, _ in
                compressQueue?.dismissConfirm(scope: unlockScope)
                compressQueue?.setReviewFocusedPhoto(session.currentPhoto?.id)
                transportShown = false
                if playbackSettled { loadCurrentPlayback() }
                prepareSoon(size: size, insets: insets); markSeenCurrent(); resetZoom()
            }
            .onChange(of: playbackMuted) { _, muted in playback.applyMute(remembered: muted) }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { playback.noteBackground() }
                else if phase == .active { playback.noteActive() }
            }
            .background {
                PlaybackAutoplayGate(
                    engine: playback,
                    settled: playbackSettled && playbackHostPhotoId == session.currentPhoto?.id,
                    animationsEnabled: !reduceMotion
                )
                if let compressQueue {
                    ReviewCompressAdoptionBridge(queue: compressQueue) { event in
                        handleCompressAdoption(event, size: size, insets: insets)
                    }
                }
            }
            .onChange(of: dragLive) { _, live in if !live { DispatchQueue.main.async { dragCancelledIfNeeded(size: size) } } }
            .onChange(of: pinchLive) { _, live in if !live { DispatchQueue.main.async { pinchCancelledIfNeeded(size: size, insets: insets) } } }
            .onChange(of: zoomedPhoto) { _, z in
                // 捏合或双击越过 1× 才解当前这一张，按放大到上限时照片在屏幕上的大小解。不预取邻页。
                guard z, let p = session.currentPhoto else { return }
                let fit = ZoomClamp.fit(pixelWidth: p.asset.pixelWidth, pixelHeight: p.asset.pixelHeight,
                                        screen: size, top: insets.top, bottom: insets.bottom).size
                guard let target = ZoomDecode.target(pixelWidth: p.asset.pixelWidth, pixelHeight: p.asset.pixelHeight,
                                                     fit: fit, scale: UIScreen.main.scale,
                                                     zoomMax: GestureTokensIOS.zoomMax) else { return }
                images.ensureZoom(p, library: library, target: target)
            }
            .onChange(of: session.pages.count) { _, _ in
                prepareSoon(size: size, insets: insets)
                // 会话最后一张处理完且不满足小结：离场播完换成「这一批整理完了」，撤回条到期再回入口页（interaction.md「会话结束」）。
                // 不能离场一播完就关：撤回条跟着清理页走（endReview 会清掉），直接关等于没给撤回。
                if session.isCompleted {
                    endingSession = true
                    // 离场 / 飞进袋口整段播完再换页；期间点了撤回就不走。
                    // 归入相册要等 PhotoKit 写完才换页，那时飞入已经走了一段，按剩下的时间等，不能按固定 250ms 切走。
                    let now = Date()
                    let wait = max(ReviewTokens.exitDuration, dockFlights.map { $0.remaining(at: now) }.max() ?? 0)
                    DispatchQueue.main.asyncAfter(deadline: .now() + wait) {
                        endingSession = false
                        guard session.isCompleted else { return }
                        let token = UUID()
                        doneCloseToken = token
                        let left = library.activeUndo.map { max(0, $0.duration - Date().timeIntervalSince($0.shownAt)) } ?? 0
                        DispatchQueue.main.asyncAfter(deadline: .now() + left) {
                            if doneCloseToken == token && session.isCompleted { close() }
                        }
                    }
                }
            }
        }
        .edgeSwipeBack(
            controller: EdgeSwipeBackController(backdrop: edgeBackBackdrop),
            enabled: edgeBackEnabled,
            isBlocked: { hasBlockingModal },
            onBegin: {
                cancelDetailsToggle()
                if playbackPinnedId == nil && session.currentPhoto != nil {
                    pinPlayback()
                }
                if axis != nil {
                    drag.set(0)
                    stageMotion.resetVerticalImmediate()
                    cueModel.resetPop()
                    axis = nil
                    chromeAlpha.set(1, duration: DarkroomMotion.short, reduce: reduceMotion)
                }
            },
            onCancel: {
                releasePlayback(after: DarkroomMotion.short)
            },
            onCommit: {
                closeFromEdgeBack()
            }
        )
        .darkroomCompressOverlay(scope: .review, isActive: unlockScope == .review, hasBottomBar: false) {
            if let goToTrash = reviewClose.goToTrash {
                goToTrash()
            } else {
                close()
            }
        }
        .environment(\.locale, language.effectiveLocale)
        .statusBarHidden(false)
    }

    // MARK: - Pages

    private func page(at i: Int) -> ReviewPage? { session.pages.indices.contains(i) ? session.pages[i] : nil }

    private func prepare(size: CGSize, insets: EdgeInsets) {
        let window = (max(0, session.index - 2)...min(session.pages.count, session.index + 3)).compactMap { i -> PhotoItem? in
            if let p = page(at: i), case .photo(let ph) = p { return ph } else { return nil }
        }
        AssetSizeCache.shared.prefetch(window.map(\.asset))
        ReviewFileFlagsCache.shared.prefetch(window.map(\.asset)) {
            rawFlagsRev += 1
        }
        var keep = Set(flights.compactMap { f -> String? in if case .photo(let p) = f.page { return p.id } else { return nil } })
        keep.formUnion(dockFlights.map(\.photoId))
        // 还能撤回的那张：翻出去几页后它的图也别丢，撤回飞回来时才有画面
        if let acted = lastActed { keep.insert(acted.photo.id) }
        let box = CGSize(width: size.width, height: size.height - insets.top - insets.bottom)
        images.ensure(window, keep: keep, library: library, page: size, box: box, priorityId: session.currentPhoto?.id)
        // 收藏余影的琥珀光按照片尺寸预渲染（后台），松手时直接用
        AfterimageGlow.shared.prepare(window.map { ReviewMath.fitSize(pixelWidth: $0.asset.pixelWidth, pixelHeight: $0.asset.pixelHeight, in: box) })
    }

    /// 换页时的预取：当前页和下一张的图已经在手里（窗口前后各 2–3 张），就等离场 / 翻页动画走完（~300ms）再发请求、
    /// 回收窗口外的图，不和动画第一帧挤在一起；缺图（快速连翻追上了窗口）时立刻请求。
    private func prepareSoon(size: CGSize, insets: EdgeInsets) {
        if PerfLegacy.on { prepare(size: size, insets: insets); return }
        let needNow = [session.index, session.index + 1].contains { i in
            if let p = page(at: i), case .photo(let ph) = p { return images.image(ph.id) == nil }
            return false
        }
        if needNow { prepare(size: size, insets: insets); return }
        let key = session.currentKey
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            if session.currentKey == key { prepare(size: size, insets: insets) }
        }
    }

    private struct Placed: Identifiable {
        let page: ReviewPage
        let role: Int // -1 previous, 0 current, 1 next
        var id: String { page.id }
    }

    private var placedPages: [Placed] {
        var placed: [Placed] = []
        if let cur = page(at: session.index) { placed.append(Placed(page: cur, role: 0)) }
        // 上下拖动时邻页也留着（dx = 0，在屏幕外）：开始拖动 / 松手那一帧不再把两页整页拆掉、重建
        if axis != .vertical || !PerfLegacy.on {
            if let n = page(at: session.index + 1) { placed.append(Placed(page: n, role: 1)) }
            if let p = page(at: session.index - 1) { placed.append(Placed(page: p, role: -1)) }
        }
        return placed
    }

    private func stage(size: CGSize, insets: EdgeInsets) -> some View {
        let placed = placedPages
        return ZStack {
            ReviewSwipeGlow(
                motion: stageMotion,
                cue: cueModel,
                targets: activeDockTargets,
                isSummary: session.isOnSummary,
                size: size
            )
            .zIndex(1)
            if let r = receding, let e = entry, e.undoFrom != nil {
                ReviewRecedingHost(entry: e) {
                    pageContent(r, size: size, insets: insets)
                        .overlay(alignment: .bottomLeading) { rawMark(for: r, size: size, insets: insets) }
                }
                .zIndex(2.5)
            }
            if PerfLegacy.on {
                TimelineView(.animation(paused: flights.isEmpty && entry == nil)) { tl in
                    LegacyDragPages(drag: drag, motion: stageMotion) { dx, dy, zoom, zoomOffset in
                        ForEach(placed) { item in
                            if !(receding?.id == item.page.id && entry?.undoFrom != nil) {
                                legacyPageLayer(item, size: size, insets: insets, now: tl.date, dx: dx, dy: dy, zoom: zoom, zoomOffset: zoomOffset)
                                    .zIndex(item.role == 0 ? 3 : 2)
                            }
                        }
                        ForEach(flights) { f in
                            flightLayer(f.path, size: size, insets: insets, now: tl.date).zIndex(4)
                            if f.path.kind == .up { afterimages(f.path, size: size, insets: insets, now: tl.date).zIndex(3.5) }
                        }
                    }
                }
            } else {
                ForEach(stageItems(placed)) { item in
                    interactivePage(item, size: size, insets: insets)
                        .opacity(filingHiddenPageId == item.page.id ? 0 : 1)
                        .zIndex(item.flight != nil ? 4 : (item.role == 0 ? 3 : 2))
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }

    // 播放器仍留在原页里随它离场，保留手势暂停时的实况或视频帧。
    private func interactivePage(_ item: StageItem, size: CGSize, insets: EdgeInsets) -> some View {
        let photoItem: PhotoItem? = {
            if case .photo(let photo) = item.page { return photo }
            return nil
        }()
        return HorizontalFollow(
            drag: drag,
            role: item.role,
            width: size.width,
            baseX: CGFloat(item.role) * size.width,
            active: item.flight == nil
        ) {
                ReviewPageMotionHost(
                motion: stageMotion,
                targets: activeDockTargets,
                role: item.role,
                flight: item.flight?.path,
                entry: (item.role == 0 && item.flight == nil && entry?.pageId == item.page.id) ? entry : nil,
                photo: photoItem,
                grayImage: photoItem.flatMap { images.gray($0.id) },
                isSummary: photoItem == nil,
                tutorialDim: tutorialVisible && photoItem != nil,
                size: size,
                insets: insets,
                page: pageContent(item.page, size: size, insets: insets),
                video: videoPlate(item.page, size: size, insets: insets),
                raw: rawMark(for: item.page, size: size, insets: insets)
            )
        }
    }

    private struct StageFlight: Identifiable {
        let path: ExitFlight
        var id: UUID { path.id }
        var page: ReviewPage { path.page }
    }

    private struct StageItem: Identifiable {
        let page: ReviewPage
        let role: Int // -1 previous, 0 current, 1 next（离场层沿用离场前的 0）
        var flight: StageFlight? = nil
        var id: String { page.id }
    }

    private func stageItems(_ placed: [Placed]) -> [StageItem] {
        var items: [StageItem] = []
        var ids = Set<String>()
        for p in placed where !(receding?.id == p.page.id && entry?.undoFrom != nil) {
            items.append(StageItem(page: p.page, role: p.role)); ids.insert(p.id)
        }
        for f in flights where !ids.contains(f.page.id) {
            items.append(StageItem(page: f.page, role: 0, flight: f)); ids.insert(f.page.id)
        }
        return items
    }

    /// 改之前的写法（-cpLegacy 对照用）：当前页 / 邻页两套修饰链，亮度走 colorMultiply。
    @ViewBuilder
    private func legacyPageLayer(_ item: Placed, size: CGSize, insets: EdgeInsets, now: Date, dx: CGFloat, dy: CGFloat, zoom: CGFloat, zoomOffset: CGSize) -> some View {
        switch item.role {
        case 0:
            let e = (entry?.pageId == item.page.id) ? entry : nil
            let entryScale = e?.scale(now) ?? 1
            let entryBright = e?.brightness(now) ?? 1
            let entryOffset = e?.offset(now) ?? .zero
            let lift = vertical ? ReviewMath.cueProgress(dy) : 0
            let s = ReviewMath.dragScale(vertical ? dy : 0) * entryScale * (isPhotoPage(item.page) ? zoom : 1)
            let dim = tutorialVisible && isPhotoPage(item.page)
            let isSummary: Bool = { if case .summary = item.page { return true }; return false }()
            let legacyDesat = CGFloat(max(0, min(1, 1 - Double(ReviewMath.dragSaturation(vertical && !isSummary ? dy : 0) * (e?.saturation(now) ?? 1)) * (dim ? 0.6 : 1))))
            pageContent(item.page, size: size, insets: insets, legacyDesaturate: legacyDesat, legacyLift: lift, legacyUp: dy < 0, legacyPast: stageMotion.pastAnim, showLegacyRim: vertical && !isSummary)
                .overlay { videoPlate(item.page, size: size, insets: insets) }
                .saturation(Double(ReviewMath.dragSaturation(vertical && !isSummary ? dy : 0) * (e?.saturation(now) ?? 1)) * (dim ? 0.6 : 1))
                .colorMultiply(Color(white: Double(ReviewMath.dragBrightness(vertical && !isSummary ? dy : 0) * entryBright) * (dim ? 0.32 : 1)))
                .overlay(alignment: .bottomLeading) { rawMark(for: item.page, size: size, insets: insets) }
                .clipShape(RoundedRectangle(cornerRadius: (e?.undoFrom != nil) ? ReviewTokens.liftCorner : ReviewTokens.liftCorner * lift, style: .continuous))
                .scaleEffect(s)
                .opacity(Double(e?.alpha(now) ?? 1))
                .offset(x: dx + entryOffset.x + (isSummary ? 0 : zoomOffset.width), y: (isSummary ? max(-28, min(28, dy * 0.25)) : dy) + entryOffset.y + (isSummary ? 0 : zoomOffset.height))
        default:
            let side = CGFloat(item.role)
            let towards = item.role == 1 ? min(0, dx) : max(0, dx)
            pageContent(item.page, size: size, insets: insets)
                .overlay { videoPlate(item.page, size: size, insets: insets) }
                .colorMultiply(Color(white: Double(ReviewMath.enteringBrightness(towards, width: size.width))))
                .overlay(alignment: .bottomLeading) { rawMark(for: item.page, size: size, insets: insets) }
                .offset(x: dx + side * size.width)
        }
    }

    private var vertical: Bool { axis == .vertical }
    private var tutorialVisible: Bool { tutorial && !session.isOnSummary && session.currentPhoto != nil }
    private func isPhotoPage(_ p: ReviewPage) -> Bool { if case .photo = p { return true }; return false }

    private struct PhotoPageKey: Equatable {
        let id: String; let rev: Int; let size: CGSize; let insets: EdgeInsets; let zoomed: Bool
    }
    private struct SummaryPageKey: Equatable {
        let summary: DaySummary; let isCurrent: Bool; let size: CGSize; let insets: EdgeInsets; let locale: String; let randomDay: RandomDayContext?
    }

    /// 页内容：照片按原比例 Fit 在安全区内居中；没铺满时环境光（放大 1.2、模糊 36、亮度 40%）铺满整页并随页移动缩放。
    /// 包在 EquatableBox 里：横竖拖动与缩放在外层 `ReviewPageMotionHost` / `HorizontalFollow` 处理，页内容本身不重算。
    @ViewBuilder
    private func pageContent(_ page: ReviewPage, size: CGSize, insets: EdgeInsets, legacyDesaturate: CGFloat = 0, legacyLift: CGFloat = 0, legacyUp: Bool = true, legacyPast: CGFloat = 0, showLegacyRim: Bool = false) -> some View {
        switch page {
        case .photo(let photo):
            let useZoom = zoomedPhoto && session.currentPhoto?.id == photo.id
            EquatableBox(key: PhotoPageKey(id: photo.id, rev: images.rev(photo.id), size: size, insets: insets, zoomed: useZoom)) {
                photoPage(photo, size: size, insets: insets, useZoom: useZoom,
                          legacyDesaturate: legacyDesaturate, legacyLift: legacyLift, legacyUp: legacyUp, legacyPast: legacyPast, showLegacyRim: showLegacyRim)
            }
            .equatable()
        case .summary(let s):
            // 「下一天」= 往后翻一页（advance(-1)）；原来传 +1 实际是回到上一张。
            let isCurrent = self.page(at: session.index)?.id == page.id && axis == nil
            EquatableBox(key: SummaryPageKey(summary: s, isCurrent: isCurrent, size: size, insets: insets,
                                             locale: language.effectiveLocale.identifier, randomDay: randomDay)) {
                DaySummaryView(summary: s, locale: language.effectiveLocale, insets: insets,
                               isCurrent: isCurrent,
                               landscape: size.width > size.height,
                               randomDay: randomDay,
                               onDrawAnother: onShuffleDay == nil ? nil : { triggerShuffleDay() }) {
                    if s.isLastDay { close() } else { advance(-1, size: size) }
                } onBack: {
                    close(toPhotos: true)
                }
                .frame(width: size.width, height: size.height)
            }
            .equatable()
        }
    }

    @ViewBuilder
    private func photoPage(_ photo: PhotoItem, size: CGSize, insets: EdgeInsets, useZoom: Bool, legacyDesaturate: CGFloat = 0, legacyLift: CGFloat = 0, legacyUp: Bool = true, legacyPast: CGFloat = 0, showLegacyRim: Bool = false) -> some View {
        let fitted = ZoomClamp.fit(pixelWidth: photo.asset.pixelWidth, pixelHeight: photo.asset.pixelHeight, screen: size, top: insets.top, bottom: insets.bottom)
        let fit = fitted.size
        let box = CGSize(width: size.width, height: size.height - insets.top - insets.bottom)
        let letterboxed = ReviewMath.isLetterboxed(fit, in: box)
        let centerShift = fitted.centerShiftY
        ZStack {
            DarkroomColors.room
            if let img = images.image(photo.id) {
                if letterboxed {
                    if let glow = images.glow(photo.id) {
                        Image(uiImage: glow)
                            .resizable()
                            .interpolation(.medium)
                            .frame(width: size.width, height: size.height)
                            .overlay {
                                if !PerfLegacy.on {
                                    ReviewGlowDimOverlay(motion: stageMotion, photoId: photo.id)
                                } else if legacyDesaturate > 0 {
                                    DarkroomColors.room.opacity(Double(legacyDesaturate) * 0.65).allowsHitTesting(false)
                                }
                            }
                            .accessibilityHidden(true)
                    } else if ReviewImageStore.liveGlow {
                        // 只在 -cpLiveGlow / 旧路径对照时实时模糊。默认等后台那张环境光：
                        // 整页 blur + saturation 是一次 5–7 遍离屏，快滑时每一张都会掉帧。
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                            .frame(width: size.width, height: size.height)
                            .scaleEffect(1.2)
                            .blur(radius: 36)
                            .saturation(1.3)
                            .colorMultiply(Color(white: 0.4))
                            .frame(width: size.width, height: size.height)
                            .clipped()
                            .overlay {
                                if !PerfLegacy.on {
                                    ReviewGlowDimOverlay(motion: stageMotion, photoId: photo.id)
                                } else if legacyDesaturate > 0 {
                                    DarkroomColors.room.opacity(Double(legacyDesaturate) * 0.65).allowsHitTesting(false)
                                }
                            }
                            .accessibilityHidden(true)
                    }
                }
                Image(uiImage: (useZoom ? images.zoomImage(photo.id) : nil) ?? img)
                    .resizable()
                    .accessibilityHidden(true)
                    .aspectRatio(contentMode: .fill)
                    .frame(width: fit.width, height: fit.height)
                    .overlay {
                        if PerfLegacy.on, legacyDesaturate > 0 {
                            if let gray = images.gray(photo.id) {
                                Image(uiImage: gray)
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                                    .frame(width: fit.width, height: fit.height)
                                    .opacity(Double(legacyDesaturate))
                            } else {
                                DarkroomColors.room.opacity(Double(legacyDesaturate) * 0.35)
                            }
                        }
                    }
                    .clipped()
                    .overlay {
                        if PerfLegacy.on, showLegacyRim {
                            ReviewPageMotionHost<EmptyView, EmptyView, EmptyView>.liftRimView(
                                lift: legacyLift,
                                up: legacyUp,
                                past: legacyPast,
                                fullBleed: !letterboxed
                            )
                        }
                    }
                    .offset(y: centerShift)
            }
        }
        .frame(width: size.width, height: size.height)
    }

    private func flightLayer(_ f: ExitFlight, size: CGSize, insets: EdgeInsets, now: Date) -> some View {
        let pose = f.pose(f.progress(now))
        return pageContent(f.page, size: size, insets: insets, legacyDesaturate: 1 - pose.saturation)
            .overlay { videoPlate(f.page, size: size, insets: insets) }
            .saturation(Double(pose.saturation))
            .colorMultiply(Color(white: Double(pose.brightness)))
            .overlay(alignment: .bottomLeading) { rawMark(for: f.page, size: size, insets: insets) }
            .clipShape(RoundedRectangle(cornerRadius: ReviewTokens.liftCorner, style: .continuous))
            .scaleEffect(pose.scale)
            .opacity(Double(pose.alpha))
            .offset(x: pose.x, y: pose.y)
            .allowsHitTesting(false)
    }

    /// 两层余影（b-darkroom-motion 卡 04 `.c4-trail`）：照片本身的半透明副本，延迟 50 / 100ms、透明度 0.4 / 0.18，走同一条离场路径。
    private func afterimages(_ f: ExitFlight, size: CGSize, insets: EdgeInsets, now: Date) -> some View {
        guard case .photo(let p) = f.page, let img = images.image(p.id) else { return AnyView(EmptyView()) }
        return AnyView(ReviewAfterimagesHost.render(flight: f, image: img, size: size, insets: insets, now: now))
    }

    // MARK: - Chrome

    static let warmBlack = Color(red: 0x0A/255, green: 0x09/255, blue: 0x08/255)

    /// 页面装饰（Android ReviewScreen）：进度条一直在（教学期间藏起，竖拖时跟 chromeAlpha 淡出再回来）。
    /// 返回、日期、星期·时间、文件名在点开详情或教学时出现。视频的返回跟播放控件一起出现，日期仍只在详情打开时画。「压缩」跟返回一起出现，不跟详情。渐变只垫详情。
    /// 横屏（mock 17）：顶部渐变 96、无底部渐变，进度条左 48 右 24，顶栏左 40 右 24，元信息左 48 底 20。
    private struct ChromeKey: Equatable {
        let photo: PhotoItem; let cells: [DayCellState]; let tutorial: Bool; let undoNil: Bool; let details: Bool
        let datePeek: Bool; let randomDay: Bool
        let showCenter: Bool; let showPause: Bool; let showProgress: Bool; let showBack: Bool
        let motion: Bool; let muted: Bool
        let fileDuration: Bool
        let size: CGSize; let insets: EdgeInsets; let locale: String
    }

    @ViewBuilder
    private func chrome(size: CGSize, insets: EdgeInsets) -> some View {
        if let photo = session.currentPhoto {
            let cells = session.cells(for: photo)
            let decision = playbackChrome(for: photo)
            let details = effectiveDetails(decision, photo: photo)
            let showCenter = decision.showCenter && !tutorialVisible
            let showProgress = decision.showProgress && !tutorialVisible
            let showBack = decision.showBack
            let motion = isCurrentMotion(photo) && details && !tutorialVisible
            ReviewChromeAlphaHost(model: chromeAlpha) {
                EquatableBox(key: ChromeKey(photo: photo, cells: cells, tutorial: tutorialVisible, undoNil: true,
                                            details: details, datePeek: initialDatePeek, randomDay: randomDay != nil,
                                            showCenter: showCenter,
                                            showPause: decision.showPauseIcon, showProgress: showProgress, showBack: showBack, motion: motion,
                                            muted: playbackMuted, fileDuration: photo.isVideo && details && !showProgress,
                                            size: size, insets: insets, locale: language.effectiveLocale.identifier)) {
                    chromeBody(photo, cells: cells, size: size, insets: insets, details: details,
                               showCenter: showCenter, showPause: decision.showPauseIcon,
                               showProgress: showProgress, showBack: showBack, motion: motion)
                }
                .equatable()
            }
            .opacity(chromeVisible ? 1 : 0)
            .animation(
                reduceMotion ? nil : .timingCurve(0.2, 0, 0, 1, duration: chromeFadeDuration),
                value: chromeVisible
            )
        }
    }

    private func chromeBody(_ photo: PhotoItem, cells: [DayCellState], size: CGSize, insets: EdgeInsets,
                            details: Bool, showCenter: Bool, showPause: Bool, showProgress: Bool, showBack: Bool, motion: Bool) -> some View {
            let land = size.width > size.height
            let zh = language.isChineseUI
            let bottom = insets.bottom + (land ? 20 : 32)
            let fileDuration = photo.isVideo && details && !showProgress && photo.duration > 0
                ? ScopeRules.formatDuration(seconds: photo.duration) : nil
            let showDate = details || tutorialVisible || initialDatePeek
            let barShown = details || tutorialVisible || showBack
            let showShuffle = randomDay != nil && onShuffleDay != nil && details && !tutorialVisible
            let metaShown = details
            let fade = Animation.timingCurve(0.2, 0, 0, 1, duration: (details || initialDatePeek) ? DarkroomMotion.short : DarkroomMotion.micro)
            return ZStack {
                // 渐变、返回、日期从进入起就在树上。单击抬手后再等 120ms 才改透明度。
                // 文件信息仍按显隐插入，避免藏着的时候把视频进度行顶高；名字和大小在翻到这张时已经预取。
                VStack(spacing: 0) {
                    LinearGradient(colors: [Self.warmBlack.opacity(0.62), .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: land ? 96 : 160)
                        .opacity(details ? 1 : (initialDatePeek ? 0.72 : 0))
                        .animation(fade, value: details || initialDatePeek)
                    Spacer()
                    if !land {
                        LinearGradient(colors: [.clear, Self.warmBlack.opacity(0.70)], startPoint: .top, endPoint: .bottom)
                            .frame(height: 200)
                            .opacity(details ? 1 : 0)
                            .animation(fade, value: details)
                    }
                }
                .allowsHitTesting(false)

                VStack(spacing: 0) {
                    ReviewProgressBar(cells: cells)
                        .padding(.leading, land ? 48 + insets.leading : 16)
                        .padding(.trailing, land ? 24 + insets.trailing : 16)
                        .padding(.top, insets.top + (land ? 12 : 8))
                        .opacity(tutorialVisible ? 0 : 1)
                        .allowsHitTesting(false)
                    topBar(photo, motion: motion, showDate: showDate, showBack: barShown, showShuffle: showShuffle)
                        .padding(.leading, land ? 40 - 12 + insets.leading : 0)
                        .padding(.trailing, land ? 24 - 12 + insets.trailing : 0)
                        .padding(.top, land ? 12 : 12)
                        .allowsHitTesting(barShown)
                    Spacer()
                    Group {
                        if showProgress {
                            PlaybackProgressRow(engine: playback, muted: playbackMuted, zh: zh, onMute: {
                                playbackMuted.toggle()
                            }, onSeeked: {
                                transportShown = false
                            })
                            .padding(.leading, land ? 48 + insets.leading : 16)
                            .padding(.trailing, land ? 16 + insets.trailing : 16)
                            .padding(.bottom, details ? DarkroomDimens.playbackGap : bottom)
                            .transition(.opacity)
                        }
                    }
                    .animation(reduceMotion ? nil : DarkroomMotion.shortCurve, value: showProgress)
                    if metaShown {
                        ReviewMetaRow(photo: photo, duration: fileDuration)
                            .allowsHitTesting(false)
                            .padding(.leading, land ? 48 + insets.leading : 16)
                            .padding(.trailing, land ? 16 + insets.trailing : 16)
                            .padding(.bottom, bottom)
                            .transition(.opacity)
                    }
                }
                .animation(fade, value: metaShown)
                PlaybackCenterButton(
                    visible: showCenter,
                    showPause: showPause,
                    label: showPause ? PlaybackCopy.pause(zh: zh) : PlaybackCopy.play(zh: zh)
                ) {
                    playback.togglePlay()
                    transportShown = false
                }
            }
    }

    /// 关闭清理页：有共享元素宿主时交给它收回到网格瓦片（控件先 100ms 淡出），否则普通 dismiss。
    private func close(toPhotos: Bool = false) {
        guard !closing else { return }
        closing = true
        compressQueue?.dismissConfirm(scope: unlockScope)
        entitlement.dismissUnlock(scope: unlockScope)
        library.flushDeferredSeen()
        if toPhotos, let returnToPhotos = reviewClose.returnToPhotos {
            returnToPhotos()
            return
        }
        guard let handler = reviewClose.handler else { dismiss(); return }
        playback.pauseForGesture()
        chromeFadeDuration = PhotoOpenTransitionRules.chromeFadeOutDuration
        chromeVisible = false
        var id: String?
        if let p = page(at: session.index), case .photo(let ph) = p { id = ph.id }
        handler(id, id.flatMap { images.visual($0) })
    }

    private func closeFromEdgeBack() {
        guard !closing else { return }
        closing = true
        compressQueue?.dismissConfirm(scope: unlockScope)
        entitlement.dismissUnlock(scope: unlockScope)
        library.flushDeferredSeen()
        if let immediate = reviewClose.immediate { immediate() } else { dismiss() }
    }

    /// .rv-top：40pt 玻璃返回 + 日期 15/20 500 + mono 10.5「星期 · 时间」相纸白 66%。
    private func topBar(_ photo: PhotoItem, motion: Bool, showDate: Bool, showBack: Bool, showShuffle: Bool) -> some View {
        let offerCompress = VideoCompressPlan.offersEntry(
            isVideo: photo.isVideo,
            isLivePhoto: photo.asset.mediaSubtypes.contains(.photoLive),
            isTrashed: photo.isTrashed
        )
        return ZStack {
            HStack {
                ReviewBackButton(shown: showBack) { close() }
                    .frame(width: 40, height: 40)
                    .accessibilityLabel(Text(L10n.string("cd_back", locale: language.effectiveLocale)))
                    .accessibilityIdentifier("review-back")
                Spacer()
                if let compressQueue {
                    ReviewTopBarTrailingSlot(
                        queue: compressQueue,
                        photo: photo,
                        showBack: showBack,
                        tutorialVisible: tutorialVisible,
                        offerCompress: offerCompress,
                        motion: motion,
                        showShuffle: showShuffle,
                        chinese: language.isChineseUI,
                        onShuffle: { triggerShuffleDay() },
                        onReplayMotion: {
                            playback.replayMotion()
                            showDetails = false
                        },
                        onPresentCompress: {
                            compressQueue.presentConfirm(photos: [photo], origin: .review, scope: unlockScope)
                        }
                    )
                } else if showShuffle && motion {
                    HStack(spacing: 8) {
                        ToolIconButton(icon: .dice, glass: true, diameter: 40) {
                            triggerShuffleDay()
                        }
                        .accessibilityLabel(Text(RandomDayCopy.anotherDay(zh: language.isChineseUI)))
                        .accessibilityIdentifier("review-shuffle-day")
                        PlaybackMotionPill(
                            title: PlaybackCopy.motion(zh: language.isChineseUI),
                            label: PlaybackCopy.replay(zh: language.isChineseUI)
                        ) {
                            playback.replayMotion()
                            showDetails = false
                        }
                    }
                } else if showShuffle {
                    ReviewShufflePill(title: RandomDayCopy.anotherDay(zh: language.isChineseUI)) {
                        triggerShuffleDay()
                    }
                } else if motion {
                    PlaybackMotionPill(
                        title: PlaybackCopy.motion(zh: language.isChineseUI),
                        label: PlaybackCopy.replay(zh: language.isChineseUI)
                    ) {
                        playback.replayMotion()
                        showDetails = false
                    }
                }
            }
            VStack(spacing: 0) {
                // Android ReviewTopBar：日期走里程表，方向按「第几天」（epoch day）定
                OdometerText(value: Int64(((photo.creationDate.timeIntervalSince1970 + Double(TimeZone.current.secondsFromGMT())) / 86400).rounded(.down)),
                             text: dateTitle(photo.creationDate),
                             font: Font.custom("NotoSansSC-Medium", size: 15), color: DarkroomColors.paper,
                             rolls: showDate)
                Text(timeLine(photo.creationDate))
                    .font(DarkroomFonts.plexMono(size: 10.5))
                    .tracking(0.42)
                    .foregroundStyle(DarkroomColors.paper.opacity(0.66))
            }
            // 翻页换 index 时不让这里的文字跟着做隐式插值（带阴影的文字组每帧都要在主线程 CPU 重画）。
            // 日期里程表自己按时间轴滚动，不受影响；时间行与 Android 一样直接换字。
            // 显隐的透明度在这层外面，不被这段清掉。
            .transaction { if !PerfLegacy.on { $0.animation = nil } }
            .shadow(color: .black.opacity(0.4), radius: 10, y: 2.6)
            .opacity(showDate ? 1 : 0)
            .animation(.timingCurve(0.2, 0, 0, 1, duration: showDate ? DarkroomMotion.short : DarkroomMotion.micro), value: showDate)
            .allowsHitTesting(false)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("review-date")
            .accessibilityHidden(!showDate)
        }
        .frame(height: 40)
        .padding(.horizontal, 12)
    }

    @ViewBuilder
    private func targetPillLayer(size: CGSize, insets: EdgeInsets) -> some View {
        if let photo = session.currentPhoto, !session.isOnSummary {
            let decision = playbackChrome(for: photo)
            let details = effectiveDetails(decision, photo: photo)
            let showProgress = decision.showProgress && !tutorialVisible
            // 方案 B：展开详情或视频进度条时自动隐藏底部目标胶囊，避免底部叠层。
            let pillVisible = chromeVisible && !tutorialVisible && !details && !showProgress && pickerMode == nil && !endingSession
            let land = size.width > size.height
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                ReviewTargetPillHost(
                    motion: stageMotion,
                    target: session.defaultDropTarget,
                    visible: pillVisible,
                    locale: language.effectiveLocale
                ) {
                    cancelDetailsToggle()
                    hideDetails()
                    pickerMode = .selectDefault
                }
                .padding(.bottom, insets.bottom + (land ? 12 : 24))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private struct UndoKey: Equatable {
        let banner: UndoBanner?; let size: CGSize; let insets: EdgeInsets; let locale: String
    }

    private func undoLayer(size: CGSize, insets: EdgeInsets) -> some View {
        // 小结页和会话结束页上照样显示：删掉当天最后一张、落到小结时也要能撤回。
        let details = showDetails && session.currentPhoto != nil && !session.isOnSummary
        let shown = (!tutorialVisible && !details && !initialDatePeek && pickerMode == nil) ? library.activeUndo : nil
        return ReviewUndoHost(motion: stageMotion) {
            EquatableBox(key: UndoKey(banner: shown, size: size, insets: insets,
                                             locale: language.effectiveLocale.identifier)) {
                undoBody(shown, size: size, insets: insets)
            }
            .equatable()
        }
    }

    @ViewBuilder
    private func undoBody(_ shown: UndoBanner?, size: CGSize, insets: EdgeInsets) -> some View {
        let land = size.width > size.height
        if let banner = shown {
            VStack {
                HStack {
                    if land { Spacer() }
                    UndoCapsule(banner: banner, locale: language.effectiveLocale) { undo(size: size, insets: insets) }
                        .frame(width: land ? 320 : nil)
                }
                .padding(.leading, land ? 0 : 16)
                .padding(.trailing, land ? 24 + insets.trailing : 16)
                .padding(.top, insets.top + (land ? 22 : 20))
                .transition(.move(edge: .top).combined(with: .opacity))
                Spacer()
            }
            .animation(DarkroomMotion.standard, value: shown != nil)
        }
    }

    // MARK: - Cue

    // 提示层由 ReviewCueOverlay 独立订阅 stageMotion 与 cueModel。

    private func edgeHint(size: CGSize) -> some View {
        EdgeHint(
            drag: drag,
            tracking: axis == .horizontal,
            hasPrev: page(at: session.index - 1) != nil,
            hasNext: page(at: session.index + 1) != nil,
            width: size.width,
            first: L10n.string("edge_first", locale: language.effectiveLocale),
            last: L10n.string("edge_last", locale: language.effectiveLocale)
        )
    }

    private var emptyDone: some View {
        VStack(spacing: 16) {
            Text("review_done_title")
                .font(DarkroomType.title)
                .foregroundStyle(DarkroomColors.paper)
            Button { close(toPhotos: true) } label: {
                Text("back_to_photos")
                    .font(Font.custom("NotoSansSC-SemiBold", size: 15))
                    .foregroundStyle(DarkroomColors.room)
                    .frame(height: 44)
                    .padding(.horizontal, 24)
                    .background(DarkroomColors.paper, in: Capsule())
            }
        }
    }

    // MARK: - Gesture

    private func shouldDeferToEdgeBack(startLocation: CGPoint, translation: CGSize) -> Bool {
        guard edgeBackEnabled, !hasBlockingModal, EdgeSwipeBackRules.isInEdgeZone(startX: startLocation.x) else { return false }
        return EdgeSwipeBackRules.decideDirection(dx: translation.width, dy: translation.height) != .reject
    }

    private func handleCompressAdoption(_ event: CompressAdoptionEvent, size: CGSize, insets: EdgeInsets) {
        let wasCurrent = (session.currentPhoto?.id == event.sourcePhoto.id)
        session.replacePhoto(oldId: event.sourcePhoto.id, with: event.created)
        prepare(size: size, insets: insets)
        if wasCurrent {
            compressQueue?.markAdoptedInReview(event.sourcePhoto.id)
            let zh = language.isChineseUI
            let saved = max(0, event.originalBytes - event.outputBytes)
            library.presentCompressedUndo(
                sourceId: event.sourcePhoto.id,
                sampleId: event.created.id,
                title: CompressCopy.doneSingleTitle(zh: zh, saved: FileSizeFormatter.format(saved)),
                subtitle: CompressCopy.doneSingleSubtitle(
                    zh: zh,
                    orig: FileSizeFormatter.format(event.originalBytes),
                    out: FileSizeFormatter.format(event.outputBytes)
                )
            )
            loadCurrentPlayback()
        }
    }

    private func dragGesture(size: CGSize, insets: EdgeInsets) -> some Gesture {
        DragGesture(minimumDistance: ReviewTokens.touchSlop, coordinateSpace: .global)
            .onChanged { v in
                // 归入相册还在等 PhotoKit 写完：当前页已经藏起来飞向袋口，写完才换页，这期间不接新手势。
                if filingHiddenPageId != nil { return }
                let isCompressingCurrent = session.currentPhoto.map { compressQueue?.activeSourceId == $0.id } ?? false
                let t = v.translation
                if pinched { return } // 这次触摸里捏合过：单指位移交给缩放
                if axis == nil && shouldDeferToEdgeBack(startLocation: v.startLocation, translation: t) { return }
                if axis == nil, stageMotion.zoom > 1.01 {
                    axis = .pan; panBase = stageMotion.zoomOffset
                    cancelDetailsToggle()
                }
                if axis == .pan {
                    stageMotion.setPan(offset: clampZoomOffset(ReviewGestureEnd.panOffset(base: panBase, translation: t), stageMotion.zoom, size: size, insets: insets))
                    return
                }
                if axis == nil {
                    guard let a = decideAxis(t) else { return }
                    if a == .vertical && isCompressingCurrent { return }
                    begin(a, t, fingerX: v.startLocation.x + t.width, width: size.width)
                }
                update(t, size: size)
            }
            .onEnded { v in
                if filingHiddenPageId != nil { return }
                let isCompressingCurrent = session.currentPhoto.map { compressQueue?.activeSourceId == $0.id } ?? false
                if axis == nil && shouldDeferToEdgeBack(startLocation: v.startLocation, translation: v.translation) { return }
                // 方向已经定过时，最后一段只出现在 onEnded 的 translation 里，也要并进 dx/dy 再判定。
                switch ReviewGestureEnd.finish(pinched: pinched, axis: endAxis, translation: v.translation, panBase: panBase) {
                case .pinch(let clearPan):
                    pinched = false
                    if clearPan { axis = nil }
                case .pan(let raw):
                    stageMotion.setPan(offset: clampZoomOffset(raw, stageMotion.zoom, size: size, insets: insets))
                    axis = nil
                case .sample:
                    if axis == nil {
                        // 抬起前还没定方向但总位移已过 slop：补一次开始拖动（快速连滑不丢）
                        guard let a = decideAxis(v.translation) else { return }
                        if a == .vertical && isCompressingCurrent { return }
                        begin(a, v.translation, fingerX: v.startLocation.x + v.translation.width, width: size.width)
                    }
                    update(v.translation, size: size)
                    let vel = v.velocity
                    if axis == .horizontal { releaseHorizontal(vx: vel.width, size: size) }
                    else { releaseVertical(vy: vel.height, size: size, insets: insets) }
                }
            }
    }

    /// 性能测量（启动参数 `-cpAutoSwipe N [-cpAutoSwipeSlow YES] -cpfps YES`）：不经 XCUITest（它会打开辅助功能，
    /// 额外引入颜色名本地化查询），直接按手指轨迹喂 begin/update/releaseHorizontal，走的是同一条拖动 / 翻页代码。
    private func runAutoSwipe(size: CGSize, insets: EdgeInsets) {
        let n = PerfAutoSwipe.count, slow = PerfAutoSwipe.slow
        if PerfAutoSwipe.dir == "up" || PerfAutoSwipe.dir == "down" { runAutoVertical(size: size, insets: insets); return }
        Task { @MainActor in
            dismissTutorial()
            try? await Task.sleep(for: .milliseconds(PerfAutoSwipe.delayMs))
            os_signpost(.begin, log: PerfLog.log, name: "autoSwipe")
            for k in 0..<n {
                let sign: CGFloat = (k < n * 2 / 3 || PerfAutoSwipe.forwardOnly) ? -1 : 1 // 先往后翻，最后三分之一往回
                let span = size.width * (slow ? 0.55 : 0.32)
                let steps = slow ? 60 : 14 // 120Hz 触摸采样：慢拖 ~500ms，快甩 ~115ms
                axis = nil
                begin(.horizontal, CGSize(width: sign * ReviewTokens.touchSlop, height: 0), fingerX: size.width / 2, width: size.width)
                for i in 1...steps {
                    let p = CGFloat(i) / CGFloat(steps)
                    update(CGSize(width: sign * (ReviewTokens.touchSlop + span * p), height: 0), size: size)
                    try? await Task.sleep(for: .milliseconds(8))
                }
                releaseHorizontal(vx: sign * (slow ? 400 : 2400), size: size)
                try? await Task.sleep(for: .milliseconds(slow ? 400 : 450))
            }
            os_signpost(.end, log: PerfLog.log, name: "autoSwipe")
            FrameMonitor.shared.stop(slow ? "review-auto-slow" : "review-auto-fast")
        }
    }

    /// 上滑移入垃圾桶 / 下滑收进底片袋的离场测量（-cpAutoSwipeDir up|down，down 可加 -cpAutoSwipeDx 横拨）：约 115ms 拖过阈值、松手速度 1500pt/s，
    /// 每次间隔 700ms（离场 250ms + 下一张升起 600ms 基本走完）。PerfDryRun 下收藏 / 垃圾桶只改内存。
    private func runAutoVertical(size: CGSize, insets: EdgeInsets) {
        let n = PerfAutoSwipe.count, up = PerfAutoSwipe.dir == "up"
        Task { @MainActor in
            dismissTutorial()
            try? await Task.sleep(for: .milliseconds(PerfAutoSwipe.delayMs))
            os_signpost(.begin, log: PerfLog.log, name: "autoSwipe")
            for _ in 0..<n {
                if session.isOnSummary {
                    advance(-1, size: size)
                    try? await Task.sleep(for: .milliseconds(700))
                    continue
                }
                let sign: CGFloat = up ? -1 : 1
                let span = ReviewTokens.verticalThreshold * 1.6
                let steps = 14
                axis = nil
                begin(.vertical, CGSize(width: 0, height: sign * ReviewTokens.touchSlop), fingerX: size.width / 2, width: size.width)
                for i in 1...steps {
                    let p = CGFloat(i) / CGFloat(steps)
                    update(CGSize(width: up ? 0 : PerfAutoSwipe.dockDx * p, height: sign * (ReviewTokens.touchSlop + span * p)), size: size)
                    try? await Task.sleep(for: .milliseconds(8))
                }
                releaseVertical(vy: sign * 1500, size: size, insets: insets)
                try? await Task.sleep(for: .milliseconds(700))
            }
            os_signpost(.end, log: PerfLog.log, name: "autoSwipe")
            FrameMonitor.shared.stop(up ? "review-auto-up" : "review-auto-down")
        }
    }

    private var endAxis: ReviewGestureEnd.Axis? {
        switch axis {
        case .horizontal: return .horizontal
        case .vertical: return .vertical
        case .pan: return .pan
        case nil: return nil
        }
    }

    private func decideAxis(_ t: CGSize) -> DragAxis? {
        let ax = abs(t.width), ay = abs(t.height)
        if ax >= ay * ReviewTokens.directionRatio && ax > 0 { return .horizontal }
        if ay >= ax * ReviewTokens.directionRatio && ay > 0 { return .vertical }
        return nil
    }

    /// `fingerX` 是定方向那一刻手指的横坐标，下滑横拨切袋据此判断离屏幕边缘还剩多远。
    private func begin(_ a: DragAxis, _ t: CGSize, fingerX: CGFloat, width: CGFloat) {
        FrameMonitor.shared.start()
        // 上一张还在飞进袋口时又开始拖：托盘不再停着等它（飞入自己按原来的落点飞完）。
        if dockHoldFlightId != nil {
            dockHoldFlightId = nil
            stageMotion.releaseDockHold()
        }
        axis = a
        // 定方向那一刻扣掉 touch slop，跟手不跳
        let along = a == .horizontal ? t.width : t.height
        slop = (along < 0 ? -1 : 1) * min(ReviewTokens.touchSlop, abs(along))
        if a == .horizontal || a == .vertical {
            // 进度条不跟这面旗子走：横滑它留着，竖滑仍走原来的 chromeAlpha 淡出。
            pinPlayback()
            cancelDetailsToggle()
            hideDetails()
        }
        if a == .vertical {
            ReviewHaptics.prepare()
            drag.set(0)
            let targets = session.dropTargets
            dockTargetsSnapshot = targets
            let defaultIdx = targets.firstIndex(of: session.defaultDropTarget) ?? 0
            stageMotion.beginVertical(
                photoId: session.currentPhoto?.id,
                defaultDockIndex: defaultIdx,
                dockCount: targets.count,
                startX: fingerX,
                lockDx: t.width,
                width: width
            )
            chromeAlpha.set(0, duration: 0.08, reduce: reduceMotion)
        } else {
            drag.cancelSpring()
            stageMotion.resetVerticalImmediate()
            dockTargetsSnapshot = []
        }
    }

    private func update(_ t: CGSize, size: CGSize) {
        switch axis {
        case .horizontal:
            let raw = ReviewGestureEnd.displacement(raw: t.width, slop: slop)
            let hasPrev = page(at: session.index - 1) != nil
            let hasNext = page(at: session.index + 1) != nil
            if (raw > 0 && !hasPrev) || (raw < 0 && !hasNext) {
                drag.set(ReviewMath.edgeResistance(raw, length: size.width * 0.3))
            } else {
                drag.set(raw)
            }
        case .vertical:
            stageMotion.updateVertical(
                dy: ReviewGestureEnd.displacement(raw: t.height, slop: slop),
                dx: t.width,
                isSummary: session.isOnSummary,
                reduce: reduceMotion,
                cue: cueModel
            )
        case .pan, .none:
            break
        }
    }

    /// 手势结束后的下一轮主循环：正常抬起时 onEnded 已经把 axis 清掉；还没清 = 被系统取消了，按「没过阈值松手」弹回。
    private func dragCancelledIfNeeded(size: CGSize) {
        pinched = false
        guard let a = axis else { return }
        axis = nil
        switch a {
        case .horizontal:
            drag.settle(from: drag.dx, velocity: 0, snappy: false, reduce: reduceMotion)
            releasePlayback(after: DarkroomMotion.long)
        case .vertical:
            stageMotion.settleVertical(velocity: 0, reduce: reduceMotion, cue: cueModel)
            chromeAlpha.set(1, duration: DarkroomMotion.short, reduce: reduceMotion)
            releasePlayback(after: DarkroomMotion.long)
        case .pan:
            break
        }
    }

    /// 捏合被系统取消：onEnded 没来，pinchBase 还在 —— 按正常松手收尾（低于 1× 弹回）。
    private func pinchCancelledIfNeeded(size: CGSize, insets: EdgeInsets) {
        guard pinchBase != nil else { return }
        pinchEnded(size: size, insets: insets)
    }

    private func releaseHorizontal(vx: CGFloat, size: CGSize) {
        let dx = drag.dx
        let dir = ReviewMath.horizontalRelease(dx: dx, vx: vx, width: size.width)
        let hasPrev = page(at: session.index - 1) != nil
        let hasNext = page(at: session.index + 1) != nil
        axis = nil
        if dir == -1 && hasNext {
            advance(-1, size: size, velocity: vx)
        } else if dir == 1 && hasPrev {
            advance(1, size: size, velocity: vx)
        } else {
            drag.settle(from: dx, velocity: vx, snappy: false, reduce: reduceMotion)
            releasePlayback(after: DarkroomMotion.long)
        }
    }

    /// 翻页：先换下标，同时把位移接上（下一张加上屏宽），再只把位移弹回 0。
    /// 弹簧写在 `drag` 上，不走这一页的 `withAnimation`，顶栏和进度条不跟着每帧重算。
    /// direction: -1 = 下一张，+1 = 上一张。
    private func advance(_ direction: Int, size: CGSize, velocity: CGFloat = 0) {
        // 只有用户翻页才关教学（Android：页面 settle 到别的页）；重建页序导致的 index 变化不算
        if playbackPinnedId == nil, session.currentPhoto != nil { pinPlayback() }
        cancelDetailsToggle()
        hideDetails()
        dismissTutorial()
        let fromDay = session.currentPhoto.map { ReviewSessionModel.dayKey($0.creationDate) }
        let connected = ReviewPageShift.connectedOffset(dx: drag.dx, direction: direction, width: size.width)
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) {
            if direction < 0 { session.goNext() } else { session.goPrevious() }
        }
        drag.settle(from: connected, velocity: velocity, snappy: true, reduce: reduceMotion)
        let toDay = session.currentPhoto.map { ReviewSessionModel.dayKey($0.creationDate) }
        if fromDay != nil, toDay != nil, fromDay != toDay { ReviewHaptics.tick() }
        releasePlayback(after: DarkroomMotion.medium)
    }

    private func releaseVertical(vy: CGFloat, size: CGSize, insets: EdgeInsets) {
        if session.isOnSummary {
            axis = nil
            dockTargetsSnapshot = []
            stageMotion.settleVertical(velocity: vy, reduce: reduceMotion, cue: cueModel)
            return
        }
        let release = ReviewMath.verticalRelease(dy: stageMotion.dy, vy: vy, dockUnlocked: stageMotion.dockUnlocked)
        guard release != .none, let photo = session.currentPhoto else {
            stageMotion.settleVertical(velocity: vy, reduce: reduceMotion, cue: cueModel)
            axis = nil
            dockTargetsSnapshot = []
            chromeAlpha.set(1, duration: DarkroomMotion.short, reduce: reduceMotion)
            releasePlayback(after: DarkroomMotion.long)
            return
        }
        if release == .up {
            dockTargetsSnapshot = []
            triggerTrash(photo, vy: vy, size: size, insets: insets)
            return
        }
        let targets = dockTargetsSnapshot.isEmpty ? session.dropTargets : dockTargetsSnapshot
        let idx = min(max(0, stageMotion.dockIndex), max(0, targets.count - 1))
        let target = targets.indices.contains(idx) ? targets[idx] : ReviewDropTarget.first(for: session.scope)
        if case .more = target {
            dockTargetsSnapshot = []
            stageMotion.settleVertical(velocity: vy, reduce: reduceMotion, cue: cueModel)
            axis = nil
            chromeAlpha.set(1, duration: DarkroomMotion.short, reduce: reduceMotion)
            releasePlayback(after: DarkroomMotion.long)
            pickerMode = .fileCurrent
            return
        }
        fileDown(photo, target: target, slot: idx, targets: targets, vy: vy, size: size, insets: insets)
    }

    /// 下滑收进 `target`（收藏 / 取消收藏 / 相册）。`slot` 是它在托盘 `targets` 里的格子，照片飞进那一格。
    private func fileDown(_ photo: PhotoItem, target: ReviewDropTarget, slot: Int, targets: [ReviewDropTarget], vy: CGFloat, size: CGSize, insets: EdgeInsets) {
        switch target {
        case .favorite:
            triggerFavorite(photo, unfavorite: false, slot: slot, targets: targets, vy: vy, size: size, insets: insets)
        case .unfavorite:
            triggerFavorite(photo, unfavorite: true, slot: slot, targets: targets, vy: vy, size: size, insets: insets)
        case .album(let album):
            triggerAlbum(photo, album: album, slot: slot, targets: targets, vy: vy, size: size, insets: insets)
        case .more:
            settleBlockedVertical(vy: vy)
        }
    }

    /// 读屏自定义操作：和过阈值松手走同一条路径（离场 + 撤回条）。下滑收进当前默认袋。
    private func a11ySwipe(trash: Bool, size: CGSize, insets: EdgeInsets) {
        guard !session.isOnSummary, let photo = session.currentPhoto, compressQueue?.activeSourceId != photo.id else { return }
        hideDetails()
        if trash {
            triggerTrash(photo, vy: -1500, size: size, insets: insets)
        } else {
            let targets = session.dropTargets
            let target = session.defaultDropTarget
            let slot = targets.firstIndex(of: target) ?? 0
            dockTargetsSnapshot = targets
            fileDown(photo, target: target, slot: slot, targets: targets, vy: 1500, size: size, insets: insets)
        }
    }

    /// 移入垃圾桶的离场终点（顶部中央上方，相对屏幕中心）。
    private func trashTarget(size: CGSize, insets: EdgeInsets) -> CGPoint {
        CGPoint(x: 0, y: -(size.height / 2 - insets.top - 44))
    }

    private func triggerTrash(_ photo: PhotoItem, vy: CGFloat, size: CGSize, insets: EdgeInsets) {
        guard compressQueue?.activeSourceId != photo.id else {
            settleBlockedVertical(vy: vy)
            return
        }
        let refund: QuotaRefund
        switch entitlement.tryConsume(count: 1) {
        case .allowed(_, let r):
            refund = r
        case .insufficient(let needed, _, _):
            settleBlockedVertical(vy: vy)
            entitlement.presentUnlock(from: unlockScope, reason: .quotaReached(needed: needed))
            return
        }

        let now = Date()
        let currentDy = stageMotion.dy
        let e = (entry?.pageId == ReviewPage.photo(photo).id) ? entry : nil
        let target = trashTarget(size: size, insets: insets)
        let flight = ExitFlight(
            page: .photo(photo),
            kind: .up,
            startY: currentDy,
            startScale: ReviewMath.dragScale(currentDy) * (e?.scale(now) ?? 1),
            startSaturation: ReviewMath.dragSaturation(currentDy),
            startBrightness: ReviewMath.dragBrightness(currentDy) * (e?.brightness(now) ?? 1),
            rise: 0,
            target: target,
            start: now
        )
        let bannerBefore = library.activeUndo?.shownAt
        let activeRefund = refund.totalCount > 0 ? refund : nil
        var appliedCount = 0
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) {
            if !reduceMotion {
                flights.append(StageFlight(path: flight))
                cueModel.startReleaseFade(.trash, reduce: reduceMotion)
            }
            appliedCount = session.applyVertical(favorite: false, unfavorite: false, trash: true, library: library, quotaRefund: activeRefund)
            if appliedCount == 0, let activeRefund {
                entitlement.refund(activeRefund)
            }
            if let b = library.activeUndo, b.shownAt != bannerBefore, b.sampleId == photo.id {
                decorateUndo(for: photo, trash: true)
                lastActed = (photo, .up, target, ReviewTokens.exitEndScale)
            }
            finishVerticalTransition(now: now)
        }
        finalizeVerticalPostActions(photo: photo)
        let fid = flight.id
        DispatchQueue.main.asyncAfter(deadline: .now() + ReviewTokens.exitDuration + 0.02) {
            flights.removeAll { $0.id == fid }
        }
    }

    private func triggerFavorite(_ photo: PhotoItem, unfavorite: Bool, slot: Int, targets: [ReviewDropTarget], vy: CGFloat, size: CGSize, insets: EdgeInsets) {
        guard compressQueue?.activeSourceId != photo.id else {
            settleBlockedVertical(vy: vy)
            return
        }
        let chargesQuota = !unfavorite
        let refund: QuotaRefund
        if chargesQuota {
            switch entitlement.tryConsume(count: 1) {
            case .allowed(_, let r):
                refund = r
            case .insufficient(let needed, _, _):
                settleBlockedVertical(vy: vy)
                entitlement.presentUnlock(from: unlockScope, reason: .quotaReached(needed: needed))
                return
            }
        } else {
            refund = .none
        }

        let now = Date()
        let target: ReviewDropTarget = unfavorite ? .unfavorite : .favorite
        let flight = makeDockFlight(photo, target: target, slot: slot, targets: targets, dy: stageMotion.dy, now: now, size: size, insets: insets)
        let bannerBefore = library.activeUndo?.shownAt
        let activeRefund = refund.totalCount > 0 ? refund : nil
        var appliedCount = 0
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) {
            if let flight { startDockFlight(flight) }
            cueModel.startReleaseFade(ReviewCueModel.ReleaseKind(ReviewDockTint.of(target)), reduce: reduceMotion)
            if unfavorite {
                appliedCount = session.applyVertical(favorite: false, unfavorite: true, trash: false, library: library)
            } else {
                appliedCount = session.applyVertical(favorite: true, unfavorite: false, trash: false, library: library, quotaRefund: activeRefund)
            }
            if appliedCount == 0, let activeRefund {
                entitlement.refund(activeRefund)
            }
            if let b = library.activeUndo, b.shownAt != bannerBefore, b.sampleId == photo.id {
                decorateUndo(for: photo, trash: false)
                lastActed = undoOrigin(photo, flight: flight, size: size, insets: insets)
            }
            finishVerticalTransition(now: now)
        }
        finalizeVerticalPostActions(photo: photo)
    }

    /// 归入相册要等 PhotoKit 写完。照片在松手那一刻就开始飞向袋口（不在原地等写入），舞台上这一页先藏起来；
    /// 写完再换下一张。写入失败或额度不够：飞入收掉，这一张从暗处重新升起。
    private func triggerAlbum(_ photo: PhotoItem, album: FilingAlbumRef, slot: Int, targets: [ReviewDropTarget], vy: CGFloat, size: CGSize, insets: EdgeInsets) {
        guard compressQueue?.activeSourceId != photo.id, !session.isWritingAlbum else {
            settleBlockedVertical(vy: vy)
            return
        }
        let now = Date()
        let pageId = ReviewPage.photo(photo).id
        let flight = makeDockFlight(photo, target: .album(album), slot: slot, targets: targets, dy: stageMotion.dy, now: now, size: size, insets: insets)
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) {
            if let flight {
                startDockFlight(flight)
                filingHiddenPageId = pageId
            }
            cueModel.startReleaseFade(.album, reduce: reduceMotion)
            stageMotion.resetVerticalImmediate()
            cueModel.resetPop()
            axis = nil
            drag.set(0)
        }
        chromeAlpha.set(1, duration: DarkroomMotion.short, reduce: reduceMotion)
        Task { @MainActor in
            let result: ReviewSessionModel.FilingResult?
            do {
                result = try await session.fileCurrentToAlbum(album.id, entitlement: entitlement)
            } catch {
                result = nil
            }
            var t = Transaction(); t.disablesAnimations = true
            if case .filed = result {
                withTransaction(t) {
                    if filingHiddenPageId == pageId { filingHiddenPageId = nil }
                    lastActed = undoOrigin(photo, flight: flight, size: size, insets: insets)
                    finishVerticalTransition(now: Date())
                }
                finalizeVerticalPostActions(photo: photo)
                return
            }
            withTransaction(t) {
                if filingHiddenPageId == pageId { filingHiddenPageId = nil }
                if let flight { endDockFlight(flight.id) }
                if !reduceMotion { entry = EntryAnim(pageId: pageId, start: Date()) }
            }
            releasePlayback(after: DarkroomMotion.long)
            if case .quotaReached(let needed) = result {
                entitlement.presentUnlock(from: unlockScope, reason: .quotaReached(needed: needed))
            }
        }
    }

    private func handlePickerTarget(_ target: ReviewDropTarget, mode: ReviewTargetPickerMode, size: CGSize, insets: EdgeInsets) {
        pickerMode = nil
        switch mode {
        case .selectDefault:
            session.selectDefaultDropTarget(target)
        case .fileCurrent:
            guard let photo = session.currentPhoto else { return }
            let targets = session.dropTargets
            // 面板里选的相册不一定在托盘那 3 只袋子里：不在就落进「更多」那一格。
            let slot = targets.firstIndex(of: target) ?? max(0, targets.count - 1)
            dockTargetsSnapshot = targets
            fileDown(photo, target: target, slot: slot, targets: targets, vy: 1200, size: size, insets: insets)
        }
    }

    private func handlePickerCreate(title: String, mode: ReviewTargetPickerMode, size: CGSize, insets: EdgeInsets) {
        pickerMode = nil
        let fileCurrent = (mode == .fileCurrent)
        guard let photo = session.currentPhoto else {
            Task { _ = try? await session.createAlbum(title: title, fileCurrent: false, entitlement: entitlement) }
            return
        }
        // 新相册还不在托盘里：照片落进「更多」那一格。托盘按点下去那一刻的格子停住。
        let targets = session.dropTargets
        Task { @MainActor in
            do {
                guard let created = try await session.createAlbum(title: title, fileCurrent: fileCurrent, entitlement: entitlement) else { return }
                guard fileCurrent else { return }
                switch created.result {
                case .quotaReached(let needed):
                    entitlement.presentUnlock(from: unlockScope, reason: .quotaReached(needed: needed))
                case .unavailable:
                    break
                case .filed:
                    let now = Date()
                    let slot = max(0, targets.count - 1)
                    let flight = makeDockFlight(photo, target: .more, slot: slot, targets: targets, dy: 0, now: now, size: size, insets: insets)
                    var t = Transaction(); t.disablesAnimations = true
                    withTransaction(t) {
                        dockTargetsSnapshot = targets
                        if let flight { startDockFlight(flight) }
                        cueModel.startReleaseFade(.album, reduce: reduceMotion)
                        lastActed = undoOrigin(photo, flight: flight, size: size, insets: insets)
                        finishVerticalTransition(now: now)
                    }
                    finalizeVerticalPostActions(photo: photo)
                }
            } catch {
                // 相册创建或写入失败，停留在当前页，不悄悄吞掉状态变化。
            }
        }
    }

    private func settleBlockedVertical(vy: CGFloat) {
        stageMotion.settleVertical(velocity: vy, reduce: reduceMotion, cue: cueModel)
        axis = nil
        dockTargetsSnapshot = []
        chromeAlpha.set(1, duration: DarkroomMotion.short, reduce: reduceMotion)
        releasePlayback(after: DarkroomMotion.long)
    }

    /// 从松手那一刻照片的实际位置和大小起飞。只飞照片本身（缩成小相纸），没铺满时的环境光原地淡掉。
    /// 系统减弱动态效果或这张图还没解出来时不飞（nil）。
    private func makeDockFlight(_ photo: PhotoItem, target: ReviewDropTarget, slot: Int, targets: [ReviewDropTarget], dy: CGFloat, now: Date, size: CGSize, insets: EdgeInsets) -> DockFlight? {
        guard !reduceMotion, !targets.isEmpty, let visual = images.visual(photo.id) else { return nil }
        let e = (entry?.pageId == ReviewPage.photo(photo).id) ? entry : nil
        let scale = ReviewMath.dragScale(dy) * (e?.scale(now) ?? 1)
        let fitted = ZoomClamp.fit(pixelWidth: photo.asset.pixelWidth, pixelHeight: photo.asset.pixelHeight,
                                   screen: size, top: insets.top, bottom: insets.bottom)
        let box = CGSize(width: size.width, height: size.height - insets.top - insets.bottom)
        let letterboxed = ReviewMath.isLetterboxed(fitted.size, in: box)
        let pageCorner = ReviewTokens.liftCorner * ReviewMath.cueProgress(dy) * scale
        let geometry = ReviewDockGeometry(count: targets.count, screen: size, safeBottom: insets.bottom, landscape: size.width > size.height)
        let path = ReviewDockFlightPath(
            startCenter: CGPoint(x: size.width / 2, y: size.height / 2 + dy + fitted.centerShiftY * scale),
            startSize: CGSize(width: fitted.size.width * scale, height: fitted.size.height * scale),
            startCorner: letterboxed ? 0 : pageCorner,
            geometry: geometry,
            slot: min(max(0, slot), targets.count - 1),
            landing: ReviewDockTint.landing(target)
        )
        let plate: DockFlight.Plate? = (letterboxed ? visual.glow : nil).map { glow in
            DockFlight.Plate(
                image: glow,
                frame: CGRect(x: size.width * (1 - scale) / 2, y: size.height * (1 - scale) / 2 + dy,
                              width: size.width * scale, height: size.height * scale),
                corner: pageCorner
            )
        }
        let trails = ReviewDockTint.of(target) == .amber
        return DockFlight(
            photoId: photo.id,
            path: path,
            image: visual.image,
            plate: plate,
            trailGlow: trails ? AfterimageGlow.shared.glow(for: fitted.size) : nil,
            fit: fitted.size,
            trails: trails,
            centerShiftY: fitted.centerShiftY,
            slot: min(max(0, slot), targets.count - 1),
            start: now
        )
    }

    /// 托盘停在这次命中的格子上等照片飞进去；飞完再收托盘、放回底部胶囊。
    private func startDockFlight(_ flight: DockFlight) {
        dockFlights.append(flight)
        stageMotion.holdDock(index: flight.slot)
        dockHoldFlightId = flight.id
        let fid = flight.id
        DispatchQueue.main.asyncAfter(deadline: .now() + flight.life + 0.02) {
            endDockFlight(fid)
        }
    }

    private func endDockFlight(_ id: UUID) {
        dockFlights.removeAll { $0.id == id }
        if dockHoldFlightId == id {
            dockHoldFlightId = nil
            stageMotion.releaseDockHold()
            // 托盘淡出的这一下仍按停住时的格子画：归入相册后「刚用过」会把袋子挪到前面，马上换会看到格子跳位。
            DispatchQueue.main.asyncAfter(deadline: .now() + DarkroomMotion.micro) {
                if dockHoldFlightId == nil, axis == nil { dockTargetsSnapshot = [] }
            }
        }
    }

    /// 撤回飞回的起点：收进底片袋的从袋口那张小相纸飞回；没飞（减弱动态效果）时从托盘中间。
    private func undoOrigin(_ photo: PhotoItem, flight: DockFlight?, size: CGSize, insets: EdgeInsets) -> (photo: PhotoItem, kind: ExitKind, target: CGPoint, scale: CGFloat) {
        if let flight {
            let s = flight.path.endSize.width / max(1, flight.fit.width)
            let c = flight.path.hoverCenter
            return (photo, .down, CGPoint(x: c.x - size.width / 2, y: c.y - size.height / 2 - flight.centerShiftY * s), s)
        }
        return (photo, .down, CGPoint(x: 0, y: size.height / 2 - insets.bottom - ReviewDockGeometry.slotHeight), ReviewTokens.exitEndScale)
    }

    private func finishVerticalTransition(now: Date) {
        stageMotion.resetVerticalImmediate()
        cueModel.resetPop()
        axis = nil
        drag.set(0)
        if !reduceMotion, let next = session.pages.indices.contains(session.index) ? session.pages[session.index] : nil {
            entry = EntryAnim(pageId: next.id, start: now)
        }
    }

    private func finalizeVerticalPostActions(photo: PhotoItem) {
        ReviewPrefs.recordSwipe()
        hideDetails()
        dismissTutorial()
        chromeAlpha.set(1, duration: DarkroomMotion.short, reduce: reduceMotion)
        if playbackPinnedId == nil {
            playbackPinnedId = photo.id
            playback.pauseForGesture()
        }
        releasePlayback(after: ReviewTokens.exitDuration)
        let started = entry?.start
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.62) {
            if let en = entry, en.start == started, en.undoFrom == nil { entry = nil }
        }
    }

    /// 撤回：照片从去处减速飞回中央，后半段重新显影（Android ExitPath.undoPose）。
    private func undo(size: CGSize, insets: EdgeInsets) {
        guard let banner = library.activeUndo else { return }
        if case .filed = banner.kind {
            let acted = lastActed
            let currentBeforeUndo = page(at: session.index)
            Task { @MainActor in
                let ok = (try? await session.undoFiling(entitlement: entitlement)) ?? false
                guard ok, let acted, banner.sampleId == acted.photo.id else { return }
                flyBack(acted, receding: currentBeforeUndo)
            }
            return
        }
        // 撤回条不是这次清理页动作出的（或已对不上，或压缩仅恢复原片不撤当前页）：只撤图库状态，不往页序里插照片
        guard !banner.keepPage, let acted = lastActed, banner.sampleId == acted.photo.id else { library.undoLast(); return }
        guard library.undoLast() else { return }
        let before = page(at: session.index)
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) { session.reinsert(acted.photo) }
        flyBack(acted, receding: before)
    }

    private func flyBack(_ acted: (photo: PhotoItem, kind: ExitKind, target: CGPoint, scale: CGFloat), receding before: ReviewPage?) {
        let now = Date()
        let pageId = ReviewPage.photo(acted.photo).id
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) {
            flights.removeAll { $0.page.id == pageId }
            for f in dockFlights where f.photoId == acted.photo.id { endDockFlight(f.id) }
            if filingHiddenPageId == pageId { filingHiddenPageId = nil }
            receding = reduceMotion ? nil : before
            if !reduceMotion {
                entry = EntryAnim(pageId: pageId, start: now, undoFrom: acted.target, undoKind: acted.kind, undoScale: acted.scale)
            }
            lastActed = nil
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + ReviewTokens.undoFlight + 0.02) {
            if let en = entry, en.start == now { entry = nil; receding = nil }
        }
    }

    // MARK: - Zoom（Android ReviewStageState.onPinch / onDoubleTap / clampZoomOffset）

    private func pinchGesture(size: CGSize, insets: EdgeInsets) -> some Gesture {
        MagnifyGesture(minimumScaleDelta: 0.01)
            .onChanged { v in
                guard session.currentPhoto != nil, !session.isOnSummary else { return }
                if pinchBase == nil {
                    pinched = true
                    cancelDetailsToggle()
                    if axis == .horizontal || axis == .vertical {
                        // 拖动中第二根手指落下：取消拖动，切到缩放。缩放本身不暂停。
                        drag.settle(from: drag.dx, velocity: 0, snappy: false, reduce: reduceMotion)
                        stageMotion.settleVertical(velocity: 0, reduce: reduceMotion, cue: cueModel)
                        chromeAlpha.set(1, duration: DarkroomMotion.short, reduce: reduceMotion)
                        releasePlayback(after: DarkroomMotion.long)
                    }
                    pinchBase = (stageMotion.zoom, stageMotion.zoomOffset)
                    if stageMotion.zoom >= GestureTokensIOS.zoomRestMin { stageMotion.rawZoom = stageMotion.zoom }
                    axis = nil
                }
                guard let base = pinchBase else { return }
                let raw = min(GestureTokensIOS.zoomMax, max(0.1, (base.zoom >= 1 ? base.zoom : stageMotion.rawZoom) * v.magnification))
                let newZoom = GestureTokensIOS.pinchResistance(raw)
                // 以捏合中心为锚：offset' = (offset − c)·k + c
                let c = CGSize(width: v.startLocation.x - size.width / 2, height: v.startLocation.y - size.height / 2)
                let k = newZoom / max(0.01, base.zoom)
                stageMotion.setPinch(
                    zoom: newZoom,
                    rawZoom: raw,
                    offset: CGSize(width: (base.offset.width - c.width) * k + c.width, height: (base.offset.height - c.height) * k + c.height)
                )
            }
            .onEnded { _ in pinchEnded(size: size, insets: insets) }
    }

    private func pinchEnded(size: CGSize, insets: EdgeInsets) {
        pinchBase = nil
        // 捏合期间单指拖动没被识别（两指对称张合，重心没动）：拖动的 onEnded 不会来清 pinched，下一次滑动会被整个吞掉
        if !dragLive { pinched = false }
        if stageMotion.zoom < GestureTokensIOS.zoomRestMin {
            stageMotion.animateZoom(to: 1, offset: .zero, bouncy: true, reduce: reduceMotion)
        } else {
            let clamped = clampZoomOffset(stageMotion.zoomOffset, stageMotion.zoom, size: size, insets: insets)
            stageMotion.animateZoom(to: stageMotion.zoom, offset: clamped, bouncy: false, reduce: reduceMotion)
        }
    }

    private func doubleTap(at loc: CGPoint, size: CGSize, insets: EdgeInsets) {
        guard session.currentPhoto != nil, !tutorialVisible else { return }
        let target: CGFloat = stageMotion.zoom > 1.01 ? 1 : GestureTokensIOS.doubleTapScale
        let off: CGSize = target == 1 ? .zero : clampZoomOffset(
            CGSize(width: (loc.x - size.width / 2) * (1 - target), height: (loc.y - size.height / 2) * (1 - target)), target, size: size, insets: insets)
        stageMotion.animateZoom(to: target, offset: off, bouncy: false, reduce: reduceMotion)
    }

    /// 放大后没超出屏幕的那一轴不能拖，超出的拖到照片边缘为止。矩形与 photoPage 同一个安全区 fit。
    private func clampZoomOffset(_ o: CGSize, _ z: CGFloat, size: CGSize, insets: EdgeInsets) -> CGSize {
        guard z > 1, let photo = session.currentPhoto else { return .zero }
        let fitted = ZoomClamp.fit(pixelWidth: photo.asset.pixelWidth, pixelHeight: photo.asset.pixelHeight, screen: size, top: insets.top, bottom: insets.bottom)
        return ZoomClamp.offset(proposed: o, zoom: z, fit: fitted.size, screen: size, centerShiftY: fitted.centerShiftY)
    }

    private func resetZoom() {
        pinchBase = nil
        stageMotion.resetZoomImmediate()
    }

    private func dismissTutorial() {
        guard tutorial else { return }
        tutorial = false
        ReviewPrefs.markTutorialSeen()
    }

    /// 抬手后再等 120ms。双击或拖动若先认出来，就取消，不靠「下一指按下」去撤。
    private func scheduleDetailsToggle() {
        detailsTask?.cancel()
        guard Date() >= suppressDetailsUntil else { return }
        guard axis == nil, tutorialVisible == false, let photo = session.currentPhoto else { return }
        if initialDatePeek {
            datePeekTask?.cancel()
            datePeekTask = nil
            initialDatePeek = false
        }
        guard PlaybackRules.reviewPhotoTap(
            isVideo: pageIsVideo(photo),
            playing: playback.isPlaying,
            transportShown: transportShown,
            detailsOpen: showDetails
        ) != nil else { return }
        detailsTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(ReviewTapChrome.showDelayMs))
            guard !Task.isCancelled else { return }
            guard Date() >= suppressDetailsUntil else { return }
            guard axis == nil, !tutorialVisible, let photo = session.currentPhoto else { return }
            let before = (details: showDetails, transport: transportShown)
            switch PlaybackRules.reviewPhotoTap(
                isVideo: pageIsVideo(photo),
                playing: playback.isPlaying,
                transportShown: transportShown,
                detailsOpen: showDetails
            ) {
            case .toggleTransport(let show):
                transportShown = show
                tapUndo = before
            case .toggleDetails(let show):
                showDetails = show
                tapUndo = before
            case nil:
                break
            }
            detailsTask = nil
        }
    }

    /// 撤掉这一下单击改过的显隐，不再播淡出。双击认出来时用。
    private func revertTapChrome() {
        guard let undo = tapUndo else { return }
        tapUndo = nil
        suppressDetailsUntil = Date().addingTimeInterval(ReviewTapChrome.doubleTapWindow)
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) {
            showDetails = undo.details
            transportShown = undo.transport
        }
    }

    private func cancelDetailsToggle() {
        detailsTask?.cancel()
        detailsTask = nil
        tapUndo = nil
    }

    /// 拖动一开始就收，不跟进度条的淡出。松手后的 chromeAlpha 还原不会把它再打开。
    private func hideDetails() {
        detailsTask?.cancel()
        detailsTask = nil
        tapUndo = nil
        if initialDatePeek {
            datePeekTask?.cancel()
            datePeekTask = nil
            initialDatePeek = false
        }
        guard showDetails else { return }
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) { showDetails = false }
    }

    private func startInitialDatePeek() {
        datePeekTask?.cancel()
        initialDatePeek = true
        datePeekTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.0))
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .timingCurve(0.2, 0, 0, 1, duration: DarkroomMotion.short)) {
                initialDatePeek = false
            }
            datePeekTask = nil
        }
    }

    private func triggerShuffleDay() {
        guard let onShuffleDay else { return }
        cancelDetailsToggle()
        datePeekTask?.cancel()
        playback.clear()
        library.flushDeferredSeen()
        onShuffleDay()
    }

    // MARK: - Playback

    /// `withAnimation` 会立刻把 dx 写成 0，弹簧只活在渲染里。停稳靠这次手势的 token，不看 dx。
    private var playbackSettled: Bool {
        !reviewTransitioning && !playbackUnsettled && playbackPinnedId == nil && axis != .horizontal && axis != .vertical
    }

    private var playbackHostPhotoId: String? {
        if let playbackPinnedId { return playbackPinnedId }
        guard let photo = session.currentPhoto, playback.loaded?.id == photo.id, !playback.loadFailed else { return nil }
        return photo.id
    }

    /// 已知视频加载失败仍算视频，中心键留下可以重试。实况照片不是视频。
    private func pageIsVideo(_ photo: PhotoItem) -> Bool { photo.isVideo }

    private func isCurrentMotion(_ photo: PhotoItem) -> Bool {
        playback.loaded?.id == photo.id && playback.loaded?.kind == .motion && !playback.loadFailed
    }

    private func playbackChrome(for photo: PhotoItem) -> PlaybackChromeState {
        let identified = playback.loaded?.id == photo.id
        let video = pageIsVideo(photo)
        let failed = identified && playback.loadFailed
        let phase = PlaybackRules.phase(
            started: playback.started, userPaused: playback.userPaused, ended: playback.ended, playing: playback.isPlaying)
        let awaiting = video && !failed && PlaybackRules.awaitingAutoplay(
            animationsEnabled: !reduceMotion,
            settled: playbackSettled && (identified || playback.loaded == nil),
            resumed: playback.resumed,
            started: playback.started,
            userPaused: playback.userPaused,
            ended: playback.ended)
        return PlaybackRules.chrome(
            isVideo: video && (identified || playback.loaded == nil),
            phase: phase,
            // 展开转场期间必须把 `reviewTransitioning && !closing` 计入 `gestureActive`，
            // 否则 `playbackSettled == false` 会关掉 `awaitingAutoplay`，导致落地淡入顶栏时播放/返回/压缩/进度条闪一下消失。
            gestureActive: (reviewTransitioning && !closing) || playbackUnsettled || axis == .horizontal || axis == .vertical,
            pinnedOrExiting: playbackPinnedId != nil,
            awaitingAutoplay: awaiting,
            transportShown: transportShown)
    }

    private func effectiveDetails(_ chrome: PlaybackChromeState, photo: PhotoItem) -> Bool {
        switch chrome.details {
        case .hidden: return false
        case .shown: return true
        case .keep: return showDetails && !tutorialVisible
        }
    }

    private func loadCurrentPlayback() {
        guard playbackPinnedId == nil else { return }
        if let photo = session.currentPhoto {
            playback.ensureLoaded(id: photo.id, asset: photo.asset)
            if let next = page(at: session.index + 1), case .photo(let item) = next {
                LiveVideoCache.prefetch(item.asset)
                EmbeddedMotionCache.prefetch(item.asset)
            }
        } else {
            playback.clear()
        }
        playback.applyMute(remembered: playbackMuted)
    }

    private func pinPlayback() {
        playbackHoldToken += 1
        playbackUnsettled = true
        if playbackPinnedId == nil { playbackPinnedId = session.currentPhoto?.id }
        playback.pauseForGesture()
        EmbeddedMotionCache.cancelPrefetch()
        LiveVideoCache.cancelPrefetch()
        transportShown = false
    }

    private func releasePlayback(after seconds: Double) {
        playbackHoldToken += 1
        let token = playbackHoldToken
        playbackUnsettled = true
        let delay = reduceMotion ? 0 : seconds
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            guard token == playbackHoldToken, axis == nil else { return }
            playbackUnsettled = false
            playbackPinnedId = nil
            loadCurrentPlayback()
        }
    }

    @ViewBuilder
    private func videoPlate(_ page: ReviewPage, size: CGSize, insets: EdgeInsets) -> some View {
        if case .photo(let photo) = page, photo.id == playbackHostPhotoId, photo.id == playback.loaded?.id {
            let fitted = ZoomClamp.fit(
                pixelWidth: photo.asset.pixelWidth, pixelHeight: photo.asset.pixelHeight,
                screen: size, top: insets.top, bottom: insets.bottom)
            PlaybackSurface(
                player: playback.player,
                fadeOut: playback.loaded?.kind == .motion && playback.ended,
                animateFade: !reduceMotion
            )
            .frame(width: fitted.size.width, height: fitted.size.height)
            .offset(y: fitted.centerShiftY)
            .allowsHitTesting(false)
        }
    }

    /// 照片左下角「RAW」。跟页面一起移动缩放，但不进饱和度 / 压暗。详情、教学或撤回胶囊占着底部时淡出。
    @ViewBuilder
    private func rawMark(for page: ReviewPage, size: CGSize, insets: EdgeInsets) -> some View {
        let _ = rawFlagsRev
        if case .photo(let photo) = page, ReviewFileFlagsCache.shared.cachedFlags(for: photo.id)?.raw == true {
            let land = size.width > size.height
            let hidden = showDetails || tutorialVisible
            Text("RAW")
                .font(DarkroomFonts.plexMono(size: 10.5))
                .tracking(0.21)
                .foregroundStyle(DarkroomColors.paper.opacity(0.88))
                .shadow(color: .black.opacity(0.8), radius: 4, y: 1)
                .padding(.leading, land ? 48 + insets.leading : 16)
                .padding(.bottom, insets.bottom + (land ? 20 : 32))
                .opacity(hidden ? 0 : 1)
                .animation(.timingCurve(0.2, 0, 0, 1, duration: hidden ? DarkroomMotion.micro : DarkroomMotion.short), value: hidden)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    // MARK: - Helpers

    /// 清理页撤回条：单张主文案 + 副文案（「可释放 2.4 MB」/「9月21日 · 第 3 张」）。
    private func decorateUndo(for photo: PhotoItem, trash: Bool) {
        let loc = language.effectiveLocale
        if !trash {
            let sub = L10n.format("undo_sub_position", locale: loc, dateTitle(photo.creationDate), session.positionInDay(photo))
            library.decorateUndo(subtitle: sub)
            return
        }
        if let bytes = AssetSizeCache.shared.cachedBytes(photo.id) {
            let sub = L10n.format("undo_sub_freeable", locale: loc, FileSizeFormatter.format(bytes))
            library.decorateUndo(subtitle: sub)
            return
        }
        let bannerId = library.activeUndo?.id
        Task { @MainActor in
            let info = await AssetSizeCache.shared.loadInfo(for: photo.asset)
            guard let bannerId, library.activeUndo?.id == bannerId else { return }
            let sub = L10n.format("undo_sub_freeable", locale: loc, FileSizeFormatter.format(info.bytes))
            library.decorateUndo(subtitle: sub)
        }
    }

    private func markSeenCurrent() {
        if let p = session.currentPhoto {
            // 性能测量（-cpAutoSwipe）在真机上跑的是用户自己的相册：不写「已看」，不改动用户数据
            if PerfAutoSwipe.count == 0 { library.markSeen([p.id]) }
        }
    }

    private func dateTitle(_ date: Date) -> String {
        if DayKeyRule.isUnknown(date) { return L10n.string("date_unknown", locale: language.effectiveLocale) }
        if randomDay != nil {
            return DateFormatCache.string(date, format: language.isChineseUI ? "yyyy年M月d日" : "MMM d, yyyy", locale: language.effectiveLocale)
        }
        return DateFormatCache.string(date, format: language.isChineseUI ? "M月d日" : "MMM d", locale: language.effectiveLocale)
    }

    private func timeLine(_ date: Date) -> String {
        if DayKeyRule.isUnknown(date) { return "" } // Android reviewMeta：没有拍摄时间时为空
        let base = DateFormatCache.string(date, format: "EEE · HH:mm", locale: language.effectiveLocale)
        if let rd = randomDay {
            return "\(rd.relativeAge) · \(base)"
        }
        return base
    }
}

private struct ReviewFileFlags: Equatable {
    var raw: Bool
}

/// 清理页判断 RAW。结果按 asset id 缓存，body 与拖动手势零同步 PHAssetResource 调用。
private final class ReviewFileFlagsCache: @unchecked Sendable {
    static let shared = ReviewFileFlagsCache()
    private let lock = NSLock()
    private var map: [String: ReviewFileFlags] = [:]

    func cachedFlags(for id: String) -> ReviewFileFlags? {
        lock.lock()
        defer { lock.unlock() }
        return map[id]
    }

    func flags(for asset: PHAsset) -> ReviewFileFlags {
        let id = asset.localIdentifier
        lock.lock()
        if let cached = map[id] { lock.unlock(); return cached }
        lock.unlock()
        let computed = Self.compute(asset)
        lock.lock()
        if let cached = map[id] { lock.unlock(); return cached }
        map[id] = computed
        lock.unlock()
        return computed
    }

    func prefetch(_ assets: [PHAsset], onNewRaw: (@MainActor () -> Void)? = nil) {
        guard !assets.isEmpty else { return }
        DispatchQueue.global(qos: .utility).async {
            var sawRaw = false
            for asset in assets {
                if self.cachedFlags(for: asset.localIdentifier) != nil { continue }
                if self.flags(for: asset).raw { sawRaw = true }
            }
            if sawRaw, let onNewRaw {
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { onNewRaw() }
                }
            }
        }
    }

    private static func compute(_ asset: PHAsset) -> ReviewFileFlags {
        let raw = PHAssetResource.assetResources(for: asset).contains { resource in
            ScopeRules.rawExtensions.contains((resource.originalFilename as NSString).pathExtension.lowercased())
        }
        return ReviewFileFlags(raw: raw)
    }
}

/// 上滑移入垃圾桶的顶部提示圆，不配文字：未过阈值 32pt 中性空心细线圆 + 进度弧；过阈值在同一圆心弹出
/// 56pt 相纸白实心圆 + 1.14 过冲 pop。下滑归档 / 收藏由底部 `ReviewFilingDockTray` 的底片袋承接，不叠提示圆。
struct ReviewCueView: View {
    let past: Bool
    let progress: CGFloat
    let popScale: CGFloat

    private static let paperWarm = Color(red: 0xEE/255, green: 0xEE/255, blue: 0xE2/255)

    var body: some View {
        // 外框固定为徽章尺寸：进度环和徽章共用圆心，过阈值时原地弹出而不是跳位置。
        ZStack {
            if !past {
                let ring = Self.paperWarm.opacity(0.32)
                ZStack {
                    Circle().stroke(ring.opacity(0.45), lineWidth: 1.5)
                    Circle().trim(from: 0, to: progress)
                        .stroke(ring, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    DarkroomIconView(icon: .trash, size: 16)
                        .foregroundStyle(Self.paperWarm.opacity(0.5))
                }
                .frame(width: 32, height: 32)
            } else {
                ZStack {
                    Circle()
                        .fill(DarkroomColors.paper.opacity(0.08))
                        .frame(width: 68, height: 68)
                    Circle()
                        .fill(DarkroomColors.paper)
                        .frame(width: 56, height: 56)
                    DarkroomIconView(icon: .trash, size: 24)
                        .foregroundStyle(DarkroomColors.room)
                }
                .frame(width: 56, height: 56)
                .scaleEffect(popScale)
            }
        }
        .frame(width: 56, height: 56)
    }
}

/// Android GestureTokens 的缩放部分。
enum GestureTokensIOS {
    static let zoomMin: CGFloat = 0.8
    static let zoomRestMin: CGFloat = 1
    static let zoomMax: CGFloat = 3
    static let doubleTapScale: CGFloat = 2
    /// 缩小到 1× 以下继续给阻尼，渐近到 0.8；1× 处斜率为 1，不跳。
    static func pinchResistance(_ raw: CGFloat) -> CGFloat {
        if raw >= zoomRestMin { return raw }
        let room = zoomRestMin - zoomMin
        let x = (zoomRestMin - raw) / room
        return zoomRestMin - room * (1 - 1 / (x + 1))
    }
}

enum PerfAutoSwipe {
    static let count = UserDefaults.standard.integer(forKey: "cpAutoSwipe")
    static let slow = UserDefaults.standard.bool(forKey: "cpAutoSwipeSlow")
    static let forwardOnly = UserDefaults.standard.bool(forKey: "cpAutoSwipeFwd")
    /// h（默认，左右翻页）/ up（上滑移入垃圾桶）/ down（下滑收进底片袋）
    static let dir = UserDefaults.standard.string(forKey: "cpAutoSwipeDir") ?? "h"
    /// down 时锁轴后手指再横移这么多（pt），用来拨到别的袋子。
    static let dockDx = CGFloat(UserDefaults.standard.double(forKey: "cpAutoSwipeDx"))
    /// 开始前等待（ms）：真机挂 Instruments 时要留出 attach 时间
    static let delayMs: Int = { let v = UserDefaults.standard.integer(forKey: "cpAutoSwipeDelay"); return v > 0 ? v : 1500 }()
}

/// 收藏余影外面那圈琥珀光（.c4-trail box-shadow 0 24px 70px rgba(242,169,59,.38)）：按照片显示尺寸预渲染一次，
/// 后台线程用 CIGaussianBlur（σ = 70 / 2）生成、半分辨率，照片区域挖空（CSS 外阴影不画在盒子下面）。
final class AfterimageGlow: @unchecked Sendable {
    static let shared = AfterimageGlow()
    static let margin: CGFloat = 130
    private static let blur: CGFloat = 70
    private static let dropY: CGFloat = 24
    private static let corner: CGFloat = ReviewTokens.liftCorner
    private static let renderScale: CGFloat = 0.5
    private let lock = NSLock()
    private var cache: [String: UIImage] = [:]
    private var pending: Set<String> = []
    private let queue = DispatchQueue(label: "cp.afterimage.glow", qos: .utility)
    private lazy var ci = CIContext(options: [.useSoftwareRenderer: false])

    private static func key(_ fit: CGSize) -> String { "\(Int(fit.width.rounded()))x\(Int(fit.height.rounded()))" }

    func glow(for fit: CGSize) -> UIImage? {
        let k = Self.key(fit)
        lock.lock(); defer { lock.unlock() }
        if cache[k] == nil, !pending.contains(k) { pending.insert(k); queue.async { self.render(fit, key: k) } }
        return cache[k]
    }

    func prepare(_ fits: [CGSize]) {
        for f in fits where f.width > 0 && f.height > 0 { _ = glow(for: f) }
    }

    private func render(_ fit: CGSize, key: String) {
        let s = Self.renderScale
        let full = CGSize(width: fit.width + 2 * Self.margin, height: fit.height + 2 * Self.margin)
        let px = CGSize(width: (full.width * s).rounded(.up), height: (full.height * s).rounded(.up))
        let boxRect = CGRect(x: Self.margin * s, y: Self.margin * s, width: fit.width * s, height: fit.height * s)
        let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 1; fmt.opaque = false
        // 1) 下移 24 的琥珀圆角矩形
        let base = UIGraphicsImageRenderer(size: px, format: fmt).image { ctx in
            UIColor(red: 0xF2/255, green: 0xA9/255, blue: 0x3B/255, alpha: 0.38).setFill()
            UIBezierPath(roundedRect: boxRect.offsetBy(dx: 0, dy: Self.dropY * s), cornerRadius: Self.corner * s).fill()
        }
        // 2) 高斯模糊 σ = blur / 2
        var blurred: UIImage = base
        if let input = CIImage(image: base) {
            let out = input.clampedToExtent().applyingGaussianBlur(sigma: Double(Self.blur / 2 * s)).cropped(to: input.extent)
            if let cg = ci.createCGImage(out, from: input.extent) { blurred = UIImage(cgImage: cg) }
        }
        // 3) 挖掉照片区域
        let final = UIGraphicsImageRenderer(size: px, format: fmt).image { ctx in
            blurred.draw(in: CGRect(origin: .zero, size: px))
            ctx.cgContext.setBlendMode(.clear)
            UIBezierPath(roundedRect: boxRect, cornerRadius: Self.corner * s).fill()
        }
        lock.lock(); cache[key] = final; pending.remove(key)
        if cache.count > 24 { cache.removeAll(); cache[key] = final }
        lock.unlock()
    }
}

/// 清理页舞台的读屏（照片页）：整页一个元素，读拍摄日期；自定义操作「收藏 / 取消收藏」「移入垃圾桶」，上下轻扫（adjustable）翻页。
/// 小结页不合并子元素（「下一天」「回到照片」按钮照常可读）。只加辅助功能信息，不影响绘制与手势。
private struct StageAccessibility: ViewModifier {
    let photo: PhotoItem?
    let favorites: Bool
    let label: String
    let locale: Locale
    let onTrash: () -> Void
    let onFavorite: () -> Void
    let onNext: () -> Void
    let onPrevious: () -> Void

    func body(content: Content) -> some View {
        content
            .accessibilityElement(children: photo == nil ? .contain : .ignore)
            .accessibilityLabel(Text(photo == nil ? "" : label))
            .accessibilityActions {
                if photo != nil {
                    Button(L10n.string(favorites ? "action_unfavorite" : "action_favorite", locale: locale), action: onFavorite)
                    Button(L10n.string("action_move_to_trash", locale: locale), action: onTrash)
                }
            }
            .accessibilityAdjustableAction { dir in
                guard photo != nil else { return }
                switch dir {
                case .increment: onNext()
                case .decrement: onPrevious()
                @unknown default: break
                }
            }
    }
}

/// 左右跟手。只这一层订阅 `drag`：位移是渲染期平移，不触发布局，也不让清理页 body 重算。
private struct HorizontalFollow<Content: View>: View {
    @ObservedObject var drag: ReviewDragModel
    var role: Int
    var width: CGFloat
    var baseX: CGFloat
    /// 离场层自己有位姿，不再加手指位移。
    var active: Bool
    var content: Content

    init(drag: ReviewDragModel, role: Int, width: CGFloat, baseX: CGFloat, active: Bool, @ViewBuilder content: () -> Content) {
        self.drag = drag
        self.role = role
        self.width = width
        self.baseX = baseX
        self.active = active
        self.content = content()
    }

    var body: some View {
        let dx = active ? drag.dx : 0
        let veil: Double = {
            guard active, role != 0, width > 0 else { return 0 }
            let towards = role > 0 ? min(0, dx) : max(0, dx)
            return Double(max(0, 1 - ReviewMath.enteringBrightness(towards, width: width)))
        }()
        let x = (active ? baseX : 0) + dx
        content
            .overlay {
                if veil > 0.001 {
                    Color.black.opacity(veil).allowsHitTesting(false)
                }
            }
            .visualEffect { [x] view, _ in
                view.offset(x: x)
            }
    }
}

/// 旧路径对照（-cpLegacy）：位移仍每帧重算页树。
private struct LegacyDragPages<Content: View>: View {
    @ObservedObject var drag: ReviewDragModel
    let motion: ReviewStageMotion
    @ViewBuilder var content: (CGFloat, CGFloat, CGFloat, CGSize) -> Content
    var body: some View { content(drag.dx, motion.dy, motion.zoom, motion.zoomOffset) }
}

private struct ReviewChromeAlphaHost<Content: View>: View {
    @ObservedObject var model: ReviewChromeAlphaModel
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .opacity(model.alpha)
            .animation(
                model.duration > 0 ? .timingCurve(0.2, 0, 0, 1, duration: model.duration) : nil,
                value: model.alpha
            )
    }
}

private struct ReviewUndoHost<Content: View>: View {
    let motion: ReviewStageMotion
    @ViewBuilder let content: () -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // 仅在向上拖往垃圾桶时避让顶部撤回条；向下连续归档/收藏时保持可见不挡底片袋。
        let hiddenForTrashDrag = motion.verticalDragging && motion.dy < -8
        content()
            .opacity(hiddenForTrashDrag ? 0 : 1)
            .allowsHitTesting(!hiddenForTrashDrag)
            .animation(
                reduceMotion ? nil : .timingCurve(0.2, 0, 0, 1, duration: DarkroomMotion.micro),
                value: hiddenForTrashDrag
            )
    }
}

private struct ReviewGlowDimOverlay: View {
    let motion: ReviewStageMotion
    let photoId: String

    var body: some View {
        if motion.activePhotoId == photoId && motion.dy < 0 {
            let desaturate = CGFloat(max(0, min(1, 1 - ReviewMath.dragSaturation(motion.dy))))
            if desaturate > 0.001 {
                DarkroomColors.room.opacity(Double(desaturate) * 0.65).allowsHitTesting(false)
            }
        }
    }
}

/// 单页运动宿主：局部订阅 `ReviewStageMotion`（竖拖 / 缩放），离场或入场动画期间自带局部 `TimelineView`，
/// 静态 `page`、`video`、`raw` 作为已构造好的子视图传入，帧刷新不再触发 `ReviewView.body` 或 `EquatableBox`。
private struct ReviewPageMotionHost<PageContent: View, VideoOverlay: View, RawOverlay: View>: View {
    let motion: ReviewStageMotion
    let targets: [ReviewDropTarget]
    let role: Int
    let flight: ExitFlight?
    let entry: EntryAnim?
    let photo: PhotoItem?
    let grayImage: UIImage?
    let isSummary: Bool
    let tutorialDim: Bool
    let size: CGSize
    let insets: EdgeInsets
    let page: PageContent
    let video: VideoOverlay
    let raw: RawOverlay

    var body: some View {
        let needsTimeline = flight != nil || entry != nil
        if needsTimeline {
            TimelineView(.animation(paused: false)) { tl in
                render(now: tl.date)
            }
        } else {
            render(now: .distantPast)
        }
    }

    private struct LayerState {
        let sat: Double
        let bright: Double
        let corner: CGFloat
        let scale: CGFloat
        let y: CGFloat
        let innerX: CGFloat
        let alpha: Double
        let lift: CGFloat
        let activeDy: CGFloat
        let pastAnim: CGFloat
        /// 从底片袋撤回时裁到相纸、再铺回整页的进度；nil = 只按 corner 裁圆角。
        var reveal: CGFloat? = nil
    }

    private func computeState(now: Date) -> LayerState {
        let isCur = role == 0 && flight == nil
        let e = isCur ? entry : nil
        if let f = flight {
            let pose = f.pose(f.progress(now))
            return LayerState(
                sat: Double(pose.saturation),
                bright: Double(pose.brightness),
                corner: ReviewTokens.liftCorner,
                scale: pose.scale,
                y: pose.y,
                innerX: pose.x,
                alpha: Double(pose.alpha),
                lift: 0,
                activeDy: 0,
                pastAnim: 0
            )
        } else if isCur {
            let entryOffset = e?.offset(now) ?? .zero
            let activeDy = motion.dy
            let effectDy: CGFloat = (!isSummary) ? activeDy : 0
            return LayerState(
                sat: Double(ReviewMath.dragSaturation(effectDy) * (e?.saturation(now) ?? 1)) * (tutorialDim ? 0.6 : 1),
                bright: Double(ReviewMath.dragBrightness(effectDy) * (e?.brightness(now) ?? 1)) * (tutorialDim ? 0.32 : 1),
                corner: (e?.undoFrom != nil) ? ReviewTokens.liftCorner : ReviewTokens.liftCorner * ReviewMath.cueProgress(activeDy),
                scale: ReviewMath.dragScale(activeDy) * (e?.scale(now) ?? 1) * (!isSummary ? motion.zoom : 1),
                y: (isSummary ? max(-28, min(28, activeDy * 0.25)) : activeDy) + entryOffset.y + (isSummary ? 0 : motion.zoomOffset.height),
                innerX: entryOffset.x + (isSummary ? 0 : motion.zoomOffset.width),
                alpha: Double(e?.alpha(now) ?? 1),
                lift: motion.verticalDragging ? ReviewMath.cueProgress(activeDy) : 0,
                activeDy: activeDy,
                pastAnim: motion.pastAnim,
                reveal: e?.reveal(now)
            )
        } else {
            return LayerState(
                sat: 1,
                bright: 1,
                corner: 0,
                scale: 1,
                y: 0,
                innerX: 0,
                alpha: 1,
                lift: 0,
                activeDy: 0,
                pastAnim: 0
            )
        }
    }

    @ViewBuilder
    private func render(now: Date) -> some View {
        let isCur = role == 0 && flight == nil
        let state = computeState(now: now)
        let desaturate = CGFloat(max(0, min(1, 1 - state.sat)))
        let veil = max(0, 1 - state.bright)
        let fitInfo: (fit: CGSize, centerShift: CGFloat, letterboxed: Bool)? = photo.map { p in
            let fitted = ZoomClamp.fit(pixelWidth: p.asset.pixelWidth, pixelHeight: p.asset.pixelHeight, screen: size, top: insets.top, bottom: insets.bottom)
            let box = CGSize(width: size.width, height: size.height - insets.top - insets.bottom)
            let letterboxed = ReviewMath.isLetterboxed(fitted.size, in: box)
            return (fitted.size, fitted.centerShiftY, letterboxed)
        }

        page
            .overlay {
                if let fitInfo, desaturate > 0.001 {
                    if let grayImage {
                        Image(uiImage: grayImage)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: fitInfo.fit.width, height: fitInfo.fit.height)
                            .clipped()
                            .opacity(Double(desaturate))
                            .offset(y: fitInfo.centerShift)
                            .allowsHitTesting(false)
                    } else {
                        DarkroomColors.room
                            .opacity(Double(desaturate) * 0.35)
                            .frame(width: fitInfo.fit.width, height: fitInfo.fit.height)
                            .offset(y: fitInfo.centerShift)
                            .allowsHitTesting(false)
                    }
                }
            }
            .overlay {
                if isCur, !isSummary, let fitInfo, state.lift > 0.001 {
                    let hovered: ReviewDropTarget? = {
                        guard state.activeDy > 0, !targets.isEmpty else { return nil }
                        let idx = min(max(0, motion.dockIndex), targets.count - 1)
                        return targets[idx]
                    }()
                    Self.liftRimView(
                        lift: state.lift,
                        up: state.activeDy < 0,
                        hovered: hovered,
                        past: state.pastAnim,
                        fullBleed: !fitInfo.letterboxed
                    )
                    .frame(width: fitInfo.fit.width, height: fitInfo.fit.height)
                    .offset(y: fitInfo.centerShift)
                }
            }
            .overlay { video }
            .overlay {
                if veil > 0.001 {
                    Color.black.opacity(veil).allowsHitTesting(false)
                }
            }
            // RAW 在色调层外面：下滑去色压暗不把它带灰。详情 / 教学 / 撤回胶囊出现时自己淡出。
            .overlay(alignment: .bottomLeading) { raw }
            .modifier(UndoRevealClip(corner: state.corner, reveal: state.reveal, fit: fitInfo?.fit, centerShift: fitInfo?.centerShift ?? 0))
            .opacity(state.alpha)
            .visualEffect { [scale = state.scale, innerX = state.innerX, y = state.y] view, _ in
                view.scaleEffect(scale).offset(x: innerX, y: y)
            }
            .allowsHitTesting(flight == nil)
    }

    static func liftRimView(lift: CGFloat, up: Bool, hovered: ReviewDropTarget? = nil, past: CGFloat, fullBleed: Bool) -> some View {
        let color: Color = {
            if up { return DarkroomColors.paper.opacity(Double(0.06 + 0.02 * past)) }
            switch hovered {
            case .favorite:
                return DarkroomColors.amber.opacity(Double(0.2 + 0.35 * past))
            case .album:
                return DarkroomColors.kraftHigh.opacity(Double(0.24 + 0.4 * past))
            case .unfavorite, .more, nil:
                return DarkroomColors.paper.opacity(Double(0.12 + 0.2 * past))
            }
        }()
        return RoundedRectangle(cornerRadius: fullBleed ? ReviewTokens.liftCorner * lift : 0, style: .continuous)
            .strokeBorder(color, lineWidth: 1)
            .opacity(Double(lift))
            .allowsHitTesting(false)
    }
}

/// 从底片袋撤回时，飞回来的先只是那张相纸（不带整页环境光，否则缩小时四周是一圈深色方块）；
/// 后半段和重新显影同步把裁切从照片框放大到整页。
private struct UndoRevealClip: ViewModifier {
    let corner: CGFloat
    let reveal: CGFloat?
    let fit: CGSize?
    let centerShift: CGFloat

    func body(content: Content) -> some View {
        if let reveal, let fit {
            content.clipShape(RevealShape(fit: fit, centerShift: centerShift, reveal: reveal, corner: corner * reveal))
        } else {
            content.cornerRadius(corner)
        }
    }

    private struct RevealShape: Shape {
        let fit: CGSize
        let centerShift: CGFloat
        let reveal: CGFloat
        let corner: CGFloat

        func path(in rect: CGRect) -> Path {
            let w = fit.width + (rect.width - fit.width) * reveal
            let h = fit.height + (rect.height - fit.height) * reveal
            let r = CGRect(x: rect.midX - w / 2, y: rect.midY + centerShift * (1 - reveal) - h / 2, width: w, height: h)
            return Path(roundedRect: r, cornerRadius: corner, style: .continuous)
        }
    }
}

private struct ReviewRecedingHost<Content: View>: View {
    let entry: EntryAnim
    @ViewBuilder let content: () -> Content

    var body: some View {
        TimelineView(.animation(paused: false)) { tl in
            let q = CGFloat(CubicBezier.decelerate(min(1, tl.date.timeIntervalSince(entry.start) / (ReviewTokens.undoFlight * 0.3))))
            content()
                .colorMultiply(Color(white: Double(1 - (1 - 0.35) * q)))
                .scaleEffect(1 - (1 - 0.94) * q)
        }
    }
}

/// 一次下滑收进底片袋的飞入：照片从松手的位置缩成小相纸，落进托盘里命中格的袋口。
struct DockFlight: Identifiable {
    /// 没铺满时整页的环境光：原地淡掉，不跟着飞（缩小以后就是一块深色方块）。
    struct Plate {
        let image: UIImage
        let frame: CGRect
        let corner: CGFloat
    }

    let id = UUID()
    let photoId: String
    let path: ReviewDockFlightPath
    let image: UIImage
    let plate: Plate?
    /// 收藏余影的琥珀光（按 `fit` 预渲染，见 `AfterimageGlow`）。
    let trailGlow: UIImage?
    /// 照片在 1× 时的显示大小。
    let fit: CGSize
    let trails: Bool
    let centerShiftY: CGFloat
    let slot: Int
    let start: Date

    /// 余影比主体晚，整段要等最后一层落地。
    var life: Double {
        ReviewTokens.exitDuration * (trails ? 1 + (ReviewTokens.dockTrails.map(\.0).max() ?? 0) : 1)
    }

    func remaining(at now: Date) -> Double { max(0, life - now.timeIntervalSince(start)) }
}

/// 飞入层只建一次图层，之后全部交给合成器插值（与安卓 `DockFlightLayer` 同一条路径）。
/// 用 bounds 而不是 transform.scale 缩小：白边、圆角和袋口遮挡都按屏幕上的点来算，不随缩放变细。
struct ReviewDockFlightView: UIViewRepresentable {
    let flight: DockFlight
    let size: CGSize

    func makeUIView(context: Context) -> UIView {
        let host = UIView(frame: CGRect(origin: .zero, size: size))
        host.isUserInteractionEnabled = false
        host.accessibilityElementsHidden = true
        let rate: Float = 120
        let duration = ReviewTokens.exitDuration
        let count = Int(ceil(duration * Double(rate)))
        let poses = (0...count).map { flight.path.pose(Double($0) / Double(count)) }
        let start = CACurrentMediaTime() - Date().timeIntervalSince(flight.start)

        if let plate = flight.plate {
            let view = UIImageView(image: plate.image)
            view.frame = plate.frame
            view.contentMode = .scaleToFill
            view.clipsToBounds = true
            view.layer.cornerRadius = plate.corner
            view.layer.cornerCurve = .continuous
            host.addSubview(view)
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 1
            fade.toValue = 0
            fade.duration = DarkroomMotion.micro
            fade.beginTime = view.layer.convertTime(start, from: nil)
            fade.fillMode = .backwards
            view.layer.opacity = 0
            view.layer.add(fade, forKey: "review-dock-plate")
        }
        if flight.trails {
            for (delay, alpha) in ReviewTokens.dockTrails.reversed() {
                addPrint(to: host, poses: poses, begin: start + delay * duration, alpha: alpha, trail: true, rate: rate)
            }
        }
        addPrint(to: host, poses: poses, begin: start, alpha: 1, trail: false, rate: rate)
        return host
    }

    func updateUIView(_ uiView: UIView, context: Context) {}

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIView, context: Context) -> CGSize? { size }

    private func addPrint(to host: UIView, poses: [ReviewDockFlightPath.Pose], begin: CFTimeInterval, alpha: Double, trail: Bool, rate: Float) {
        let duration = ReviewTokens.exitDuration
        let container = UIView(frame: host.bounds)
        container.isUserInteractionEnabled = false
        host.addSubview(container)
        let beginTime = container.layer.convertTime(begin, from: nil)

        // 余影的琥珀光：按 1× 照片预渲染、四周外扩 margin，跟着照片同比例缩放。
        if trail, let glow = flight.trailGlow {
            let glowView = UIImageView(image: glow)
            glowView.contentMode = .scaleToFill
            container.addSubview(glowView)
            let fitW = max(1, flight.fit.width)
            let sizes = poses.map { p -> CGSize in
                let k = p.size.width / fitW
                return CGSize(width: p.size.width + 2 * AfterimageGlow.margin * k, height: p.size.height + 2 * AfterimageGlow.margin * k)
            }
            animate(glowView.layer, begin: beginTime, rate: rate, [
                keyframes("position", poses.map { NSValue(cgPoint: $0.center) }),
                keyframes("bounds.size", sizes.map { NSValue(cgSize: $0) }),
                keyframes("opacity", poses.map { NSNumber(value: Double($0.alpha) * alpha) }),
            ])
        }

        let print = UIImageView(image: flight.image)
        print.contentMode = .scaleAspectFill
        print.clipsToBounds = true
        print.layer.cornerCurve = .continuous
        print.layer.borderColor = trail
            ? DarkroomUIColors.amber.withAlphaComponent(0.4).cgColor
            : DarkroomUIColors.printBorder.cgColor
        container.addSubview(print)
        var animations = [
            keyframes("position", poses.map { NSValue(cgPoint: $0.center) }),
            keyframes("bounds.size", poses.map { NSValue(cgSize: $0.size) }),
            keyframes("cornerRadius", poses.map { NSNumber(value: Double($0.corner)) }),
            keyframes("opacity", poses.map { NSNumber(value: Double($0.alpha) * alpha) }),
        ]
        animations.append(trail
            ? keyframes("borderWidth", poses.map { _ in NSNumber(value: 1) })
            : keyframes("borderWidth", poses.map { NSNumber(value: Double($0.border * ReviewDockFlightPath.printBorder)) }))
        animate(print.layer, begin: beginTime, rate: rate, animations)

        // 塞进袋口那一段：袋口线以下被袋正面挡住。到达时照片下沿正好贴着袋口，遮挡在这一刻打开画面不跳。
        if let mouth = flight.path.mouthY {
            let mask = CALayer()
            mask.backgroundColor = UIColor.black.cgColor
            mask.frame = host.bounds
            let open = CGPoint(x: host.bounds.midX, y: host.bounds.midY)
            let clipped = CGPoint(x: host.bounds.midX, y: mouth - host.bounds.height / 2)
            mask.position = clipped
            let step = CAKeyframeAnimation(keyPath: "position")
            step.values = [NSValue(cgPoint: open), NSValue(cgPoint: clipped)]
            step.keyTimes = [0, NSNumber(value: ReviewDockFlightPath.arrive), 1]
            step.calculationMode = .discrete
            step.duration = duration
            step.beginTime = beginTime
            step.fillMode = .backwards
            mask.add(step, forKey: "review-dock-mouth")
            container.layer.mask = mask
        }
    }

    private func keyframes(_ keyPath: String, _ values: [Any]) -> CAKeyframeAnimation {
        let animation = CAKeyframeAnimation(keyPath: keyPath)
        animation.values = values
        animation.duration = ReviewTokens.exitDuration
        return animation
    }

    private func animate(_ layer: CALayer, begin: CFTimeInterval, rate: Float, _ animations: [CAAnimation]) {
        let group = CAAnimationGroup()
        group.animations = animations
        group.duration = ReviewTokens.exitDuration
        group.beginTime = begin
        group.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: rate, preferred: rate)
        layer.opacity = 0
        layer.add(group, forKey: "review-dock-flight")
    }
}

private enum ReviewAfterimagesHost {

    static func render(flight f: ExitFlight, image img: UIImage, size: CGSize, insets: EdgeInsets, now: Date) -> some View {
        guard case .photo(let p) = f.page else { return AnyView(EmptyView()) }
        let box = CGSize(width: size.width, height: size.height - insets.top - insets.bottom)
        let fit = ReviewMath.fitSize(pixelWidth: p.asset.pixelWidth, pixelHeight: p.asset.pixelHeight, in: box)
        let glow = AfterimageGlow.shared.glow(for: fit)
        let centerShift = (insets.top - insets.bottom) / 2
        // 用不截断的进度：主体在 1 时已淡完，两层余影（晚 0.2 / 0.4）要走到各自的 1 才落地淡出
        let t = f.rawProgress(now)
        let corner = ReviewTokens.liftCorner
        return AnyView(ZStack {
            ForEach(Array(ReviewTokens.afterimages.enumerated().reversed()), id: \.offset) { _, a in
                let pt = t - a.0
                if pt > 0 {
                    let pose = f.pose(pt)
                    ZStack {
                        if let glow {
                            Image(uiImage: glow)
                                .resizable()
                                .frame(width: fit.width + 2 * AfterimageGlow.margin, height: fit.height + 2 * AfterimageGlow.margin)
                        }
                        RoundedRectangle(cornerRadius: corner + 0.5, style: .continuous)
                            .stroke(DarkroomColors.amber.opacity(0.4), lineWidth: 1)
                            .frame(width: fit.width + 1, height: fit.height + 1)
                        Image(uiImage: img)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: fit.width, height: fit.height)
                            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
                    }
                    .offset(y: centerShift)
                    .frame(width: size.width, height: size.height)
                    .scaleEffect(pose.scale)
                    .opacity(a.1 * Double(pose.alpha))
                    .offset(x: pose.x, y: pose.y)
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false)
        .accessibilityHidden(true))
    }
}

private struct ReviewSwipeGlow: View {
    let motion: ReviewStageMotion
    let cue: ReviewCueModel
    let targets: [ReviewDropTarget]
    let isSummary: Bool
    let size: CGSize

    private func resolvedGlow() -> (kind: ReviewCueModel.ReleaseKind, alpha: CGFloat) {
        let dragging = motion.verticalDragging && motion.dy != 0 && !isSummary
        if dragging {
            let pre = ReviewMath.cueProgress(motion.dy)
            if motion.dy < 0 {
                let alpha = pre * ReviewTokens.downVignettePre + (1 - ReviewTokens.downVignettePre) * motion.pastAnim
                return (.trash, alpha)
            }
            let hovered: ReviewDropTarget? = targets.isEmpty ? nil : targets[min(max(0, motion.dockIndex), targets.count - 1)]
            let kind = ReviewCueModel.ReleaseKind(ReviewDockTint.of(hovered))
            let alpha = pre * ReviewTokens.upGlowPre + (1 - ReviewTokens.upGlowPre) * motion.pastAnim
            return (kind, alpha)
        }
        if cue.releaseAlpha > 0.001 {
            return (cue.releaseKind, cue.releaseAlpha)
        }
        return (.trash, 0)
    }

    var body: some View {
        let glow = resolvedGlow()
        if glow.alpha > 0.001 {
            ZStack {
                switch glow.kind {
                case .favorite:
                    RadialGradient(
                        stops: [
                            .init(color: DarkroomColors.amber.opacity(0.55), location: 0),
                            .init(color: DarkroomColors.amber.opacity(0.12), location: 0.55),
                            .init(color: .clear, location: 0.75),
                        ],
                        center: .bottom, startRadius: 0, endRadius: size.width * 1.4
                    )
                case .album:
                    RadialGradient(
                        stops: [
                            .init(color: DarkroomColors.kraftHigh.opacity(0.48), location: 0),
                            .init(color: DarkroomColors.kraft.opacity(0.14), location: 0.55),
                            .init(color: .clear, location: 0.75),
                        ],
                        center: .bottom, startRadius: 0, endRadius: size.width * 1.4
                    )
                case .neutral:
                    RadialGradient(
                        stops: [
                            .init(color: DarkroomColors.paper.opacity(0.16), location: 0),
                            .init(color: DarkroomColors.paper.opacity(0.04), location: 0.55),
                            .init(color: .clear, location: 0.75),
                        ],
                        center: .bottom, startRadius: 0, endRadius: size.width * 1.4
                    )
                case .trash:
                    RadialGradient(
                        stops: [
                            .init(color: .clear, location: 0.4),
                            .init(color: .black.opacity(0.55), location: 1),
                        ],
                        center: UnitPoint(x: 0.5, y: 0.38), startRadius: 0, endRadius: max(size.width * 1.2, size.height * 0.7)
                    )
                }
            }
            .opacity(Double(min(1, max(0, glow.alpha))))
            .allowsHitTesting(false)
        }
    }
}

private struct ReviewCueOverlay: View {
    let motion: ReviewStageMotion
    let cue: ReviewCueModel
    let isSummary: Bool
    let insets: EdgeInsets

    var body: some View {
        let draggingTrash = motion.verticalDragging && motion.dy < 0 && !isSummary
        let releasingTrash = !draggingTrash && cue.releaseAlpha > 0.001 && cue.releaseKind == .trash
        if draggingTrash || releasingTrash {
            let past = releasingTrash ? true : motion.past
            let progress = ReviewMath.cueProgress(motion.dy)
            let pop = releasingTrash ? 1 : cue.popScale
            VStack(spacing: 0) {
                ReviewCueView(past: past, progress: progress, popScale: pop)
                Spacer(minLength: 0)
            }
            .padding(.top, insets.top + 24)
            .frame(maxWidth: .infinity)
            .opacity(Double(releasingTrash ? cue.releaseAlpha : 1))
            .allowsHitTesting(false)
        }
    }
}

/// 会话首尾的「第一张 / 最后一张」。跟着位移走，不把清理页 body 拉进每一帧。
private struct EdgeHint: View {
    @ObservedObject var drag: ReviewDragModel
    var tracking: Bool
    var hasPrev: Bool
    var hasNext: Bool
    var width: CGFloat
    var first: String
    var last: String

    var body: some View {
        let dx = drag.dx
        let atStart = tracking && dx > 0 && !hasPrev
        let atEnd = tracking && dx < 0 && !hasNext
        if atStart || atEnd {
            HStack {
                if atEnd { Spacer() }
                Text(atStart ? first : last)
                    .font(Font.custom("NotoSansSC-Regular", size: 13))
                    .foregroundStyle(DarkroomColors.paper)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(DarkroomColors.tray.opacity(0.78), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .opacity(Double(min(1, abs(dx) / (width * 0.3 * 0.5))))
                if atStart { Spacer() }
            }
            .padding(.horizontal, 16)
            .allowsHitTesting(false)
        }
    }
}

private struct ReviewShufflePill: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: DarkroomDimens.playbackPillGap) {
                DarkroomIconView(icon: .dice, size: 16)
                Text(title)
                    .font(Font.custom("NotoSansSC-Medium", size: 13))
            }
            .foregroundStyle(DarkroomColors.paper)
            .padding(.horizontal, DarkroomDimens.playbackPillPadH)
            .frame(height: 40)
            .background {
                Capsule()
                    .fill(DarkroomColors.glass)
                    .background { DarkroomBlurBackdrop().clipShape(Capsule()) }
                    .overlay(Capsule().strokeBorder(DarkroomColors.glassRim, lineWidth: 1))
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("review-shuffle-day")
    }
}

/// 隔离清理页右上角「压缩 / 队列 / 百分比」与随机一天、动态照片的槽位订阅，避免压缩进度刷新触发整页重算。
private struct ReviewTopBarTrailingSlot: View {
    @ObservedObject var queue: VideoCompressQueue
    let photo: PhotoItem
    let showBack: Bool
    let tutorialVisible: Bool
    let offerCompress: Bool
    let motion: Bool
    let showShuffle: Bool
    let chinese: Bool
    let onShuffle: () -> Void
    let onReplayMotion: () -> Void
    let onPresentCompress: () -> Void

    var body: some View {
        let runningHere = queue.activeSourceId == photo.id
        let queuedHere = !runningHere && queue.isQueuedOrRunning(photo.id)
        let percent = runningHere ? queue.currentPercent : 0
        let showCompress = VideoCompressPlan.showsReviewPill(
            backVisible: showBack,
            tutorial: tutorialVisible,
            offered: offerCompress,
            runningHere: runningHere,
            queuedHere: queuedHere
        )

        if showShuffle && (motion || showCompress) {
            HStack(spacing: 8) {
                ToolIconButton(icon: .dice, glass: true, diameter: 40, action: onShuffle)
                    .accessibilityLabel(Text(RandomDayCopy.anotherDay(zh: chinese)))
                    .accessibilityIdentifier("review-shuffle-day")
                if showCompress {
                    compressPill(runningHere: runningHere, queuedHere: queuedHere, percent: percent)
                } else if motion {
                    PlaybackMotionPill(
                        title: PlaybackCopy.motion(zh: chinese),
                        label: PlaybackCopy.replay(zh: chinese),
                        action: onReplayMotion
                    )
                }
            }
        } else if showShuffle {
            ReviewShufflePill(title: RandomDayCopy.anotherDay(zh: chinese), action: onShuffle)
        } else if showCompress {
            compressPill(runningHere: runningHere, queuedHere: queuedHere, percent: percent)
        } else if motion {
            PlaybackMotionPill(
                title: PlaybackCopy.motion(zh: chinese),
                label: PlaybackCopy.replay(zh: chinese),
                action: onReplayMotion
            )
        }
    }

    private func compressPill(runningHere: Bool, queuedHere: Bool, percent: Int) -> some View {
        ReviewCompressPill(
            isRunningHere: runningHere,
            isQueuedHere: queuedHere,
            percent: percent,
            chinese: chinese
        ) {
            if runningHere || queuedHere {
                queue.openDrawer()
            } else {
                onPresentCompress()
            }
        }
    }
}

private struct ReviewCompressAdoptionBridge: View {
    @ObservedObject var queue: VideoCompressQueue
    let onAdopt: (CompressAdoptionEvent) -> Void

    var body: some View {
        Color.clear
            .onChange(of: queue.lastAdoption?.generation) { _, _ in
                guard let event = queue.lastAdoption else { return }
                onAdopt(event)
            }
    }
}
