import QuartzCore
import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// 底层视图与全屏边缘返回之间的解耦桥梁：
/// - `visibility` 仅在手势开始/结束时翻转两次，供 `MainTabView` / `SharedRecede` 切换底层页面可见性；
/// - `motion` 承载 120Hz 进度，只由极轻的 `EdgeBackParallaxHost` 订阅，避免拖动期间整棵根视图重算。
@MainActor
final class EdgeBackBackdrop {
    static let shared = EdgeBackBackdrop()

    @MainActor
    final class Visibility: ObservableObject {
        @Published fileprivate(set) var active = false
    }

    @MainActor
    final class Motion: ObservableObject {
        @Published fileprivate(set) var active = false
        @Published fileprivate(set) var progress: CGFloat = 0
    }

    let visibility = Visibility()
    let motion = Motion()
    private var ownerToken: UUID?

    func begin(token: UUID, progress: CGFloat = 0) {
        ownerToken = token
        let clamped = min(1, max(0, progress))
        if !visibility.active { visibility.active = true }
        if !motion.active { motion.active = true }
        if motion.progress != clamped { motion.progress = clamped }
    }

    func update(token: UUID, progress: CGFloat) {
        guard ownerToken == token else { return }
        let clamped = min(1, max(0, progress))
        if motion.progress != clamped { motion.progress = clamped }
    }

    func end(token: UUID) {
        guard ownerToken == token else { return }
        ownerToken = nil
        if motion.progress != 0 { motion.progress = 0 }
        if motion.active { motion.active = false }
        if visibility.active { visibility.active = false }
    }
}

/// 底层视差容器。只有它读取每帧进度。
struct EdgeBackParallaxHost<Content: View>: View {
    @ObservedObject private var motion: EdgeBackBackdrop.Motion
    private let content: Content

    init(backdrop: EdgeBackBackdrop = .shared, @ViewBuilder content: () -> Content) {
        _motion = ObservedObject(wrappedValue: backdrop.motion)
        self.content = content()
    }

    var body: some View {
        let active = motion.active
        let progress = motion.progress
        content.visualEffect { [active, progress] view, proxy in
            view.offset(x: active ? EdgeSwipeBackRules.backdropOffset(progress: progress, width: proxy.size.width) : 0)
        }
    }
}

/// 声明会阻塞全屏左缘返回的 UIKit 模态视图（如暗房底部抽屉），避免左缘手势穿透顶层遮罩滑走底层页面。
@MainActor
protocol EdgeSwipeBackBlockingView: UIView {}

