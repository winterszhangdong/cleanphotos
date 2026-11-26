import CoreText
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// 照片页「全部」右侧日期滑块（纯 UIKit 120Hz）：
/// - 列表静止时隐藏且不拦截触摸；滚动或松手停留 `DarkroomMotion.scrubberHold`（900ms）期间可见。
/// - 拖动按天均匀跳转，旁边浮出固定宽度的托盘日期气泡，拇指实时跟手，零 SwiftUI 重组。
@MainActor
final class PhotosDateScrubberView: UIView {
    private let hitAccessibilityView: ScrubA11yHit = {
        let v = ScrubA11yHit()
        v.backgroundColor = .clear
        v.isUserInteractionEnabled = false
        v.accessibilityIdentifier = "date-scrubber"
        v.accessibilityTraits = .adjustable
        return v
    }()

    private let thumbView: UIView = {
        let v = UIView()
        v.backgroundColor = DarkroomUIColors.paper
        v.layer.cornerRadius = DarkroomDimens.scrubberThumbWidth / 2
        v.layer.cornerCurve = .continuous
        v.isUserInteractionEnabled = false
        v.alpha = 0
        return v
    }()

    private let bubbleView = PhotosScrubBubbleView()
    private lazy var scrubRecognizer = ImmediateScrubGestureRecognizer(target: self, action: #selector(handleScrub(_:)))

    private(set) var isScrubbing = false
    private var isShown = false
    private var isInteractive = false
    private var fadeAnimator: UIViewPropertyAnimator?

    private var days: [PhotoDaySection] = []
    private var locale: Locale = .current
    private var chromeHeight: CGFloat = DarkroomDimens.photosHeaderHeight + DarkroomDimens.scopeRowHeight
    private var safeViewportHeight: CGFloat = 0
    private var reduceMotion = false

    private var currentFraction: CGFloat = 0
    private var lastBubbleDayId: String?
    private var lastBubbleSize: CGSize = .zero
    private var lastEmittedDayIndex: Int?

    var onScrubStateChanged: ((Bool) -> Void)?
    var onScrubToDay: ((_ dayIndex: Int, _ dayId: String) -> Void)?
    /// 读屏加减跳了一天，滑块已经露出来，外面负责 900ms 后再淡出。
    var onReveal: (() -> Void)?

    var hasDays: Bool { !days.isEmpty }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        clipsToBounds = false
        isAccessibilityElement = false

        addSubview(hitAccessibilityView)
        addSubview(bubbleView)
        addSubview(thumbView)
        addGestureRecognizer(scrubRecognizer)
        hitAccessibilityView.onStep = { [weak self] delta in
            self?.step(by: delta)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private var trackTop: CGFloat { chromeHeight }

    private var trackBottom: CGFloat {
        let safeH = safeViewportHeight > 1
            ? min(bounds.height, safeViewportHeight)
            : max(0, bounds.height - safeAreaInsets.bottom)
        let bottomReserve = DarkroomDimens.navBottom + DarkroomDimens.navHeight + DarkroomDimens.undoAboveNav
        return max(trackTop + DarkroomDimens.scrubberThumbHeight, safeH - bottomReserve)
    }

    private var hitRect: CGRect {
        let w = DarkroomDimens.minTouch
        let h = max(DarkroomDimens.scrubberThumbHeight, trackBottom - trackTop)
        return CGRect(x: max(0, bounds.width - w), y: trackTop, width: w, height: h)
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard isInteractive, !days.isEmpty, bounds.width > 1 else { return false }
        return hitRect.contains(point)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let b = bounds
        guard b.width > 1 else { return }

        hitAccessibilityView.frame = hitRect

        let thumbW = DarkroomDimens.scrubberThumbWidth
        let thumbH = DarkroomDimens.scrubberThumbHeight
        thumbView.bounds = CGRect(x: 0, y: 0, width: thumbW, height: thumbH)
        thumbView.center = CGPoint(
            x: b.width - DarkroomDimens.scrubberInset - thumbW / 2,
            y: thumbH / 2
        )

        if !bubbleView.isHidden, lastBubbleSize != .zero {
            bubbleView.bounds = CGRect(origin: .zero, size: lastBubbleSize)
            bubbleView.center = CGPoint(
                x: b.width - DarkroomDimens.minTouch - DarkroomDimens.scrubberBubbleGap - lastBubbleSize.width / 2,
                y: lastBubbleSize.height / 2
            )
        }

        applyThumbAndBubblePosition()
    }

    func configure(
        days: [PhotoDaySection],
        locale: Locale,
        chromeHeight: CGFloat,
        safeViewportHeight: CGFloat,
        reduceMotion: Bool
    ) {
        let geometryChanged = abs(self.chromeHeight - chromeHeight) > 0.5
            || abs(self.safeViewportHeight - safeViewportHeight) > 0.5
        let localeChanged = self.locale.identifier != locale.identifier
        self.days = days
        self.locale = locale
        self.chromeHeight = chromeHeight
        self.safeViewportHeight = safeViewportHeight
        self.reduceMotion = reduceMotion

        if localeChanged {
            hitAccessibilityView.accessibilityLabel = L10n.string("cd_date_scrubber", locale: locale)
            lastBubbleDayId = nil
        }

        if days.isEmpty && isScrubbing {
            cancelActiveScrub(hideImmediately: true)
            return
        }

        if geometryChanged {
            setNeedsLayout()
        } else {
            applyThumbAndBubblePosition()
        }
    }

    func setScrollFraction(_ fraction: CGFloat) {
        guard !isScrubbing else { return }
        let clamped = min(1, max(0, fraction))
        if abs(clamped - currentFraction) < 0.0001 { return }
        currentFraction = clamped
        applyThumbAndBubblePosition()
        updateAccessibilityValueForCurrentDay()
    }

    /// 顶栏收起时轨道跟着露出来的顶栏下沿走。滚动帧里调用，不触发布局。
    func setTrackTop(_ top: CGFloat) {
        guard abs(chromeHeight - top) > 0.5 else { return }
        chromeHeight = top
        hitAccessibilityView.frame = hitRect
        applyThumbAndBubblePosition()
    }

    func setVisible(_ visible: Bool, animated: Bool) {
        if !visible && isScrubbing { return }
        guard visible != isShown || (visible && thumbView.alpha < 0.99) else { return }

        if let fadeAnimator {
            if let pres = thumbView.layer.presentation() {
                thumbView.alpha = CGFloat(pres.opacity)
            }
            fadeAnimator.stopAnimation(true)
            self.fadeAnimator = nil
        }
        isShown = visible

        if visible {
            setInteractive(true)
            if !animated || reduceMotion {
                thumbView.alpha = 1
                return
            }
            let timing = UICubicTimingParameters(
                controlPoint1: CGPoint(x: 0.2, y: 0),
                controlPoint2: CGPoint(x: 0, y: 1)
            )
            let anim = UIViewPropertyAnimator(duration: DarkroomMotion.short, timingParameters: timing)
            anim.addAnimations { [weak self] in
                self?.thumbView.alpha = 1
            }
            anim.addCompletion { [weak self] _ in
                self?.fadeAnimator = nil
            }
            fadeAnimator = anim
            anim.startAnimation()
        } else {
            if !animated || reduceMotion || thumbView.alpha < 0.01 {
                thumbView.alpha = 0
                setInteractive(false)
                return
            }
            // 淡出期间保留热区，让用户临消失前仍能抓住滑块。
            let timing = UICubicTimingParameters(
                controlPoint1: CGPoint(x: 0.2, y: 0),
                controlPoint2: CGPoint(x: 0, y: 1)
            )
            let anim = UIViewPropertyAnimator(duration: DarkroomMotion.short, timingParameters: timing)
            anim.addAnimations { [weak self] in
                self?.thumbView.alpha = 0
            }
            anim.addCompletion { [weak self] position in
                guard let self else { return }
                self.fadeAnimator = nil
                if position == .end && !self.isShown && !self.isScrubbing {
                    self.setInteractive(false)
                }
            }
            fadeAnimator = anim
            anim.startAnimation()
        }
    }

    func cancelActiveScrub(hideImmediately: Bool) {
        if isScrubbing {
            scrubRecognizer.isEnabled = false
            scrubRecognizer.isEnabled = true
            finishScrub()
        }
        if hideImmediately {
            setVisible(false, animated: false)
        }
    }

    private func setInteractive(_ active: Bool) {
        guard isInteractive != active else { return }
        isInteractive = active
        hitAccessibilityView.isAccessibilityElement = active
        if active {
            hitAccessibilityView.accessibilityLabel = L10n.string("cd_date_scrubber", locale: locale)
        }
    }

    @objc private func handleScrub(_ g: ImmediateScrubGestureRecognizer) {
        switch g.state {
        case .began:
            guard !days.isEmpty else { return }
            isScrubbing = true
            lastEmittedDayIndex = nil
            lastBubbleDayId = nil
            setVisible(true, animated: !reduceMotion)
            onScrubStateChanged?(true)
            updateScrub(atY: g.location(in: self).y)
        case .changed:
            guard isScrubbing, !days.isEmpty else { return }
            updateScrub(atY: g.location(in: self).y)
        case .ended:
            guard isScrubbing else { return }
            if !days.isEmpty {
                updateScrub(atY: g.location(in: self).y)
            }
            finishScrub()
        case .cancelled, .failed:
            guard isScrubbing else { return }
            finishScrub()
        default:
            break
        }
    }

    private func updateScrub(atY y: CGFloat) {
        guard !days.isEmpty else { return }
        let fraction = ScrollChrome.scrubFractionFromTouch(
            y: y,
            trackTop: trackTop,
            trackBottom: trackBottom,
            thumbHeight: DarkroomDimens.scrubberThumbHeight
        )
        currentFraction = fraction
        let dayIdx = ScrollChrome.scrubDayIndex(fraction: fraction, dayCount: days.count)
        let day = days[dayIdx]

        if lastBubbleDayId != day.id || bubbleView.isHidden {
            lastBubbleDayId = day.id
            let size = bubbleView.update(day: day, locale: locale)
            lastBubbleSize = size
            bubbleView.bounds = CGRect(origin: .zero, size: size)
            bubbleView.center = CGPoint(
                x: bounds.width - DarkroomDimens.minTouch - DarkroomDimens.scrubberBubbleGap - size.width / 2,
                y: size.height / 2
            )
            bubbleView.isHidden = false
            bubbleView.isAccessibilityElement = true
        }

        applyThumbAndBubblePosition()

        updateAccessibilityValue(for: day)
        if lastEmittedDayIndex != dayIdx {
            lastEmittedDayIndex = dayIdx
            onScrubToDay?(dayIdx, day.id)
        }
    }

    private func step(by delta: Int) {
        guard !days.isEmpty else { return }
        let current = ScrollChrome.scrubDayIndex(fraction: currentFraction, dayCount: days.count)
        let next = min(days.count - 1, max(0, current + delta))
        currentFraction = days.count <= 1 ? 0 : CGFloat(next) / CGFloat(days.count - 1)
        let day = days[next]
        updateAccessibilityValue(for: day)
        applyThumbAndBubblePosition()
        onScrubToDay?(next, day.id)
        setVisible(true, animated: !reduceMotion)
        onReveal?()
    }

    private func updateAccessibilityValueForCurrentDay() {
        guard !days.isEmpty else { return }
        let index = ScrollChrome.scrubDayIndex(fraction: currentFraction, dayCount: days.count)
        updateAccessibilityValue(for: days[index])
    }

    private func updateAccessibilityValue(for day: PhotoDaySection) {
        if day.id == DayKeyRule.unknown {
            hitAccessibilityView.accessibilityValue = L10n.string("date_unknown", locale: locale)
            return
        }
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: day.date)
        let label = ScrubDateFormat.label(
            year: parts.year ?? 0,
            month: parts.month ?? 1,
            day: parts.day ?? 1,
            locale: locale
        )
        hitAccessibilityView.accessibilityValue = ScrubDateFormat.phrase(label)
    }

    private func finishScrub() {
        isScrubbing = false
        bubbleView.isHidden = true
        bubbleView.isAccessibilityElement = false
        lastBubbleDayId = nil
        lastBubbleSize = .zero
        lastEmittedDayIndex = nil
        onScrubStateChanged?(false)
    }

    private func applyThumbAndBubblePosition() {
        let thumbY = ScrollChrome.scrubThumbY(
            fraction: currentFraction,
            top: trackTop,
            bottom: trackBottom,
            thumbHeight: DarkroomDimens.scrubberThumbHeight
        )
        thumbView.transform = CGAffineTransform(translationX: 0, y: thumbY)

        if !bubbleView.isHidden {
            let bubbleH = lastBubbleSize.height > 0 ? lastBubbleSize.height : bubbleView.bounds.height
            let centered = thumbY + (DarkroomDimens.scrubberThumbHeight - bubbleH) / 2
            let maxBubbleY = max(trackTop, trackBottom - bubbleH)
            let bubbleY = min(maxBubbleY, max(trackTop, centered))
            bubbleView.transform = CGAffineTransform(translationX: 0, y: bubbleY)
        }
    }
}

/// 读屏加减：往下一天 / 往上一天。
@MainActor
private final class ScrubA11yHit: UIView {
    var onStep: ((Int) -> Void)?

