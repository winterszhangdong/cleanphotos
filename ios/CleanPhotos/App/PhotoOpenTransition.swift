import QuartzCore
import SwiftUI
import UIKit

/// 网格 ↔ 清理页共享元素坐标与缩略图按需查询表：只通知被选中的照片格显隐，不全局发布状态。
@MainActor
final class PhotoOpenTransition {
    static let shared = PhotoOpenTransition()

    private var frameProviders: [String: (String) -> CGRect?] = [:]
    private var imageProviders: [String: (String) -> UIImage?] = [:]
    private var flyingObservers: [String: (String?) -> Void] = [:]

    /// 飞行中的照片 id，仅通过 provider 通知各网格隐藏 / 恢复单格。
    private(set) var flyingId: String? {
        didSet {
            guard oldValue != flyingId else { return }
            for observer in flyingObservers.values { observer(flyingId) }
        }
    }

    func registerProvider(
        key: String,
        frame: @escaping (String) -> CGRect?,
        image: @escaping (String) -> UIImage?,
        onFlyingChange: @escaping (String?) -> Void
    ) {
        frameProviders[key] = frame
        imageProviders[key] = image
        flyingObservers[key] = onFlyingChange
    }

    func unregisterProvider(key: String) {
        frameProviders.removeValue(forKey: key)
        imageProviders.removeValue(forKey: key)
        flyingObservers.removeValue(forKey: key)
    }

    func frame(for id: String, provider: String? = nil) -> CGRect? {
        if let provider {
            return frameProviders[provider]?(id)
        }
        for fn in frameProviders.values {
            if let rect = fn(id) { return rect }
        }
        return nil
    }

    func image(for id: String, provider: String? = nil) -> UIImage? {
        if let provider {
            return imageProviders[provider]?(id)
        }
        for fn in imageProviders.values {
            if let img = fn(id) { return img }
        }
        return nil
    }

    func setFlying(_ id: String?) {
        flyingId = id
    }
}

/// 清理页通过环境拿到「收回」：传当前照片 id 与已上屏的图像；没有宿主时退回 dismiss。
struct ReviewCloseAction: Sendable {
    var handler: (@MainActor (String?, ReviewImageStore.Visual?) -> Void)?
    var immediate: (@MainActor () -> Void)?
    var returnToPhotos: (@MainActor () -> Void)?
    var goToTrash: (@MainActor () -> Void)? = nil
}

private struct ReviewCloseKey: EnvironmentKey {
    static let defaultValue = ReviewCloseAction()
}

private struct ReviewSharedEntryKey: EnvironmentKey { static let defaultValue = false }
private struct ReviewTransitioningKey: EnvironmentKey { static let defaultValue = false }
private struct ReviewStageHiddenKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    var reviewClose: ReviewCloseAction {
        get { self[ReviewCloseKey.self] }
        set { self[ReviewCloseKey.self] = newValue }
    }

    /// 是否由共享元素带进来：是则控件在展开落地后 120ms 淡入。
    var reviewSharedEntry: Bool {
        get { self[ReviewSharedEntryKey.self] }
        set { self[ReviewSharedEntryKey.self] = newValue }
    }

    /// 共享元素展开或收回正在运行：期间屏蔽左边缘返回并暂停自动播放。
    var reviewTransitioning: Bool {
        get { self[ReviewTransitioningKey.self] }
        set { self[ReviewTransitioningKey.self] = newValue }
    }

    /// 收回转场期间隐藏清理页背景和舞台，让下层 120Hz 原生飞行层接管，同时保留顶层控件 100ms 淡出。
    var reviewStageHidden: Bool {
        get { self[ReviewStageHiddenKey.self] }
        set { self[ReviewStageHiddenKey.self] = newValue }
    }
}

/// 底层网格缩放与完全覆盖状态，只由极轻的 `PhotoTransitionBackdropHost` 订阅。
@MainActor
final class PhotoTransitionBackdropMotion: ObservableObject {
    @Published var scale: CGFloat = 1
    @Published var covered: Bool = false
}

/// 包住底层标签页根容器，转场时只更新这一层的 `scaleEffect` 与完全遮盖时的 `0 / 1` 显隐，不触发网格重算或离屏合成。
struct PhotoTransitionBackdropHost<Content: View>: View {
    @ObservedObject var motion: PhotoTransitionBackdropMotion
    @ObservedObject private var edgeBack = EdgeBackBackdrop.shared.visibility
    private let content: Content

