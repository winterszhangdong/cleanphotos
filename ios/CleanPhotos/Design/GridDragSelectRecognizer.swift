import UIKit
import UIKit.UIGestureRecognizerSubclass

/// 多选态下免长按横向起手拖选识别器。
/// - 直接继承 `UIGestureRecognizer` 而不是 `UIPanGestureRecognizer`：否则系统内置约 8pt pan 阈值会
///   在 `10pt` 方向判定前调用 `gestureRecognizerShouldBegin`，导致手势还没达到阈值就提前 `.failed`。
/// - 仅在已进入多选、起手落在静止缩略图上且横向先过 `activationSlop` 且 `|dx| >= |dy| * 1.5` 时接管；
/// - 纵向或略斜的拇指滚动立即置 `.failed`，零延迟让位给列表滚动。
@MainActor
final class GridDragSelectPanRecognizer: UIGestureRecognizer, UIGestureRecognizerDelegate {
    weak var targetScrollView: UIScrollView?
    var isSwipeSelectEnabled: () -> Bool = { false }
    var canBeginAt: (CGPoint) -> Bool = { _ in false }

    private(set) var startPointInView: CGPoint = .zero
    private var startPointInWindow: CGPoint = .zero
    private weak var trackedTouch: UITouch?
    private var startedOnTile = false
    private var locked = false

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = true
        delaysTouchesBegan = false
        delegate = self
    }

    override func location(in view: UIView?) -> CGPoint {
        trackedTouch?.location(in: view) ?? super.location(in: view)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        let activeCount = event.allTouches?.filter { $0.phase != .ended && $0.phase != .cancelled }.count ?? touches.count
        guard activeCount == 1,
              let touch = touches.first,
              let view,
              isSwipeSelectEnabled(),
              let sv = targetScrollView,
              !sv.isDragging,
              !sv.isDecelerating else {
            startedOnTile = false
            trackedTouch = nil
            state = .failed
            return
        }
        let ptView = touch.location(in: view)
        guard canBeginAt(ptView) else {
            startedOnTile = false
            trackedTouch = nil
            state = .failed
            return
        }
        trackedTouch = touch
        startPointInView = ptView
        startPointInWindow = touch.location(in: nil)
        startedOnTile = true
        locked = false
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesMoved(touches, with: event)
        let activeCount = event.allTouches?.filter { $0.phase != .ended && $0.phase != .cancelled }.count ?? touches.count
        guard startedOnTile, activeCount == 1, let touch = trackedTouch else {
            state = locked ? .cancelled : .failed
            return
        }
        guard touches.contains(touch) else { return }
        if !locked {
            guard isSwipeSelectEnabled() else {
                state = .failed
                return
            }
            let pt = touch.location(in: nil)
            switch GridDragSelectRules.decideDirection(
                dx: pt.x - startPointInWindow.x,
                dy: pt.y - startPointInWindow.y
            ) {
            case .verticalScroll:
                state = .failed
            case .horizontalSelect:
                locked = true
                state = .began
            case .undecided:
                break
            }
            return
        }
        state = .changed
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesEnded(touches, with: event)
        guard let touch = trackedTouch, touches.contains(touch) else { return }
        state = locked ? .ended : .failed
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesCancelled(touches, with: event)
        state = locked ? .cancelled : .failed
    }

    override func reset() {
        super.reset()
        trackedTouch = nil
        startedOnTile = false
        locked = false
        startPointInView = .zero
        startPointInWindow = .zero
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        startedOnTile && locked
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        otherGestureRecognizer === targetScrollView?.panGestureRecognizer
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        false
    }
}
