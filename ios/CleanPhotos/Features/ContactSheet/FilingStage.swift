import Photos
import QuartzCore
import SwiftUI
import UIKit

/// 拖动照片叠、名签和飞入。位置每帧写在 layer 上，不推动 SwiftUI 重组。
@MainActor
final class FilingStageController: ObservableObject {
    @Published var hoverKey: String?
    @Published var fanKey: String?
    @Published var dwellProgress: Double = 0
    @Published var dragging = false
    @Published var closedFlapId: String?
    @Published var bumpId: String?
    var frames: [String: CGRect] = [:]
    var sheetFrames: [SheetFlightAnchor: CGRect] = [:]
    var rowFrame: CGRect = .zero
    weak var view: FilingStageView?
    var bridge: SheetBridge?
    var strip: EnvelopeStripController?
    var pipeline: ThumbnailPipeline?
    var fileAlbum: ((String) -> Void)?
    var openNew: (() -> Void)?
    var openMore: (() -> Void)?
    var titleFor: (String) -> String = { $0 }
    var landed: ((FilingFlightEvent) -> Void)?
    var finished: ((FilingFlightEvent) -> Void)?
    private var hoverSince: TimeInterval?
    private var lastHover: String?
    private let selection = UISelectionFeedbackGenerator()

    var hasHeldStack: Bool { view?.hasHeldStack == true }

    func detach() {
        view?.teardown()
        fileAlbum = nil
        openNew = nil
        openMore = nil
        titleFor = { $0 }
        landed = nil
        finished = nil
    }

    func pickUp(photos: [PhotoItem], finger: CGPoint, homes: [String: CGRect], total: Int) {
        guard let view, let pipeline else { return }
        dragging = true
        fanKey = nil
        hoverKey = nil
        lastHover = nil
        hoverSince = nil
        dwellProgress = 0
        view.begin(photos: photos, homes: homes, finger: finger, pipeline: pipeline, bridge: bridge, badge: total)
    }

    func drag(_ finger: CGPoint) {
        view?.finger = finger
        updateHover(finger)
        if let key = hoverKey { view?.setTagTitle(titleFor(key)) }
    }

    func drop(_ finger: CGPoint) {
        view?.finger = finger
        let key = hit(finger)
        guard let key else {
            putBack()
            return
        }
        clearDrag()
        switch key {
        case EnvelopeKey.newSleeve:
            view?.hold()
            openNew?()
        case EnvelopeKey.more:
            view?.hold()
            view?.park()
            openMore?()
        default:
            view?.hold()
            fileAlbum?(key)
        }
    }

    func putBack() {
        clearDrag()
        view?.putBack()
    }

    private func clearDrag() {
        dragging = false
        hoverKey = nil
        lastHover = nil
        fanKey = nil
        hoverSince = nil
        dwellProgress = 0
    }

    func startFlight(_ event: FilingFlightEvent, photos: [PhotoItem]) {
        guard let view, let pipeline else {
            landed?(event)
            finished?(event)
            return
        }
        var lastRevealFrame: CGRect?
        view.awaitTarget({ [weak self] in
            guard let self else { return nil }
            if event.destination == .sheet { return sheetFrames[.album(event.albumId)] }
            guard let frame = frames[event.albumId], let strip else { return nil }
            let viewport = strip.viewportInWindow
            if event.destination == .newAlbumForm,
               (frame.minX < viewport.minX - 1 || frame.maxX > viewport.maxX + 1) {
                if lastRevealFrame != frame {
                    lastRevealFrame = frame
                    strip.reveal(frame)
                }
                return nil
            }
            return viewport.intersects(frame) ? frame : nil
        }) { [weak self, weak view] target in
            guard let self, let view else { return }
            let parked = event.destination == .sheet && event.fromDrag ? sheetFrames[.parked] : nil
            view.fly(event: event, photos: photos, target: target, parked: parked, pipeline: pipeline, bridge: bridge) { [weak self] in
                if target != nil && event.destination != .sheet {
                    self?.closedFlapId = event.albumId
                    self?.bumpId = event.albumId
                }
                self?.landed?(event)
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            } done: { [weak self] in
                self?.closedFlapId = nil
                self?.bumpId = nil
                self?.finished?(event)
            }
        }
    }