    override func accessibilityIncrement() { onStep?(1) }
    override func accessibilityDecrement() { onStep?(-1) }
}

/// 零延迟单指滑块手势：touchesBegan 立即进入 `.began`，拖动中即使手指左右离开热区仍持续跟踪。
@MainActor
private final class ImmediateScrubGestureRecognizer: UIGestureRecognizer {
    private weak var trackedTouch: UITouch?

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = true
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if let trackedTouch {
            for touch in touches where touch !== trackedTouch {
                ignore(touch, for: event)
            }
            return
        }
        guard let first = touches.first else { return }
        trackedTouch = first
        for touch in touches where touch !== first {
            ignore(touch, for: event)
        }
        state = .began
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let trackedTouch, touches.contains(trackedTouch) else { return }
        state = .changed
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let trackedTouch, touches.contains(trackedTouch) else { return }
        state = .ended
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let trackedTouch, touches.contains(trackedTouch) else { return }
        state = .cancelled
    }

    override func reset() {
        trackedTouch = nil
        super.reset()
    }
}

/// 滑块日期气泡：托盘底 + 1pt 细线 + 菜单圆角。中文/英文各槽位按固定宽度预量，数字变化时气泡不抖动。
@MainActor
private final class PhotosScrubBubbleView: UIView {
    private struct LocaleMetrics {
        let localeId: String
        let chinese: Bool
        let lineHeight: CGFloat
        let twoDigitWidth: CGFloat
        let yearWidth: CGFloat
        let monthSlotWidth: CGFloat
        let unitYearWidth: CGFloat
        let unitMonthWidth: CGFloat
        let unitDayWidth: CGFloat
        let spaceWidth: CGFloat
        let commaSpaceWidth: CGFloat
    }