    init(motion: PhotoTransitionBackdropMotion, @ViewBuilder content: () -> Content) {
        self.motion = motion
        self.content = content()
    }

    var body: some View {
        let activeScale = edgeBack.active ? 1 : motion.scale
        let hidden = !edgeBack.active && motion.covered && !PerfLegacy.on
        content
            .visualEffect { [activeScale] view, _ in
                view.scaleEffect(activeScale)
            }
            .opacity(hidden ? 0 : 1)
    }
}

/// 协调照片打开 / 关闭转场的状态机：等待 cover 首帧上屏后再隐藏原格并起表，落地后零闪烁交接。
@MainActor
final class PhotoTransitionController: ObservableObject {
    struct Payload: Equatable {
        let token: Int
        let kind: PhotoOpenTransitionRules.Kind
        let photoId: String?
        let visual: ReviewImageStore.Visual?
        let fromRect: CGRect?
        let toRect: CGRect?

        var image: UIImage? { visual?.image }

        static func == (lhs: Payload, rhs: Payload) -> Bool {
            lhs.token == rhs.token && lhs.kind == rhs.kind
        }
    }

    @Published private(set) var activePayload: Payload?
    @Published private(set) var reviewOpacity: Double = 1
    @Published private(set) var reviewOpacityAnimated: Bool = false
    @Published private(set) var reviewStageHidden: Bool = false
    private(set) var enteredWithSharedTransition: Bool = false

    let backdrop = PhotoTransitionBackdropMotion()
    private var tokenCounter = 0

    var isActive: Bool { activePayload != nil }

    func beginExpand(photoId: String?, visual: ReviewImageStore.Visual?, from: CGRect?, to: CGRect?) {
        tokenCounter += 1
        let token = tokenCounter
        enteredWithSharedTransition = true
        reviewStageHidden = false
        reviewOpacityAnimated = false
        reviewOpacity = 0
        backdrop.covered = false
        backdrop.scale = 1
        // 暂不隐藏原格，等 overlay 真正上屏并画完第 0 帧再隐藏，避免 cover 弹出空隙闪黑洞。
        activePayload = Payload(
            token: token,
            kind: .expand,
            photoId: photoId,
            visual: visual,
            fromRect: from,
            toRect: to
        )
    }

    func beginCollapse(photoId: String?, visual: ReviewImageStore.Visual?, from: CGRect?, to: CGRect?) {
        tokenCounter += 1
        let token = tokenCounter
        reviewStageHidden = false
        reviewOpacityAnimated = false
        reviewOpacity = 1
        activePayload = Payload(
            token: token,
            kind: .collapse,
            photoId: photoId,
            visual: visual,
            fromRect: from,
            toRect: to
        )
    }

    /// 减弱动态效果或压测直入：跳过飞行层，直接切入稳态。
    func enterImmediate() {
        tokenCounter += 1
        activePayload = nil
        enteredWithSharedTransition = false
        reviewStageHidden = false
        reviewOpacityAnimated = false
        reviewOpacity = 1
        backdrop.scale = 1
        backdrop.covered = true
        PhotoOpenTransition.shared.setFlying(nil)
    }

    func cancel() {
        tokenCounter += 1
        activePayload = nil
        enteredWithSharedTransition = false
        reviewStageHidden = false
        reviewOpacityAnimated = false
        reviewOpacity = 1
        backdrop.scale = 1
        backdrop.covered = false
        PhotoOpenTransition.shared.setFlying(nil)
    }

    func handleFirstFrame(token: Int) {
        guard let payload = activePayload, payload.token == token else { return }
        switch payload.kind {
        case .expand:
            if payload.image != nil && payload.fromRect != nil && payload.toRect != nil {
                PhotoOpenTransition.shared.setFlying(payload.photoId)
                reviewOpacityAnimated = false
                reviewOpacity = 0
            } else {
                reviewOpacityAnimated = true
                reviewOpacity = 1
            }
        case .collapse:
            let hasVisualFlight = payload.image != nil && payload.fromRect != nil
            if hasVisualFlight && payload.toRect != nil {
                // 先在同步层级藏起目标格，再露出底层网格，避免飞回开始帧重影。
                PhotoOpenTransition.shared.setFlying(payload.photoId)
            }
            backdrop.scale = PhotoOpenTransitionRules.gridScale
            backdrop.covered = false
            if hasVisualFlight {
                reviewStageHidden = true
            } else {
                reviewStageHidden = false
                reviewOpacityAnimated = true
                reviewOpacity = 0
            }
        }
    }