    func auditHover(photos: [PhotoItem], finger: CGPoint, homes: [String: CGRect], key: String) {
        pickUp(photos: photos, finger: finger, homes: homes, total: photos.count)
        view?.snapLifted(finger: finger)
        hoverKey = key
        lastHover = key
        hoverSince = CACurrentMediaTime() - FilingMotion.envelopeDwell
        let nonAlbum = key == EnvelopeKey.newSleeve || key == EnvelopeKey.more
        dwellProgress = nonAlbum ? 0 : 1
        fanKey = nonAlbum ? nil : key
        view?.setTagTitle(titleFor(key))
        view?.refreshTag()
        dragging = true
    }

    func tickHoverDwell() {
        guard view?.scrolling != true,
              let key = hoverKey,
              key != EnvelopeKey.newSleeve,
              key != EnvelopeKey.more,
              let since = hoverSince else {
            if dwellProgress != 0 { dwellProgress = 0 }
            return
        }
        let progress = min(1, max(0, (CACurrentMediaTime() - since) / FilingMotion.envelopeDwell))
        if abs(progress - dwellProgress) > 0.02 || (progress >= 1 && dwellProgress < 1) {
            dwellProgress = progress
        }
        if progress >= 1 && fanKey != key {
            fanKey = key
        }
    }

    private func updateHover(_ finger: CGPoint) {
        guard view?.scrolling != true else {
            hoverKey = nil
            lastHover = nil
            fanKey = nil
            hoverSince = nil
            dwellProgress = 0
            return
        }
        let key = hit(finger)
        if key != lastHover {
            lastHover = key
            hoverKey = key
            fanKey = nil
            dwellProgress = 0
            hoverSince = key == nil ? nil : CACurrentMediaTime()
            if key != nil { selection.selectionChanged() }
        }
        tickHoverDwell()
    }

    private func hit(_ finger: CGPoint) -> String? {
        FilingDropTarget.hit(finger, frames: frames, viewport: strip?.viewportInWindow ?? .zero)
    }
}

@MainActor
final class FilingStageView: UIView {
    var finger: CGPoint = .zero
    private(set) var scrolling = false
    private var photos: [PhotoItem] = []
    private var homes: [String: CGRect] = [:]
    private var tiles: [UIImageView] = []
    private var tokens: [ThumbnailToken] = []
    private let badge = UILabel()
    private let nameTag = TagView()
    private var link: CADisplayLink?
    private var mode = Mode.idle
    private var modeStart = CACurrentMediaTime()
    private var currentLift: Double = 0
    private var backStartLift: Double = 1
    private var bridge: SheetBridge?
    private var flightEvent: FilingFlightEvent?
    private var flightTarget: CGRect = .zero
    private var flightStartCenter: CGPoint = .zero
    private var flightParkedFrame: CGRect?
    private var targetRequest: (frame: () -> CGRect?, ready: (CGRect?) -> Void)?
    private var onClosed: (() -> Void)?
    private var onDone: (() -> Void)?
    private var closedSent = false
    private let scroller = EdgeScroller()
    private var lastTick = CACurrentMediaTime()
    var nudge: ((CGFloat) -> Bool)?
    var rowFrame: () -> CGRect = { .zero }
    var envelopeFrames: () -> [String: CGRect] = { [:] }
    var hoverKey: () -> String? = { nil }
    var titleFor: (String) -> String = { $0 }
    var tickHover: (() -> Void)?

    private enum Mode { case idle, lift, drag, held, back, waiting, flight }