/// 仅从屏幕左边缘 24pt 内向右起手的单指平移识别器。
/// 非边缘触控在 `touchesBegan` 立即置为 `.failed`，不给页面其余手势增加延迟。
@MainActor
final class LeftEdgeBackGestureRecognizer: UIPanGestureRecognizer, UIGestureRecognizerDelegate {
    var isEdgeEnabled: () -> Bool = { true }
    private var startInWindow: CGPoint = .zero
    private var startedInEdge = false
    private var locked = false

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        maximumNumberOfTouches = 1
        cancelsTouchesInView = true
        delaysTouchesBegan = false
        delegate = self
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        let activeCount = event.allTouches?.filter { $0.phase != .ended && $0.phase != .cancelled }.count ?? touches.count
        guard activeCount == 1, let touch = touches.first, isEdgeEnabled() else {
            startedInEdge = false
            state = .failed
            return
        }
        let pt = touch.location(in: nil)
        guard EdgeSwipeBackRules.isInEdgeZone(startX: pt.x),
              !isInsideEdgeBackBlockingView(touch.view),
              !isInsideScrolledHorizontalScrollView(touch.view) else {
            startedInEdge = false
            state = .failed
            return
        }
        startInWindow = pt
        startedInEdge = true
        locked = false
        super.touchesBegan(touches, with: event)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard startedInEdge, isEdgeEnabled() else {
            state = state == .possible ? .failed : .cancelled
            return
        }
        let activeCount = event.allTouches?.filter { $0.phase != .ended && $0.phase != .cancelled }.count ?? touches.count
        if activeCount > 1 {
            state = state == .possible ? .failed : .cancelled
            return
        }
        guard let touch = touches.first else {
            super.touchesMoved(touches, with: event)
            return
        }
        let pt = touch.location(in: nil)
        if !locked {
            switch EdgeSwipeBackRules.decideDirection(dx: pt.x - startInWindow.x, dy: pt.y - startInWindow.y) {
            case .reject:
                state = .failed
                return
            case .accept:
                locked = true
                super.touchesMoved(touches, with: event)
                if state == .possible {
                    state = .began
                }
                return
            case .undecided:
                super.touchesMoved(touches, with: event)
                return
            }
        }
        super.touchesMoved(touches, with: event)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesEnded(touches, with: event)
        if state == .possible {
            state = .failed
        }
    }

    override func reset() {
        super.reset()
        startedInEdge = false
        locked = false
        startInWindow = .zero
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard startedInEdge, isEdgeEnabled() else { return false }
        if locked { return true }
        guard let win = view?.window else { return false }
        let t = translation(in: win)
        return EdgeSwipeBackRules.decideDirection(dx: t.x, dy: t.y) == .accept
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let myWindow = view?.window,
              let otherWindow = otherGestureRecognizer.view?.window,
              myWindow === otherWindow else {
            return false
        }
        if otherGestureRecognizer is UITapGestureRecognizer
            || otherGestureRecognizer is UILongPressGestureRecognizer
            || otherGestureRecognizer is UIScreenEdgePanGestureRecognizer {
            return false
        }
        return true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        false
    }

    private func isInsideEdgeBackBlockingView(_ view: UIView?) -> Bool {
        var current = view
        while let v = current {
            if v is EdgeSwipeBackBlockingView {
                return true
            }
            current = v.superview
        }
        return false
    }

    private func isInsideScrolledHorizontalScrollView(_ view: UIView?) -> Bool {
        var current = view
        while let v = current {
            if let sv = v as? UIScrollView,
               sv.isScrollEnabled,
               sv.contentSize.width > sv.bounds.width + 1,
               sv.contentOffset.x > 1 {
                return true
            }
            current = v.superview
        }
        return false
    }
}

/// 驱动单次左边缘返回的 120Hz 状态控制器。
@MainActor
final class EdgeSwipeBackController: ObservableObject {
    @Published private(set) var offsetX: CGFloat = 0
    @Published private(set) var progress: CGFloat = 0
    @Published private(set) var isDraggingOrAnimating = false
    @Published private(set) var isCommitting = false

    var isEnabled = true
    /// 以命令式闭包询问遮罩/抽屉状态，避免在页面 body 订阅呈现对象引发整页重算。
    var isBlocked: @MainActor () -> Bool = { false }
    var reduceMotion = false
    var onBegin: (() -> Void)?
    var onCancel: (() -> Void)?
    var onCommit: () -> Void = {}

    private struct ActiveSpring {
        var fromX: CGFloat
        var toX: CGFloat
        var velocityX: CGFloat
        var startTime: CFTimeInterval
        var width: CGFloat
        var committing: Bool
    }

    private let token = UUID()
    private let backdrop: EdgeBackBackdrop
    private var spring: ActiveSpring?
    private var link: EdgeSwipeBackLink?
    private var baseOffsetX: CGFloat = 0
    private var startTranslationX: CGFloat = 0
    private var activeWidth: CGFloat = 0

    init(backdrop: EdgeBackBackdrop = .shared) {
        self.backdrop = backdrop
    }

    func commitFromButton(width: CGFloat) {
        guard isEnabled, !isBlocked(), !isCommitting, width > 0 else { return }
        if !isDraggingOrAnimating {
            isDraggingOrAnimating = true
            backdrop.begin(token: token)
            onBegin?()
        }
        commit(from: offsetX, velocity: 0, width: width)
    }