    func handleFinished(token: Int, onCollapseDismiss: @escaping @MainActor () -> Void) {
        guard let payload = activePayload, payload.token == token else { return }
        switch payload.kind {
        case .expand:
            // Frame N：先把清理页无动画切到不透明并遮住底层，下一帧再撤掉飞行层与隐藏标记。
            reviewOpacityAnimated = false
            reviewOpacity = 1
            backdrop.covered = true
            backdrop.scale = 1
            DispatchQueue.main.async { [weak self] in
                guard let self, self.activePayload?.token == token else { return }
                self.activePayload = nil
                PhotoOpenTransition.shared.setFlying(nil)
            }
        case .collapse:
            // 终止帧已经清空原生飞行层。此时恢复真格，清理页保持透明直至 cover 拆除。
            PhotoOpenTransition.shared.setFlying(nil)
            backdrop.scale = 1
            backdrop.covered = false
            reviewOpacityAnimated = false
            reviewOpacity = 0
            DispatchQueue.main.async { [weak self] in
                guard let self, self.activePayload?.token == token else { return }
                onCollapseDismiss()
            }
        }
    }
}

/// 120Hz 原生 `CALayer` 共享元素过渡层：承载暗房背景幕与裁剪框飞行动画。
struct PhotoTransitionOverlay: UIViewRepresentable {
    let payload: PhotoTransitionController.Payload
    let backdrop: PhotoTransitionBackdropMotion
    let onFirstFrame: @MainActor (Int) -> Void
    let onFinished: @MainActor (Int) -> Void

    func makeUIView(context: Context) -> PhotoTransitionOverlayView {
        let view = PhotoTransitionOverlayView()
        view.configure(payload: payload, backdrop: backdrop, onFirstFrame: onFirstFrame, onFinished: onFinished)
        return view
    }

    func updateUIView(_ uiView: PhotoTransitionOverlayView, context: Context) {
        uiView.configure(payload: payload, backdrop: backdrop, onFirstFrame: onFirstFrame, onFinished: onFinished)
    }

    static func dismantleUIView(_ uiView: PhotoTransitionOverlayView, coordinator: ()) {
        uiView.teardown()
    }
}

@MainActor
final class PhotoTransitionOverlayView: UIView {
    private final class DisplayLinkProxy: NSObject {
        weak var owner: PhotoTransitionOverlayView?
        @objc func tick() {
            let owner = owner
            MainActor.assumeIsolated { owner?.tick() }
        }
    }

    private let scrimView = UIView()
    private let glowView = UIImageView()
    private let flightImageView = UIImageView()
    private weak var backdrop: PhotoTransitionBackdropMotion?
    private var currentPayload: PhotoTransitionController.Payload?
    private var activeToken: Int?
    private var firstFrameNotifiedToken: Int?
    private var localFrom: CGRect?
    private var localTo: CGRect?
    private var startTime: CFTimeInterval = 0
    private var onFirstFrame: (@MainActor (Int) -> Void)?
    private var onFinished: (@MainActor (Int) -> Void)?
    private var proxy: DisplayLinkProxy?
    nonisolated(unsafe) private var displayLink: CADisplayLink?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear

        scrimView.backgroundColor = DarkroomUIColors.room
        scrimView.isUserInteractionEnabled = false
        scrimView.layer.opacity = 0
        scrimView.layer.actions = ["opacity": NSNull(), "bounds": NSNull(), "position": NSNull()]
        addSubview(scrimView)

        glowView.contentMode = .scaleToFill
        addSubview(glowView)

        flightImageView.contentMode = .scaleAspectFill
        flightImageView.clipsToBounds = true
        flightImageView.isUserInteractionEnabled = false
        flightImageView.isHidden = true
        // 禁用系统 0.25s 隐式动画，位置和尺寸完全交由 120Hz CADisplayLink 每帧直写。
        flightImageView.layer.actions = [
            "bounds": NSNull(),
            "position": NSNull(),
            "transform": NSNull(),
            "opacity": NSNull(),
            "contents": NSNull(),
        ]
        addSubview(flightImageView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        displayLink?.invalidate()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            startIfReady()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        scrimView.frame = bounds
        glowView.frame = bounds
        CATransaction.commit()
        startIfReady()
    }