    var hasHeldStack: Bool { mode == .held }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        badge.backgroundColor = DarkroomUIColors.paper
        badge.textColor = DarkroomUIColors.room
        badge.font = DarkroomUIFonts.plexMono(size: 11, weight: .medium)
        badge.textAlignment = .center
        badge.layer.cornerRadius = 10
        badge.layer.zPosition = 100
        badge.clipsToBounds = true
        badge.isHidden = true
        addSubview(badge)
        nameTag.isHidden = true
        nameTag.layer.zPosition = 101
        addSubview(nameTag)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func begin(photos: [PhotoItem], homes: [String: CGRect], finger: CGPoint, pipeline: ThumbnailPipeline, bridge: SheetBridge?, badge badgeCount: Int) {
        if mode == .back { finishBack() }
        clearTiles()
        self.photos = photos
        self.homes = homes
        self.finger = finger
        self.bridge = bridge
        for id in photos.map(\.id) { bridge?.grid?.setSlotAlpha(0, id: id) }
        makeTiles(photos, pipeline: pipeline, side: 160)
        badge.text = "\(badgeCount)"
        badge.isHidden = badgeCount < 2
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        currentLift = reduceMotion ? 1 : 0
        mode = reduceMotion ? .drag : .lift
        modeStart = CACurrentMediaTime()
        lastTick = modeStart
        layout(lift: currentLift, returning: false)
        startLink()
    }

    func snapLifted(finger: CGPoint) {
        self.finger = finger
        currentLift = 1
        mode = .drag
        layout(lift: 1, returning: false)
    }

    func hold() {
        currentLift = 1
        layout(lift: 1, returning: false)
        mode = .held
        nameTag.isHidden = true
        link?.invalidate()
        link = nil
    }

    func park() { isHidden = true }

    func awaitTarget(_ frame: @escaping () -> CGRect?, ready: @escaping (CGRect?) -> Void) {
        if mode == .back { finishBack() }
        targetRequest = (frame, ready)
        mode = .waiting
        modeStart = CACurrentMediaTime()
        startLink()
    }

    func refreshTag() {
        placeTag()
    }

    func putBack() {
        guard mode == .lift || mode == .drag || mode == .held else { return }
        for photo in photos {
            if let frame = bridge?.grid?.photoFrameInWindow(photo.id) {
                homes[photo.id] = frame
            }
        }
        backStartLift = max(0.01, currentLift)
        isHidden = false
        mode = .back
        modeStart = CACurrentMediaTime()
        if UIAccessibility.isReduceMotionEnabled {
            finishBack()
        } else {
            startLink()
        }
    }

    func fly(event: FilingFlightEvent, photos: [PhotoItem], target: CGRect?, parked: CGRect?, pipeline: ThumbnailPipeline, bridge: SheetBridge?, closed: @escaping () -> Void, done: @escaping () -> Void) {
        let existingCenter = tiles.first?.center
        if self.photos.map(\.id) != photos.map(\.id) || tiles.isEmpty {
            let filed = Set(event.photoIds)
            for photo in self.photos where !filed.contains(photo.id) {
                self.bridge?.grid?.setSlotAlpha(1, id: photo.id)
            }
            clearTiles()
            self.photos = photos
            self.bridge = bridge
            homes = [:]
            for photo in photos {
                if let frame = bridge?.grid?.photoFrameInWindow(photo.id) { homes[photo.id] = frame }
            }
            for id in photos.map(\.id) { bridge?.grid?.setSlotAlpha(0, id: id) }
            if target != nil && !UIAccessibility.isReduceMotionEnabled {
                makeTiles(photos, pipeline: pipeline, side: 160)
            }
        }
        flightEvent = event
        onClosed = closed
        onDone = done
        guard let target, !UIAccessibility.isReduceMotionEnabled else {
            closed()
            finishFlight()
            return
        }
        isHidden = false
        flightTarget = local(target)
        flightParkedFrame = parked.map { local($0) }
        let rowLocal = local(rowFrame())
        let restingY = rowLocal.height > 1 ? max(120, rowLocal.minY - FilingMotion.stackLift * 2.4) : max(120, bounds.midY)
        let fallbackCenter = CGPoint(x: bounds.midX, y: restingY)
        flightStartCenter = event.fromDrag ? (existingCenter ?? fallbackCenter) : fallbackCenter
        nameTag.isHidden = true
        if event.fromDrag {
            let stack = flightStackFrame()
            for (index, tile) in tiles.enumerated() {
                place(tile, from: stack, to: stack, progress: 1, index: index, tiltProgress: 1)
            }
        } else {
            badge.text = "\(photos.count)"
            badge.isHidden = photos.count < 2
        }
        closedSent = false
        mode = .flight
        modeStart = CACurrentMediaTime()
        startLink()
    }

