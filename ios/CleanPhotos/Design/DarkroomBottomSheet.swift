import QuartzCore
import SwiftUI
import UIKit

/// 120Hz 原生底部抽屉宿主：由 `CABasicAnimation` + 显式 `shadowPath` 驱动暗幕淡入淡出与托盘滑入滑出，
/// 收起第 0 帧零 SwiftUI diff，避免在 ProMotion 掉频或产生每帧离屏阴影重绘。
struct DarkroomBottomSheetHost<Content: View>: UIViewRepresentable {
    let isPresented: Bool
    let locale: Locale
    let reduceMotion: Bool
    let onDismiss: () -> Void
    let content: Content?

    init(
        isPresented: Bool,
        locale: Locale,
        reduceMotion: Bool,
        onDismiss: @escaping () -> Void,
        @ViewBuilder content: () -> Content?
    ) {
        self.isPresented = isPresented
        self.locale = locale
        self.reduceMotion = reduceMotion
        self.onDismiss = onDismiss
        self.content = isPresented ? content() : nil
    }

    func makeUIView(context: Context) -> DarkroomBottomSheetView<Content> {
        let view = DarkroomBottomSheetView<Content>()
        view.configure(
            isPresented: isPresented,
            content: content,
            locale: locale,
            reduceMotion: reduceMotion,
            onDismiss: onDismiss
        )
        return view
    }

    func updateUIView(_ uiView: DarkroomBottomSheetView<Content>, context: Context) {
        uiView.configure(
            isPresented: isPresented,
            content: content,
            locale: locale,
            reduceMotion: reduceMotion,
            onDismiss: onDismiss
        )
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: DarkroomBottomSheetView<Content>, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }

    static func dismantleUIView(_ uiView: DarkroomBottomSheetView<Content>, coordinator: ()) {
        uiView.teardown()
    }
}

private struct SheetRootView<Content: View>: View {
    let content: Content?
    let locale: Locale

    var body: some View {
        Group {
            if let content {
                content
            }
        }
        .environment(\.locale, locale)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .preferredColorScheme(.dark)
        .reduceMotionGate()
    }
}

private final class SheetHostingController<Content: View>: UIHostingController<SheetRootView<Content>> {
    var onLayoutNeeded: (() -> Void)?

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        onLayoutNeeded?()
    }
}

@MainActor
final class DarkroomBottomSheetView<Content: View>: UIView, EdgeSwipeBackBlockingView {
    private let scrimView = UIView()
    private let sheetContainer = UIView()
    private let sheetCardView = UIView()
    private let hostingController: SheetHostingController<Content>

    private var isPresented = false
    private var reduceMotion = false
    private var locale: Locale = .current
    private var onDismiss: () -> Void = {}

    private var animationToken = 0
    private var pendingPresentAnimation = false
    private var lastBoundsSize: CGSize = .zero
    private var lastSafeInsets: UIEdgeInsets = .zero
    private var lastSheetSize: CGSize = .zero
    private var isLayingOutSheet = false
    private weak var attachedParentVC: UIViewController?