    func configure(
        payload: PhotoTransitionController.Payload,
        backdrop: PhotoTransitionBackdropMotion,
        onFirstFrame: @escaping @MainActor (Int) -> Void,
        onFinished: @escaping @MainActor (Int) -> Void
    ) {
        self.backdrop = backdrop
        self.onFirstFrame = onFirstFrame
        self.onFinished = onFinished
        guard currentPayload != payload else { return }
        stopLink()
        activeToken = nil
        firstFrameNotifiedToken = nil
        currentPayload = payload
        startIfReady()
    }

    func teardown() {
        stopLink()
        activeToken = nil
        firstFrameNotifiedToken = nil
        currentPayload = nil
        onFirstFrame = nil
        onFinished = nil
    }

    private func startIfReady() {
        guard let payload = currentPayload,
              activeToken != payload.token,
              window != nil,
              bounds.width > 1,
              bounds.height > 1 else { return }
        activeToken = payload.token
        firstFrameNotifiedToken = nil
        localFrom = payload.fromRect.map { convert($0, from: nil) }
        localTo = payload.toRect.map { convert($0, from: nil) }
        scrimView.frame = bounds
        glowView.frame = bounds
        glowView.image = payload.visual?.glow
        applyFrame(elapsed: 0, payload: payload)
        startLink()

        let token = payload.token
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.activeToken == token else { return }
                self.firstFrameNotifiedToken = token
                self.startTime = CACurrentMediaTime()
                self.onFirstFrame?(token)
            }
        }
    }

    private func startLink() {
        guard displayLink == nil else { return }
        let p = DisplayLinkProxy()
        p.owner = self
        proxy = p
        let link = CADisplayLink(target: p, selector: #selector(DisplayLinkProxy.tick))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    private func stopLink() {
        displayLink?.invalidate()
        displayLink = nil
        proxy = nil
    }

    private func tick() {
        guard let payload = currentPayload,
              activeToken == payload.token,
              firstFrameNotifiedToken == payload.token else { return }
        let elapsed = CACurrentMediaTime() - startTime
        let sample = applyFrame(elapsed: elapsed, payload: payload)
        if backdrop?.scale != sample.backdropScale {
            backdrop?.scale = sample.backdropScale
        }
        if sample.finished {
            let token = payload.token
            let finishedCallback = onFinished
            stopLink()
            finishedCallback?(token)
        }
    }

    @discardableResult
    private func applyFrame(elapsed: Double, payload: PhotoTransitionController.Payload) -> PhotoOpenTransitionRules.Sample {
        let sample = PhotoOpenTransitionRules.frame(for: payload.kind, elapsed: elapsed)
        let hasFlight = payload.image != nil && localFrom != nil && (localTo != nil || payload.kind == .collapse)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        glowView.layer.opacity = hasFlight ? Float(sample.openness) : 0
        // 收回最后一帧必须清掉飞行图，否则全屏容器会把仍可见的缩略图一起向下带走。
        if sample.showsFlight, let image = payload.image, let from = localFrom, let to = localTo {
            let rect = PhotoOpenTransitionRules.interpolateRect(from: from, to: to, progress: sample.flightProgress)
            flightImageView.isHidden = false
            if flightImageView.image !== image {
                flightImageView.image = image
            }
            flightImageView.transform = .identity
            flightImageView.layer.opacity = 1
            flightImageView.bounds = CGRect(origin: .zero, size: rect.size)
            flightImageView.center = CGPoint(x: rect.midX, y: rect.midY)
            scrimView.layer.opacity = Float(sample.scrimAlpha)
        } else if sample.showsFlight, payload.kind == .collapse, let image = payload.image, let from = localFrom {
            let pose = PhotoOpenTransitionRules.fallbackCollapsePose(elapsed: elapsed)
            flightImageView.isHidden = false
            if flightImageView.image !== image {
                flightImageView.image = image
            }
            flightImageView.transform = .identity
            flightImageView.bounds = CGRect(origin: .zero, size: from.size)
            flightImageView.center = CGPoint(x: from.midX, y: from.midY)
            flightImageView.transform = CGAffineTransform(scaleX: pose.scale, y: pose.scale)
            flightImageView.layer.opacity = Float(pose.alpha)
            scrimView.layer.opacity = Float(sample.scrimAlpha)
        } else {
            flightImageView.isHidden = true
            flightImageView.image = nil
            scrimView.layer.opacity = Float(PhotoOpenTransitionRules.gridDimAlpha * sample.openness)
        }
        CATransaction.commit()
        return sample
    }
}