    private func startLink() {
        guard link == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func tick() {
        let now = CACurrentMediaTime()
        let dt = min(0.05, now - lastTick)
        lastTick = now
        let elapsed = now - modeStart
        switch mode {
        case .idle, .held:
            break
        case .lift:
            let t = min(1, elapsed / FilingMotion.pickUp)
            let lift = CubicBezier.decelerate(t)
            currentLift = lift
            layout(lift: lift, returning: false)
            if t >= 1 { mode = .drag }
        case .drag:
            currentLift = 1
            layout(lift: 1, returning: false)
            stepEdge(dt)
            tickHover?()
            placeTag()
        case .back:
            let t = min(1, elapsed / FilingMotion.putBack)
            let lift = backStartLift * (1 - CubicBezier.standard(t))
            currentLift = lift
            layout(lift: lift, returning: true)
            if t >= 1 { finishBack() }
        case .waiting:
            guard let request = targetRequest else { return }
            let frame = request.frame()
            // 等目标完成布局。相册行若已离开视口，直接交接成功结果。
            if frame != nil || elapsed >= DarkroomMotion.long {
                targetRequest = nil
                request.ready(frame)
            }
        case .flight:
            layoutFlight(elapsed)
        }
    }

    private func stepEdge(_ dt: Double) {
        let row = rowFrame()
        guard row.width > 1 else { return }
        let band = row.insetBy(dx: 0, dy: -FilingMotion.edgeBand)
        let inside = finger.y >= band.minY && finger.y <= band.maxY
        let depth = inside ? EdgeScroll.depth(pos: finger.x, start: row.minX, end: row.maxX, zone: FilingMotion.edgeZone) : 0
        let dx = scroller.step(depth: depth, dtMs: dt * 1000)
        scrolling = abs(dx) > 0.2
        if scrolling, nudge?(CGFloat(dx)) == true { scroller.hitEnd() }
        if !scrolling && abs(scroller.velocity) < 1 { scrolling = false }
    }

    private func layout(lift: Double, returning: Bool) {
        // 每帧直接写 layer。不关掉隐式动画的话，transform / 白边会各自再补 0.25s，落回时矩形白边会扭成笔圈。
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let count = min(3, tiles.count)
        for (index, tile) in tiles.enumerated() {
            let progress = FilingLiftRules.liftProgress(lift: lift, index: index, duration: returning ? FilingMotion.putBack : FilingMotion.pickUp)
            let rawHome = homes[photos[index].id].map(local)
            let hasHome = rawHome != nil
            let stack = stackFrame(index: index, count: count)
            let inStack = index < 3
            let end = inStack ? stack : stack.offsetBy(dx: 0, dy: 18)
            let home = rawHome ?? end
            let rect = lerp(home, end, CGFloat(progress))
            tile.bounds.size = rect.size
            tile.center = CGPoint(x: rect.midX, y: rect.midY)
            let pop = 1 + FilingMotion.liftPop * sin(.pi * CGFloat(progress))
            let angle = inStack ? FilingMotion.stackRotations[index % 3] * CGFloat(progress) : 0
            var transform = CATransform3DIdentity
            transform.m34 = -1 / (FilingMotion.cameraDistance * 40)
            transform = CATransform3DScale(transform, pop, pop, 1)
            transform = CATransform3DRotate(transform, FilingMotion.stackTilt * .pi / 180 * CGFloat(inStack ? progress : 0), 1, 0, 0)
            transform = CATransform3DRotate(transform, angle * .pi / 180, 0, 0, 1)
            tile.layer.transform = transform
            // 放回最后一段必须与底层原图交叉淡出，否则白色矩形边框会一直盖到 finishBack() 瞬间消失。
            tile.alpha = CGFloat(FilingLiftRules.tileAlphaFor(inStack: inStack, hasHome: hasHome, returning: returning, t: progress))
            tile.layer.borderWidth = 2 * CGFloat(FilingLiftRules.printBorderAlpha(returning: returning, progress: progress))
            let slot = FilingLiftRules.slotAlphaFor(returning: returning, t: progress)
            if returning { bridge?.grid?.setSlotAlpha(slot, id: photos[index].id) }
            tile.layer.shadowOpacity = Float(0.35 * progress)
            tile.layer.shadowRadius = 4 + FilingMotion.liftShadow * CGFloat(progress)
        }
        if count > 0 {
            let stack = stackFrame(index: 0, count: count)
            badge.bounds = CGRect(x: 0, y: 0, width: 22, height: 20)
            badge.center = CGPoint(x: stack.maxX, y: stack.minY)
            badge.alpha = CGFloat(lift)
        }
        placeTag()
        CATransaction.commit()
    }

    private func layoutFlight(_ elapsed: TimeInterval) {
        let intoSheet = flightEvent?.destination == .sheet
        let gather = flightEvent?.fromDrag == true ? 0 : FilingMotion.gather
        let hold = FilingMotion.stackHold
        let insert = DarkroomMotion.medium
        let close = DarkroomMotion.short
        let wait = FilingMotion.flapReopenDelay
        let sheetDelay = intoSheet ? FilingMotion.sheetCloseDelay : 0
        var t = elapsed
        let target = flightTarget
        if t < gather {
            let p = CubicBezier.decelerate(t / max(gather, 0.001))
            for (index, tile) in tiles.enumerated() {
                let home = homes[photos[index].id].map(local) ?? tile.frame
                let stack = flightStackFrame()
                place(tile, from: home, to: index < 3 ? stack : stack.offsetBy(dx: 0, dy: 16), progress: CGFloat(p), index: index, tiltProgress: CGFloat(p))
            }
            if tiles.count > 1 {
                let stack = flightStackFrame()
                badge.bounds = CGRect(x: 0, y: 0, width: 22, height: 20)
                badge.center = CGPoint(x: stack.maxX, y: stack.minY)
                badge.alpha = CGFloat(p)
            }
            return
        }
        t -= gather
        if t < hold { return }
        t -= hold
        if t < insert {
            let p = CubicBezier.accelerate(t / insert)
            let mouthTop = target.minY + 24
            let land: CGRect = intoSheet
                ? CGRect(x: target.midX - 18, y: target.minY + 17 - 18, width: 36, height: 36)
                : CGRect(x: target.midX - 16, y: mouthTop - 2, width: 32, height: 24)
            badge.alpha = max(0, 1 - CGFloat(p) / 0.3)
            for (index, tile) in tiles.prefix(3).enumerated() {
                let stack = flightStackFrame()
                place(tile, from: stack, to: land, progress: CGFloat(p), index: index, tiltProgress: CGFloat(1 - p))
                tile.layer.mask = intoSheet ? nil : mouthMask(on: tile, mouthY: mouthTop)
            }
            return
        }
        t -= insert
        if !closedSent {
            closedSent = true
            badge.isHidden = true
            if !intoSheet { tiles.forEach { $0.alpha = 0 } }
            onClosed?()
        }
        if intoSheet {
            let fade = min(1, t / max(FilingMotion.sheetLandFade, 0.001))
            let a = CGFloat(1 - fade)
            for tile in tiles.prefix(3) { tile.alpha = a }
        }
        if t < close + wait + sheetDelay { return }
        finishFlight()
    }

    private func flightStackFrame() -> CGRect {
        flightParkedFrame ?? stackFrame(index: 0, count: min(3, tiles.count), center: flightStartCenter)
    }

    private func place(_ tile: UIImageView, from: CGRect, to: CGRect, progress: CGFloat, index: Int, tiltProgress: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let rect = lerp(from, to, progress)
        tile.bounds.size = CGSize(width: max(8, rect.width), height: max(8, rect.height))
        tile.center = CGPoint(x: rect.midX, y: rect.midY)
        let angle = FilingMotion.stackRotations[index % 3] * tiltProgress
        var transform = CATransform3DIdentity
        transform.m34 = -1 / (FilingMotion.cameraDistance * 40)
        transform = CATransform3DRotate(transform, FilingMotion.stackTilt * .pi / 180 * tiltProgress, 1, 0, 0)
        transform = CATransform3DRotate(transform, angle * .pi / 180, 0, 0, 1)
        tile.layer.transform = transform
        tile.alpha = index < 3 ? 1 : 0
    }

    private func mouthMask(on tile: UIImageView, mouthY: CGFloat) -> CALayer {
        let mask = CALayer()
        mask.backgroundColor = UIColor.white.cgColor
        let maxLocalY = tile.convert(CGPoint(x: 0, y: mouthY), from: self).y
        mask.frame = CGRect(x: 0, y: 0, width: tile.bounds.width, height: max(0, maxLocalY))
        return mask
    }

    private func stackFrame(index: Int, count: Int, center: CGPoint? = nil) -> CGRect {
        let home = homes[photos.first?.id ?? ""].map(local) ?? CGRect(x: 0, y: 0, width: 120, height: 90)
        let width = home.width * FilingMotion.stackScale
        let height = home.height * FilingMotion.stackScale
        let at = localPoint(finger)
        let center = center ?? CGPoint(x: at.x, y: at.y - FilingMotion.stackLift)
        return CGRect(x: center.x - width / 2, y: center.y - height / 2, width: width, height: height)
    }

    private func placeTag() {
        guard mode == .drag || mode == .lift, let key = hoverKey(), let frame = envelopeFrames()[key] else {
            nameTag.isHidden = true
            return
        }
        nameTag.isHidden = false
        nameTag.setTitle(titleFor(key))
        let width = nameTag.fittedWidth
        let box = local(frame)
        let at = localPoint(finger)
        let home = homes[photos.first?.id ?? ""].map(local) ?? CGRect(x: 0, y: 0, width: 120, height: 90)
        let halfH = TagPlacement.stackHalfHeight(
            frameW: Double(home.width),
            frameH: Double(home.height),
            scale: Double(FilingMotion.stackScale),
            maxRotationDeg: 12,
            badgeHalf: 10
        )
        let gap = TagPlacement.fingerGap(lift: FilingMotion.stackLift, stackHalfHeight: halfH, gap: FilingMotion.tagStackGap)
        let bottom = TagPlacement.bottom(fingerY: at.y, envelopeTop: box.minY, fingerGap: gap, fanClear: FilingMotion.tagFanClear)
        let left = TagPlacement.left(centerX: box.midX, width: width, screenWidth: bounds.width, margin: FilingMotion.tagMargin)
        nameTag.frame = CGRect(x: left, y: bottom - FilingMotion.tagHeight - FilingMotion.tagTongueHeight, width: width, height: FilingMotion.tagHeight + FilingMotion.tagTongueHeight)
    }

    func setTagTitle(_ title: String) { nameTag.titleFallback = title }

    private func finishBack() {
        teardown()
    }

    private func finishFlight() {
        let done = onDone
        let filed = Set(flightEvent?.photoIds ?? [])
        teardown(keepingHidden: filed)
        done?()
    }

    func teardown(keepingHidden: Set<String> = []) {
        for photo in photos where !keepingHidden.contains(photo.id) {
            bridge?.grid?.setSlotAlpha(1, id: photo.id)
        }
        link?.invalidate()
        link = nil
        mode = .idle
        currentLift = 0
        backStartLift = 1
        isHidden = false
        scrolling = false
        targetRequest = nil
        flightEvent = nil
        onClosed = nil
        onDone = nil
        clearTiles()
        photos = []
        badge.isHidden = true
        nameTag.isHidden = true
    }

    private func clearTiles() {
        tokens.forEach { $0.cancel() }
        tokens.removeAll()
        tiles.forEach { $0.removeFromSuperview() }
        tiles.removeAll()
    }

    private func makeTiles(_ photos: [PhotoItem], pipeline: ThumbnailPipeline, side: CGFloat) {
        let items = Array(photos.prefix(12))
        for (index, photo) in items.enumerated() {
            let tile = UIImageView()
            tile.contentMode = .scaleAspectFill
            tile.clipsToBounds = true
            tile.layer.borderWidth = 2
            tile.layer.borderColor = DarkroomUIColors.printBorder.cgColor
            // 位置由显示链接每帧写。留着默认 action，每一帧都会再开一段 0.25s 隐式动画。
            tile.layer.actions = [
                "transform": NSNull(), "opacity": NSNull(), "bounds": NSNull(), "position": NSNull(),
                "shadowOpacity": NSNull(), "shadowRadius": NSNull(), "borderWidth": NSNull(), "borderColor": NSNull(),
            ]
            tile.layer.shadowColor = UIColor.black.cgColor
            tile.layer.shadowOffset = CGSize(width: 0, height: 8)
            tile.layer.zPosition = CGFloat(items.count - index)
            addSubview(tile)
            tiles.append(tile)
            if let cached = pipeline.cached(id: photo.id, side: side, style: .normal) { tile.image = cached }
            let token = pipeline.request(asset: photo.asset, side: side, style: .normal) { [weak tile] image, _ in
                tile?.image = image
            }
            tokens.append(token)
        }
        bringSubviewToFront(badge)
        bringSubviewToFront(nameTag)
    }

    private func localPoint(_ window: CGPoint) -> CGPoint {
        window == .zero ? window : convert(window, from: nil)
    }

    private func local(_ window: CGRect) -> CGRect {
        window == .zero ? window : convert(window, from: nil)
    }

    private func lerp(_ a: CGRect, _ b: CGRect, _ t: CGFloat) -> CGRect {
        CGRect(
            x: a.minX + (b.minX - a.minX) * t,
            y: a.minY + (b.minY - a.minY) * t,
            width: a.width + (b.width - a.width) * t,
            height: a.height + (b.height - a.height) * t
        )
    }
}

private final class TagView: UIView {
    var titleFallback = ""
    private let label = UILabel()
    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        label.font = DarkroomUIFonts.notoSC(size: 13, weight: .semibold)
        label.textColor = DarkroomUIColors.labelInk
        label.textAlignment = .center
        label.lineBreakMode = .byTruncatingTail
        addSubview(label)
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.5
        layer.shadowRadius = 10
        layer.shadowOffset = CGSize(width: 0, height: 8)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
    func setTitle(_ title: String) {
        label.text = title.isEmpty ? titleFallback : title
        setNeedsDisplay()
    }
    var fittedWidth: CGFloat {
        let text = (label.text ?? "") as NSString
        let w = text.size(withAttributes: [.font: label.font as Any]).width + 24
        return min(FilingMotion.tagMaxWidth, max(FilingMotion.tagMinWidth, ceil(w)))
    }
    override func layoutSubviews() {
        let tongue = FilingMotion.tagTongueHeight
        label.frame = CGRect(x: 8, y: 0, width: bounds.width - 16, height: bounds.height - tongue)
    }
    override func draw(_ rect: CGRect) {
        let tongue = FilingMotion.tagTongueHeight
        let body = CGRect(x: 0, y: 0, width: rect.width, height: rect.height - tongue)
        let path = UIBezierPath(roundedRect: body, cornerRadius: 4)
        path.move(to: CGPoint(x: rect.midX - FilingMotion.tagTongueWidth / 2, y: body.maxY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.midX + FilingMotion.tagTongueWidth / 2, y: body.maxY))
        path.close()
        DarkroomUIColors.label.setFill()
        path.fill()
    }
}