    private static let bubbleFont: UIFont = makeTabularFont()

    private let yearLabel = makeLabel(alignment: .right)
    private let unitYearLabel = makeLabel(alignment: .left, text: "年")
    private let monthLabel = makeLabel(alignment: .right)
    private let unitMonthLabel = makeLabel(alignment: .left, text: "月")
    private let dayLabel = makeLabel(alignment: .right)
    private let unitDayLabel = makeLabel(alignment: .left, text: "日")
    private let spaceLabel = makeLabel(alignment: .left, text: " ")
    private let commaSpaceLabel = makeLabel(alignment: .left, text: ", ")
    private let unknownLabel = makeLabel(alignment: .center)

    private var cachedMetrics: LocaleMetrics?
    private var lastKey: String?
    private var lastSize: CGSize = .zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isHidden = true
        backgroundColor = DarkroomUIColors.tray
        layer.cornerRadius = DarkroomDimens.menuItemCorner
        layer.cornerCurve = .continuous
        layer.borderWidth = 1
        layer.borderColor = DarkroomUIColors.rim.cgColor
        accessibilityIdentifier = "date-scrubber-bubble"

        for v in [yearLabel, unitYearLabel, monthLabel, unitMonthLabel, dayLabel, unitDayLabel, spaceLabel, commaSpaceLabel, unknownLabel] {
            addSubview(v)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(day: PhotoDaySection, locale: Locale) -> CGSize {
        let metrics = localeMetrics(for: locale)
        let key = "\(day.id)|\(locale.identifier)"
        if key == lastKey, lastSize != .zero {
            return lastSize
        }
        lastKey = key

        let padH = DarkroomDimens.menuHeaderPadding
        let padV = DarkroomDimens.photosHeaderBottom
        let h = metrics.lineHeight

        if day.id == DayKeyRule.unknown {
            for v in [yearLabel, unitYearLabel, monthLabel, unitMonthLabel, dayLabel, unitDayLabel, spaceLabel, commaSpaceLabel] {
                v.isHidden = true
            }
            let text = L10n.string("date_unknown", locale: locale)
            unknownLabel.text = text
            unknownLabel.isHidden = false
            let textW = Self.measureWidth(text)
            unknownLabel.frame = CGRect(x: padH, y: padV, width: textW, height: h)
            accessibilityLabel = text
            lastSize = CGSize(width: textW + padH * 2, height: h + padV * 2)
            return lastSize
        }

        unknownLabel.isHidden = true
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: day.date)
        let label = ScrubDateFormat.label(
            year: parts.year ?? 0,
            month: parts.month ?? 1,
            day: parts.day ?? 1,
            locale: locale
        )
        accessibilityLabel = ScrubDateFormat.phrase(label)

        var x = padH
        if label.chinese {
            spaceLabel.isHidden = true
            commaSpaceLabel.isHidden = true
            for v in [yearLabel, unitYearLabel, monthLabel, unitMonthLabel, dayLabel, unitDayLabel] {
                v.isHidden = false
            }

            yearLabel.textAlignment = .right
            yearLabel.text = label.year
            yearLabel.frame = CGRect(x: x, y: padV, width: metrics.yearWidth, height: h)
            x += metrics.yearWidth

            unitYearLabel.frame = CGRect(x: x, y: padV, width: metrics.unitYearWidth, height: h)
            x += metrics.unitYearWidth

            monthLabel.textAlignment = .right
            monthLabel.text = label.month
            monthLabel.frame = CGRect(x: x, y: padV, width: metrics.twoDigitWidth, height: h)
            x += metrics.twoDigitWidth

            unitMonthLabel.frame = CGRect(x: x, y: padV, width: metrics.unitMonthWidth, height: h)
            x += metrics.unitMonthWidth

            dayLabel.textAlignment = .right
            dayLabel.text = label.day
            dayLabel.frame = CGRect(x: x, y: padV, width: metrics.twoDigitWidth, height: h)
            x += metrics.twoDigitWidth

            unitDayLabel.frame = CGRect(x: x, y: padV, width: metrics.unitDayWidth, height: h)
            x += metrics.unitDayWidth
        } else {
            unitYearLabel.isHidden = true
            unitMonthLabel.isHidden = true
            unitDayLabel.isHidden = true
            for v in [monthLabel, spaceLabel, dayLabel, commaSpaceLabel, yearLabel] {
                v.isHidden = false
            }

            monthLabel.textAlignment = .left
            monthLabel.text = label.month
            monthLabel.frame = CGRect(x: x, y: padV, width: metrics.monthSlotWidth, height: h)
            x += metrics.monthSlotWidth

            spaceLabel.frame = CGRect(x: x, y: padV, width: metrics.spaceWidth, height: h)
            x += metrics.spaceWidth

            dayLabel.textAlignment = .right
            dayLabel.text = label.day
            dayLabel.frame = CGRect(x: x, y: padV, width: metrics.twoDigitWidth, height: h)
            x += metrics.twoDigitWidth

            commaSpaceLabel.frame = CGRect(x: x, y: padV, width: metrics.commaSpaceWidth, height: h)
            x += metrics.commaSpaceWidth

            yearLabel.textAlignment = .left
            yearLabel.text = label.year
            yearLabel.frame = CGRect(x: x, y: padV, width: metrics.yearWidth, height: h)
            x += metrics.yearWidth
        }

        lastSize = CGSize(width: x + padH, height: h + padV * 2)
        return lastSize
    }