    @objc func handlePan(_ recognizer: LeftEdgeBackGestureRecognizer) {
        let win = recognizer.view?.window
        let width = win?.bounds.width ?? recognizer.view?.bounds.width ?? activeWidth
        guard width > 0 else { return }
        activeWidth = width
        let translationX = recognizer.translation(in: win ?? recognizer.view).x

        switch recognizer.state {
        case .began:
            guard !isCommitting else { return }
            let resuming = spring != nil && isDraggingOrAnimating
            spring = nil
            syncLink()
            baseOffsetX = resuming ? offsetX : 0
            startTranslationX = translationX
            isDraggingOrAnimating = true
            backdrop.begin(token: token, progress: EdgeSwipeBackRules.progress(translationX: baseOffsetX, width: width))
            if !resuming {
                onBegin?()
            }
        case .changed:
            guard isDraggingOrAnimating, !isCommitting else { return }
            let tx = min(width, max(0, baseOffsetX + translationX - startTranslationX))
            let p = EdgeSwipeBackRules.progress(translationX: tx, width: width)
            offsetX = tx
            progress = p
            backdrop.update(token: token, progress: p)
        case .ended:
            guard isDraggingOrAnimating, !isCommitting else { return }
            let tx = min(width, max(0, baseOffsetX + translationX - startTranslationX))
            let vx = recognizer.velocity(in: win ?? recognizer.view).x
            offsetX = tx
            progress = EdgeSwipeBackRules.progress(translationX: tx, width: width)
            if EdgeSwipeBackRules.shouldCommit(translationX: tx, velocityX: vx, width: width) {
                commit(from: tx, velocity: vx, width: width)
            } else {
                cancel(from: tx, velocity: vx, width: width)
            }
        case .cancelled, .failed:
            guard isDraggingOrAnimating, !isCommitting else { return }
            cancel(from: offsetX, velocity: 0, width: width)
        default:
            break
        }
    }

    func teardown() {
        spring = nil
        link?.stop()
        link = nil
        isDraggingOrAnimating = false
        isCommitting = false
        offsetX = 0
        progress = 0
        backdrop.end(token: token)
    }

    private func commit(from tx: CGFloat, velocity vx: CGFloat, width: CGFloat) {
        isCommitting = true
        if reduceMotion || UIAccessibility.isReduceMotionEnabled || tx >= width - 0.5 {
            offsetX = width
            progress = 1
            backdrop.update(token: token, progress: 1)
            finishCommit()
            return
        }
        startSpring(fromX: tx, toX: width, velocityX: max(0, vx), width: width, committing: true)
    }

    private func cancel(from tx: CGFloat, velocity vx: CGFloat, width: CGFloat) {
        if reduceMotion || UIAccessibility.isReduceMotionEnabled || (tx < 0.5 && abs(vx) < 20) {
            finishCancel()
            return
        }
        startSpring(fromX: tx, toX: 0, velocityX: vx, width: width, committing: false)
    }

    private func startSpring(fromX: CGFloat, toX: CGFloat, velocityX: CGFloat, width: CGFloat, committing: Bool) {
        spring = ActiveSpring(
            fromX: fromX,
            toX: toX,
            velocityX: velocityX,
            startTime: CACurrentMediaTime(),
            width: width,
            committing: committing
        )
        syncLink()
    }

    private func syncLink() {
        if spring != nil {
            if link == nil {
                link = EdgeSwipeBackLink { [weak self] in self?.tick() }
            }
            link?.start()
        } else {
            link?.stop()
        }
    }

    private func tick() {
        guard let s = spring else {
            syncLink()
            return
        }
        let step = ScopePagerMath.springStep(
            from: s.fromX,
            to: s.toX,
            initialVelocity: s.velocityX,
            elapsed: CACurrentMediaTime() - s.startTime,
            dampingRatio: SpringToken.snappy.damping,
            stiffness: SpringToken.snappy.stiffness
        )
        if step.settled {
            spring = nil
            syncLink()
            if s.committing {
                offsetX = s.toX
                progress = 1
                backdrop.update(token: token, progress: 1)
                finishCommit()
            } else {
                finishCancel()
            }
        } else {
            let clampedX = min(s.width, max(0, step.x))
            let p = EdgeSwipeBackRules.progress(translationX: clampedX, width: s.width)
            if offsetX != clampedX { offsetX = clampedX }
            if progress != p { progress = p }
            backdrop.update(token: token, progress: p)
        }
    }