    override init(frame: CGRect) {
        self.hostingController = SheetHostingController(rootView: SheetRootView(content: nil, locale: .current))
        super.init(frame: frame)

        backgroundColor = .clear
        isHidden = true
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true

        scrimView.backgroundColor = DarkroomUIColors.dialogScrim
        scrimView.layer.opacity = 0
        scrimView.layer.actions = ["opacity": NSNull(), "bounds": NSNull(), "position": NSNull()]
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleScrimTap))
        scrimView.addGestureRecognizer(tap)
        addSubview(scrimView)

        sheetContainer.backgroundColor = .clear
        sheetContainer.clipsToBounds = false
        sheetContainer.layer.shadowColor = DarkroomUIColors.dialogShadow.cgColor
        sheetContainer.layer.shadowOpacity = 1
        sheetContainer.layer.shadowRadius = 24
        sheetContainer.layer.shadowOffset = CGSize(width: 0, height: -6)
        sheetContainer.layer.actions = [
            "bounds": NSNull(),
            "position": NSNull(),
            "transform": NSNull(),
            "shadowPath": NSNull(),
        ]
        addSubview(sheetContainer)

        sheetCardView.backgroundColor = DarkroomUIColors.tray
        sheetCardView.clipsToBounds = true
        sheetCardView.layer.cornerRadius = DarkroomDimens.langSheetCorner
        sheetCardView.layer.cornerCurve = .continuous
        sheetCardView.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        sheetCardView.layer.borderWidth = 1
        sheetCardView.layer.borderColor = DarkroomUIColors.rim2.cgColor
        sheetCardView.layer.actions = ["bounds": NSNull(), "position": NSNull()]
        sheetContainer.addSubview(sheetCardView)

        hostingController.view.backgroundColor = .clear
        hostingController.safeAreaRegions = []
        hostingController.onLayoutNeeded = { [weak self] in
            guard let self, !self.isHidden, self.isPresented, !self.isLayingOutSheet else { return }
            self.layoutSheetIfNeeded(force: false)
        }
        sheetContainer.addSubview(hostingController.view)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            attachHostingControllerIfNeeded()
            if pendingPresentAnimation && isPresented && bounds.width > 1 && bounds.height > 1 {
                startPendingPresent()
            }
        } else {
            detachHostingController()
        }
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        if !isHidden {
            layoutSheetIfNeeded(force: true)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        scrimView.frame = bounds
        CATransaction.commit()

        let sizeChanged = abs(bounds.width - lastBoundsSize.width) > 0.5 || abs(bounds.height - lastBoundsSize.height) > 0.5
        if sizeChanged {
            lastBoundsSize = bounds.size
        }

        guard !isHidden else { return }
        if pendingPresentAnimation && isPresented && window != nil && bounds.width > 1 && bounds.height > 1 {
            startPendingPresent()
        } else if sizeChanged {
            layoutSheetIfNeeded(force: true)
        }
    }

    func configure(
        isPresented: Bool,
        content: Content?,
        locale: Locale,
        reduceMotion: Bool,
        onDismiss: @escaping () -> Void
    ) {
        let wasPresented = self.isPresented
        self.isPresented = isPresented
        self.locale = locale
        self.reduceMotion = reduceMotion
        self.onDismiss = onDismiss

        if isPresented, let content {
            hostingController.rootView = SheetRootView(content: content, locale: locale)
            if wasPresented {
                layoutSheetIfNeeded(force: false)
            } else {
                presentSheet()
            }
        } else if wasPresented && !isPresented {
            dismissSheet()
        }
    }

    func teardown() {
        animationToken += 1
        pendingPresentAnimation = false
        sheetContainer.layer.removeAllAnimations()
        scrimView.layer.removeAllAnimations()
        hostingController.onLayoutNeeded = nil
        detachHostingController()
    }

    @objc private func handleScrimTap() {
        guard isPresented else { return }
        onDismiss()
    }

    private func presentSheet() {
        let wasVisible = !isHidden
        animationToken += 1
        let token = animationToken
        isUserInteractionEnabled = true
        accessibilityElementsHidden = false
        attachHostingControllerIfNeeded()

        guard window != nil, bounds.width > 1, bounds.height > 1 else {
            isHidden = false
            scrimView.layer.opacity = 0
            pendingPresentAnimation = true
            return
        }
        prepareAndStartPresent(token: token, wasVisible: wasVisible)
    }

    private func startPendingPresent() {
        let wasVisible = lastSheetSize.height > 1
        prepareAndStartPresent(token: animationToken, wasVisible: wasVisible)
    }

    private func prepareAndStartPresent(token: Int, wasVisible: Bool) {
        pendingPresentAnimation = false
        layoutSheetIfNeeded(force: true)

        if wasVisible {
            isHidden = false
            startPresentAnimation(wasVisible: true)
            return
        }

        // 首次从隐藏态弹出时，nested UIHostingController 的首帧层提交会延后到当前外层 SwiftUI 更新结束之后。
        // 先把底板停在屏外，等一个 RunLoop 让 SwiftUI 完成子树绘制后再起表，避免底板空滑 1–2 帧。
        let dismissY = BottomSheetMotionRules.dismissOffset(sheetHeight: lastSheetSize.height)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sheetContainer.layer.removeAnimation(forKey: "sheetSlide")
        scrimView.layer.removeAnimation(forKey: "scrimFade")
        sheetContainer.layer.transform = CATransform3DMakeTranslation(0, dismissY, 0)
        scrimView.layer.opacity = 0
        CATransaction.commit()
        isHidden = false
        hostingController.view.setNeedsLayout()

        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.animationToken == token, self.isPresented, !self.isHidden else { return }
                self.startPresentAnimation(wasVisible: false)
            }
        }
    }

    private func startPresentAnimation(wasVisible: Bool) {
        pendingPresentAnimation = false
        hostingController.view.setNeedsLayout()
        hostingController.view.layoutIfNeeded()
        layoutSheetIfNeeded(force: false)

        let dismissY = BottomSheetMotionRules.dismissOffset(sheetHeight: lastSheetSize.height)
        let startY: CGFloat
        let startScrim: Float
        if wasVisible {
            startY = sheetContainer.layer.presentation()?.transform.m42 ?? sheetContainer.layer.transform.m42
            startScrim = scrimView.layer.presentation()?.opacity ?? scrimView.layer.opacity
        } else {
            startY = dismissY
            startScrim = 0
        }

        sheetContainer.layer.removeAnimation(forKey: "sheetSlide")
        scrimView.layer.removeAnimation(forKey: "scrimFade")

        if reduceMotion || UIAccessibility.isReduceMotionEnabled || dismissY <= 1 {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            sheetContainer.layer.transform = CATransform3DIdentity
            scrimView.layer.opacity = 1
            CATransaction.commit()
            return
        }

        let duration = BottomSheetMotionRules.enterDuration(from: startY, dismissY: dismissY)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sheetContainer.layer.transform = CATransform3DIdentity
        scrimView.layer.opacity = 1

        let slide = CABasicAnimation(keyPath: "transform.translation.y")
        slide.fromValue = startY
        slide.toValue = 0
        slide.duration = duration
        slide.timingFunction = DarkroomMotion.standardTimingFunction()
        slide.preferredFrameRateRange = DarkroomMotion.highRefreshRate
        sheetContainer.layer.add(slide, forKey: "sheetSlide")

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = startScrim
        fade.toValue = 1.0
        fade.duration = duration
        fade.timingFunction = DarkroomMotion.standardTimingFunction()
        fade.preferredFrameRateRange = DarkroomMotion.highRefreshRate
        scrimView.layer.add(fade, forKey: "scrimFade")
        CATransaction.commit()
    }

    private func dismissSheet() {
        animationToken += 1
        let token = animationToken
        pendingPresentAnimation = false
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true

        guard !isHidden else {
            finishDismissHidden()
            return
        }

        let dismissY = BottomSheetMotionRules.dismissOffset(sheetHeight: lastSheetSize.height)
        let startY = sheetContainer.layer.presentation()?.transform.m42 ?? sheetContainer.layer.transform.m42
        let startScrim = scrimView.layer.presentation()?.opacity ?? scrimView.layer.opacity

        sheetContainer.layer.removeAnimation(forKey: "sheetSlide")
        scrimView.layer.removeAnimation(forKey: "scrimFade")

        if reduceMotion || UIAccessibility.isReduceMotionEnabled || dismissY <= 1 || startY >= dismissY - 0.5 {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            sheetContainer.layer.transform = CATransform3DMakeTranslation(0, dismissY, 0)
            scrimView.layer.opacity = 0
            CATransaction.commit()
            finishDismissHidden()
            return
        }

        let duration = BottomSheetMotionRules.exitDuration(from: startY, dismissY: dismissY)
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.animationToken == token, !self.isPresented else { return }
                self.finishDismissHidden()
            }
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sheetContainer.layer.transform = CATransform3DMakeTranslation(0, dismissY, 0)
        scrimView.layer.opacity = 0
        CATransaction.commit()

        let slide = CABasicAnimation(keyPath: "transform.translation.y")
        slide.fromValue = startY
        slide.toValue = dismissY
        slide.duration = duration
        slide.timingFunction = DarkroomMotion.accelerateTimingFunction()
        slide.preferredFrameRateRange = DarkroomMotion.highRefreshRate
        sheetContainer.layer.add(slide, forKey: "sheetSlide")

        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = startScrim
        fade.toValue = 0.0
        fade.duration = duration
        fade.timingFunction = DarkroomMotion.standardTimingFunction()
        fade.preferredFrameRateRange = DarkroomMotion.highRefreshRate
        scrimView.layer.add(fade, forKey: "scrimFade")
        CATransaction.commit()
    }

    private func finishDismissHidden() {
        isHidden = true
        lastSheetSize = .zero
        hostingController.rootView = SheetRootView(content: nil, locale: locale)
    }

    private func layoutSheetIfNeeded(force: Bool) {
        guard bounds.width > 1, bounds.height > 1 else { return }
        let safe = safeAreaInsets
        let contentWidth = max(1, bounds.width - safe.left - safe.right)
        let maxContentHeight = max(1, bounds.height - safe.top - safe.bottom - 24)
        let measured = hostingController.sizeThatFits(in: CGSize(width: contentWidth, height: maxContentHeight))
        let totalHeight = min(bounds.height - safe.top, ceil(measured.height) + safe.bottom)
        let nextSheetSize = CGSize(width: bounds.width, height: totalHeight)

        let safeChanged = abs(safe.left - lastSafeInsets.left) > 0.5
            || abs(safe.right - lastSafeInsets.right) > 0.5
            || abs(safe.top - lastSafeInsets.top) > 0.5
            || abs(safe.bottom - lastSafeInsets.bottom) > 0.5
        let sizeChanged = abs(nextSheetSize.width - lastSheetSize.width) > 0.5
            || abs(nextSheetSize.height - lastSheetSize.height) > 0.5
        guard force || sizeChanged || safeChanged else { return }

        isLayingOutSheet = true
        defer { isLayingOutSheet = false }

        lastSheetSize = nextSheetSize
        lastSafeInsets = safe

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // 有 transform 时绝不写 frame，改写 bounds 与 center 以保持运行中的滑移动画不被打断。
        let sheetBounds = CGRect(origin: .zero, size: nextSheetSize)
        sheetContainer.bounds = sheetBounds
        sheetContainer.center = CGPoint(x: bounds.width / 2, y: bounds.height - nextSheetSize.height / 2)
        sheetContainer.layer.shadowPath = UIBezierPath(
            roundedRect: sheetBounds,
            byRoundingCorners: [.topLeft, .topRight],
            cornerRadii: CGSize(width: DarkroomDimens.langSheetCorner, height: DarkroomDimens.langSheetCorner)
        ).cgPath
        sheetCardView.frame = CGRect(x: 0, y: 0, width: bounds.width, height: totalHeight + 1)
        hostingController.view.frame = CGRect(
            x: safe.left,
            y: 0,
            width: contentWidth,
            height: max(0, totalHeight - safe.bottom)
        )
        CATransaction.commit()
    }

    private func attachHostingControllerIfNeeded() {
        guard let parent = nearestViewController() else { return }
        if attachedParentVC === parent && hostingController.parent === parent { return }
        detachHostingController()
        parent.addChild(hostingController)
        hostingController.didMove(toParent: parent)
        attachedParentVC = parent
    }

    private func detachHostingController() {
        guard hostingController.parent != nil else {
            attachedParentVC = nil
            return
        }
        hostingController.willMove(toParent: nil)
        hostingController.removeFromParent()
        attachedParentVC = nil
    }

    private func nearestViewController() -> UIViewController? {
        var next: UIResponder? = self
        while let current = next?.next {
            if let vc = current as? UIViewController {
                return vc
            }
            next = current
        }
        return nil
    }
}