    private func localeMetrics(for locale: Locale) -> LocaleMetrics {
        if let cachedMetrics, cachedMetrics.localeId == locale.identifier {
            return cachedMetrics
        }
        let chinese = ScrubDateFormat.isChinese(locale)
        let twoDigitWidth = ["00", "28", "31", "88"].map(Self.measureWidth).max() ?? 18
        let yearWidth = ["0000", "2024", "8888"].map(Self.measureWidth).max() ?? 36
        let monthSlotWidth = chinese
            ? twoDigitWidth
            : (ScrubDateFormat.shortMonths(locale: locale).map(Self.measureWidth).max() ?? 32)
        let m = LocaleMetrics(
            localeId: locale.identifier,
            chinese: chinese,
            lineHeight: ceil(Self.bubbleFont.lineHeight),
            twoDigitWidth: twoDigitWidth,
            yearWidth: yearWidth,
            monthSlotWidth: monthSlotWidth,
            unitYearWidth: Self.measureWidth("年"),
            unitMonthWidth: Self.measureWidth("月"),
            unitDayWidth: Self.measureWidth("日"),
            spaceWidth: Self.measureWidth(" "),
            commaSpaceWidth: Self.measureWidth(", ")
        )
        cachedMetrics = m
        return m
    }

    private static func makeLabel(alignment: NSTextAlignment, text: String? = nil) -> UILabel {
        let l = UILabel()
        l.font = bubbleFont
        l.textColor = DarkroomUIColors.paper
        l.textAlignment = alignment
        l.numberOfLines = 1
        l.text = text
        l.isAccessibilityElement = false
        return l
    }

    private static func measureWidth(_ text: String) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: bubbleFont]).width)
    }

    private static func makeTabularFont() -> UIFont {
        let base = DarkroomUIFonts.notoSC(size: 14, weight: .regular)
        let features: [[UIFontDescriptor.FeatureKey: Int]] = [
            [
                .type: kNumberSpacingType,
                .selector: kMonospacedNumbersSelector,
            ],
        ]
        let desc = base.fontDescriptor.addingAttributes([.featureSettings: features])
        return UIFont(descriptor: desc, size: 14)
    }
}