    private func finishCommit() {
        spring = nil
        link?.stop()
        // 等视图拆除时由 teardown 释放底层状态，避免同时刷新宿主覆盖关闭 cover 的无动画事务。
        onCommit()
    }

    private func finishCancel() {
        spring = nil
        link?.stop()
        offsetX = 0
        progress = 0
        isDraggingOrAnimating = false
        isCommitting = false
        backdrop.end(token: token)
        onCancel?()
    }
}

@MainActor
private final class EdgeSwipeBackLink: NSObject {
    nonisolated(unsafe) private var link: CADisplayLink?
    private let onFrame: @MainActor () -> Void

    init(onFrame: @escaping @MainActor () -> Void) {
        self.onFrame = onFrame
        super.init()
    }

    deinit { link?.invalidate() }

    func start() {
        guard link == nil else { return }
        let display = CADisplayLink(target: self, selector: #selector(step))
        display.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        display.add(to: .main, forMode: .common)
        link = display
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    @objc private func step() { onFrame() }
}

/// 将左边缘手势挂到当前 `.fullScreenCover` 所属 `UIViewController.view` 的零交互探针。
@MainActor
private final class EdgeBackProbeView: UIView {
    weak var controller: EdgeSwipeBackController?
    private weak var attachedView: UIView?
    private var recognizer: LeftEdgeBackGestureRecognizer?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            detach()
        } else {
            attachIfNeeded()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if window != nil && attachedView == nil {
            attachIfNeeded()
        }
    }

    func attachIfNeeded() {
        guard window != nil, attachedView == nil, let controller else { return }
        guard let hostView = targetHostView() else { return }
        let pan = LeftEdgeBackGestureRecognizer(target: controller, action: #selector(EdgeSwipeBackController.handlePan(_:)))
        pan.isEdgeEnabled = { [weak controller] in
            guard let controller else { return false }
            return controller.isEnabled && !controller.isBlocked() && !controller.isCommitting
        }
        hostView.addGestureRecognizer(pan)
        attachedView = hostView
        recognizer = pan
    }

    func detach() {
        if let recognizer, let attachedView {
            attachedView.removeGestureRecognizer(recognizer)
        }
        recognizer = nil
        attachedView = nil
    }

    private func targetHostView() -> UIView? {
        var presentedRoot: UIViewController?
        var fallbackVC: UIViewController?
        var current: UIResponder? = self
        while let next = current?.next {
            if let vc = next as? UIViewController {
                if fallbackVC == nil { fallbackVC = vc }
                if vc.presentingViewController != nil {
                    presentedRoot = vc
                }
            }
            current = next
        }
        return (presentedRoot ?? fallbackVC)?.view ?? window
    }
}

private struct EdgeSwipeBackGestureBridge: UIViewRepresentable {
    var controller: EdgeSwipeBackController
    var enabled: Bool
    var isBlocked: @MainActor () -> Bool
    var reduceMotion: Bool
    var onBegin: (() -> Void)?
    var onCancel: (() -> Void)?
    var onCommit: () -> Void

    func makeUIView(context: Context) -> EdgeBackProbeView {
        let view = EdgeBackProbeView()
        sync(view)
        return view
    }

    func updateUIView(_ uiView: EdgeBackProbeView, context: Context) {
        sync(uiView)
        uiView.attachIfNeeded()
    }

    static func dismantleUIView(_ uiView: EdgeBackProbeView, coordinator: ()) {
        uiView.detach()
        uiView.controller?.teardown()
    }

    private func sync(_ view: EdgeBackProbeView) {
        controller.isEnabled = enabled
        controller.isBlocked = isBlocked
        controller.reduceMotion = reduceMotion
        controller.onBegin = onBegin
        controller.onCancel = onCancel
        controller.onCommit = onCommit
        view.controller = controller
    }
}

/// 隔离 120Hz 位移状态，不让被包装的页面在拖动期间重算自己的 `body`。
private struct EdgeSwipeBackStage<Content: View>: View {
    @ObservedObject var controller: EdgeSwipeBackController
    let enabled: Bool
    let isBlocked: @MainActor () -> Bool
    let reduceMotion: Bool
    let onBegin: (() -> Void)?
    let onCancel: (() -> Void)?
    let onCommit: () -> Void
    private let content: Content

    init(
        controller: EdgeSwipeBackController,
        enabled: Bool,
        isBlocked: @escaping @MainActor () -> Bool,
        reduceMotion: Bool,
        onBegin: (() -> Void)?,
        onCancel: (() -> Void)?,
        onCommit: @escaping () -> Void,
        @ViewBuilder content: () -> Content
    ) {
        self.controller = controller
        self.enabled = enabled
        self.isBlocked = isBlocked
        self.reduceMotion = reduceMotion
        self.onBegin = onBegin
        self.onCancel = onCancel
        self.onCommit = onCommit
        self.content = content()
    }

    var body: some View {
        let active = controller.isDraggingOrAnimating
        let tx = controller.offsetX
        let progress = controller.progress
        content
            .allowsHitTesting(!controller.isCommitting)
            .visualEffect { [tx] view, _ in
                view.offset(x: tx)
            }
            .background {
                if active {
                    Color.black
                        .opacity(EdgeSwipeBackRules.scrimOpacity(progress: progress))
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .leading) {
                if active {
                    LinearGradient(
                        colors: [.clear, .black.opacity(EdgeSwipeBackRules.shadowOpacity(progress: progress))],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: EdgeSwipeBackRules.shadowWidth)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .visualEffect { [tx] view, _ in
                        view.offset(x: tx - EdgeSwipeBackRules.shadowWidth)
                    }
                }
            }
            .background {
                EdgeSwipeBackGestureBridge(
                    controller: controller,
                    enabled: enabled,
                    isBlocked: isBlocked,
                    reduceMotion: reduceMotion,
                    onBegin: onBegin,
                    onCancel: onCancel,
                    onCommit: onCommit
                )
            }
    }
}

private struct EdgeSwipeBackModifier: ViewModifier {
    let enabled: Bool
    let isBlocked: @MainActor () -> Bool
    let onBegin: (() -> Void)?
    let onCancel: (() -> Void)?
    let onCommit: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var controller: EdgeSwipeBackController

    init(
        controller: @escaping () -> EdgeSwipeBackController,
        enabled: Bool,
        isBlocked: @escaping @MainActor () -> Bool,
        onBegin: (() -> Void)?,
        onCancel: (() -> Void)?,
        onCommit: @escaping () -> Void
    ) {
        _controller = StateObject(wrappedValue: controller())
        self.enabled = enabled
        self.isBlocked = isBlocked
        self.onBegin = onBegin
        self.onCancel = onCancel
        self.onCommit = onCommit
    }

    func body(content: Content) -> some View {
        EdgeSwipeBackStage(
            controller: controller,
            enabled: enabled,
            isBlocked: isBlocked,
            reduceMotion: reduceMotion,
            onBegin: onBegin,
            onCancel: onCancel,
            onCommit: onCommit
        ) {
            content
        }
    }
}

extension View {
    /// 给全屏二级页加上 iOS 原生风格的左边缘向右滑返回。
    /// `isBlocked` 用命令式闭包只在识别触摸和返回钮触发时读取，不把全局浮层状态绑进页面 `body`。
    func edgeSwipeBack(
        controller: @autoclosure @escaping () -> EdgeSwipeBackController = EdgeSwipeBackController(),
        enabled: Bool = true,
        isBlocked: @escaping @MainActor () -> Bool = { false },
        onBegin: (() -> Void)? = nil,
        onCancel: (() -> Void)? = nil,
        onCommit: @escaping () -> Void
    ) -> some View {
        modifier(EdgeSwipeBackModifier(controller: controller, enabled: enabled, isBlocked: isBlocked, onBegin: onBegin, onCancel: onCancel, onCommit: onCommit))
    }
}
