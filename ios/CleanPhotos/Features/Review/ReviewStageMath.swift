import SwiftUI
import UIKit
import Photos
import CoreImage
import Observation

/// 清理页手势与离场的纯计算：数值全部对齐 Android `ReviewGestureMath` / `ExitPath` / `GestureTokens`。
enum ReviewTokens {
    static let verticalThreshold: CGFloat = 120
    static let verticalFling: CGFloat = 1000
    static let minFlingDistance: CGFloat = 24
    static let horizontalFraction: CGFloat = 0.12
    static let horizontalMin: CGFloat = 48
    static let horizontalMax: CGFloat = 96
    static let horizontalFling: CGFloat = 600
    static let effectCap: CGFloat = 170
    static let directionRatio: CGFloat = 1.2
    static let touchSlop: CGFloat = 8
    static let dragMinScale: CGFloat = 0.9
    static let dragMinSaturation: CGFloat = 0.35
    static let dragMinBrightness: CGFloat = 0.55
    static let pageEnterBrightness: CGFloat = 0.7
    static let liftCorner: CGFloat = 32
    static let upGlowPre: CGFloat = 0.38
    static let downVignettePre: CGFloat = 0.5
    static let popOvershoot: CGFloat = 1.14
    static let exitDuration: Double = 0.250
    static let releaseCueFade: Double = 0.266
    static let riseFraction: Double = 0.28
    static let exitEndScale: CGFloat = 0.05
    static let trashEndBrightness: CGFloat = 0.14
    static let entryScaleFrom: CGFloat = 0.94
    static let entryBrightnessFrom: CGFloat = 0.6
    static let entryTween: Double = 0.264
    static let undoFlight: Double = 0.450
    /// 两层琥珀余影（旧版上滑收藏对照路径 -cpLegacy 用）：延迟比例 / 透明度（50 / 100ms of 250ms）。
    static let afterimages: [(Double, Double)] = [(0.2, 0.4), (0.4, 0.18)]
    /// 收进「收藏」时的两层琥珀余影：延迟比例 / 透明度（30 / 60ms of 250ms）。
    /// 延迟拉长或透明度再高，余影就和主体拉开成「旁边又一张照片」，看不出是同一条路径上的拖影。
    static let dockTrails: [(Double, Double)] = [(0.12, 0.3), (0.24, 0.12)]
}

/// CSS / Compose 同款 cubic-bezier。
struct CubicBezier {
    let x1, y1, x2, y2: Double
    init(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) { self.x1 = x1; self.y1 = y1; self.x2 = x2; self.y2 = y2 }
    private func bez(_ t: Double, _ a: Double, _ b: Double) -> Double {
        let u = 1 - t
        return 3 * u * u * t * a + 3 * u * t * t * b + t * t * t
    }
    func callAsFunction(_ x: Double) -> Double {
        let x = min(max(x, 0), 1)
        if x == 0 || x == 1 { return x }
        var lo = 0.0, hi = 1.0, t = x
        for _ in 0..<24 {
            let v = bez(t, x1, x2)
            if abs(v - x) < 1e-5 { break }
            if v < x { lo = t } else { hi = t }
            t = (lo + hi) / 2
        }
        return bez(t, y1, y2)
    }
    static let standard = CubicBezier(0.2, 0, 0, 1)
    static let decelerate = CubicBezier(0.05, 0.7, 0.1, 1)
    static let accelerate = CubicBezier(0.3, 0, 0.8, 0.15)
    static let develop = CubicBezier(0.45, 0, 0.2, 1)
}

/// mass = 1 的弹簧从 0 到 1（初速 0）在 t 秒时的值（Android SpringToken.valueAt 解析解）。
struct SpringToken {
    let damping: Double
    let stiffness: Double
    func value(at t: Double) -> Double {
        if t <= 0 { return 0 }
        let w = stiffness.squareRoot()
        if damping < 1 {
            let wd = w * (1 - damping * damping).squareRoot()
            return 1 - exp(-damping * w * t) * (cos(wd * t) + damping * w / wd * sin(wd * t))
        }
        return 1 - (1 + w * t) * exp(-w * t)
    }
    /// SwiftUI 动画（带松手速度，速度为「每秒走完全程的比例」）。
    func animation(initialVelocity: Double = 0) -> Animation {
        .interpolatingSpring(mass: 1, stiffness: stiffness, damping: 2 * damping * stiffness.squareRoot(), initialVelocity: initialVelocity)
    }
    static let snappy = SpringToken(damping: 1.0, stiffness: 1500)
    static let settle = SpringToken(damping: 0.75, stiffness: 400)
    static let bouncy = SpringToken(damping: 0.5, stiffness: 400)
    /// 舒缓 0.85 / 200：小结、对话框。
    static let gentle = SpringToken(damping: 0.85, stiffness: 200)
}

enum ReviewMath {
    static func effectFraction(_ dy: CGFloat) -> CGFloat { min(1, abs(dy) / ReviewTokens.effectCap) }
    static func dragScale(_ dy: CGFloat) -> CGFloat { 1 - (1 - ReviewTokens.dragMinScale) * effectFraction(dy) }
    static func dragSaturation(_ dy: CGFloat) -> CGFloat { dy >= 0 ? 1 : 1 - (1 - ReviewTokens.dragMinSaturation) * effectFraction(dy) }
    static func dragBrightness(_ dy: CGFloat) -> CGFloat { dy >= 0 ? 1 : 1 - (1 - ReviewTokens.dragMinBrightness) * effectFraction(dy) }
    static func cueProgress(_ dy: CGFloat) -> CGFloat { min(1, abs(dy) / ReviewTokens.verticalThreshold) }
    static func enteringBrightness(_ dx: CGFloat, width: CGFloat) -> CGFloat {
        let f = min(1, abs(dx) / max(1, width))
        return ReviewTokens.pageEnterBrightness + (1 - ReviewTokens.pageEnterBrightness) * f
    }
    static func horizontalThreshold(width: CGFloat) -> CGFloat {
        min(max(width * ReviewTokens.horizontalFraction, ReviewTokens.horizontalMin), ReviewTokens.horizontalMax)
    }
    /// 会话首尾越界阻尼 offset = L·(1 − 1/(d·0.55/L + 1))，L = 屏宽 × 0.3。
    static func edgeResistance(_ d: CGFloat, length: CGFloat) -> CGFloat {
        let s: CGFloat = d < 0 ? -1 : 1
        let a = abs(d)
        return s * length * (1 - 1 / (a * 0.55 / length + 1))
    }
    enum VerticalRelease {
        case up, down, none

        var action: ReviewFilingGesture.Action? {
            switch self {
            case .up: return .trash
            case .down: return .file
            case .none: return nil
            }
        }
    }
    static func verticalRelease(dy: CGFloat, vy: CGFloat, dockUnlocked: Bool = false) -> VerticalRelease {
        let byDockSelect = dockUnlocked && dy > 0
        let byDistance = abs(dy) > ReviewTokens.verticalThreshold || byDockSelect
        let byFling = abs(dy) >= ReviewTokens.minFlingDistance && abs(vy) > ReviewTokens.verticalFling && (vy * dy > 0)
        if !byDistance && !byFling { return .none }
        if byDistance && vy != 0 && (vy * dy < 0) && abs(vy) > ReviewTokens.verticalFling { return .none }
        switch ReviewFilingGesture.action(dy: dy) {
        case .trash: return .up
        case .file: return .down
        case nil: return .none
        }
    }
    /// -1 = 下一张（左滑），1 = 上一张（右滑），0 = 回位。
    static func horizontalRelease(dx: CGFloat, vx: CGFloat, width: CGFloat) -> Int {
        if dx == 0 { return 0 }
        let sameDir = vx == 0 || (vx * dx > 0)
        let byFling = abs(vx) > ReviewTokens.horizontalFling && (vx * dx > 0)
        let byDistance = abs(dx) > horizontalThreshold(width: width) && (sameDir || abs(vx) <= ReviewTokens.horizontalFling)
        return (byFling || byDistance) ? (dx < 0 ? -1 : 1) : 0
    }
    static func fitSize(pixelWidth: Int, pixelHeight: Int, in box: CGSize) -> CGSize {
        guard pixelWidth > 0, pixelHeight > 0 else { return box }
        let s = min(box.width / CGFloat(pixelWidth), box.height / CGFloat(pixelHeight))
        return CGSize(width: CGFloat(pixelWidth) * s, height: CGFloat(pixelHeight) * s)
    }
    static func isLetterboxed(_ fit: CGSize, in box: CGSize) -> Bool {
        fit.width < box.width - 1 || fit.height < box.height - 1
    }
}

enum ExitKind { case up, down }

/// 离场层：独立播放 250ms，不持有输入（当前页立刻换成下一张）。
struct ExitFlight: Identifiable {
    let id = UUID()
    let page: ReviewPage
    let kind: ExitKind
    let startY: CGFloat
    let startScale: CGFloat
    let startSaturation: CGFloat
    let startBrightness: CGFloat
    let rise: CGFloat
    let target: CGPoint
    let start: Date

    struct Pose { var x: CGFloat; var y: CGFloat; var scale: CGFloat; var saturation: CGFloat; var brightness: CGFloat; var alpha: CGFloat }

    func progress(_ now: Date) -> Double { min(1, max(0, now.timeIntervalSince(start) / ReviewTokens.exitDuration)) }
    /// 不截断到 1（余影比主体晚，走到 1 + 延迟）。
    func rawProgress(_ now: Date) -> Double { max(0, now.timeIntervalSince(start) / ReviewTokens.exitDuration) }

    /// 只有上滑移入垃圾桶走这条：直接向目标收拢，同时去色压暗。下滑收进底片袋走 `ReviewDockFlightPath`。
    func pose(_ p: Double) -> Pose {
        let p = min(max(p, 0), 1)
        let fade: CGFloat = p < 0.8 ? 1 : CGFloat(1 - (p - 0.8) / 0.2)
        let q = CGFloat(CubicBezier.accelerate(p))
        return Pose(
            x: target.x * q,
            y: startY + (target.y - startY) * q,
            scale: startScale + (ReviewTokens.exitEndScale - startScale) * q,
            saturation: startSaturation * (1 - q),
            brightness: startBrightness + (ReviewTokens.trashEndBrightness - startBrightness) * q,
            alpha: fade
        )
    }
}

/// 下一张出场：0.94 → 1（settle 弹簧），亮度 0.6 → 1（264ms 显影曲线）。撤回时从去处减速飞回。
struct EntryAnim {
    let pageId: String
    let start: Date
    /// 撤回飞回的起点（整页中心相对屏幕中心）；nil = 普通「下一张升起」。
    var undoFrom: CGPoint? = nil
    var undoKind: ExitKind? = nil
    /// 撤回飞回的起始缩放：移入垃圾桶从顶部那个小点（0.05）回来；收进底片袋从袋口那张小相纸的大小回来。
    var undoScale: CGFloat = ReviewTokens.exitEndScale

    func scale(_ now: Date) -> CGFloat {
        let t = now.timeIntervalSince(start)
        if undoFrom != nil {
            let q = CGFloat(CubicBezier.decelerate(t / ReviewTokens.undoFlight))
            return undoScale + (1 - undoScale) * q
        }
        return ReviewTokens.entryScaleFrom + (1 - ReviewTokens.entryScaleFrom) * CGFloat(SpringToken.settle.value(at: t))
    }
    func brightness(_ now: Date) -> CGFloat {
        let t = now.timeIntervalSince(start)
        if let k = undoKind {
            let develop = CGFloat(min(1, max(0, (t / ReviewTokens.undoFlight - 0.5) / 0.5)))
            let b0: CGFloat = k == .up ? ReviewTokens.trashEndBrightness : ReviewTokens.entryBrightnessFrom
            return b0 + (1 - b0) * develop
        }
        let q = CGFloat(CubicBezier.develop(t / ReviewTokens.entryTween))
        return ReviewTokens.entryBrightnessFrom + (1 - ReviewTokens.entryBrightnessFrom) * q
    }
    func saturation(_ now: Date) -> CGFloat {
        guard undoKind == .up else { return 1 }
        let t = now.timeIntervalSince(start)
        return CGFloat(min(1, max(0, (t / ReviewTokens.undoFlight - 0.5) / 0.5)))
    }
    func offset(_ now: Date) -> CGPoint {
        guard let from = undoFrom else { return .zero }
        let q = CGFloat(CubicBezier.decelerate(now.timeIntervalSince(start) / ReviewTokens.undoFlight))
        return CGPoint(x: from.x * (1 - q), y: from.y * (1 - q))
    }
    /// 从底片袋撤回时照片先只露出相纸本身，后半段（和重新显影同步）才把环境光铺回整页；nil = 不裁。
    func reveal(_ now: Date) -> CGFloat? {
        guard undoFrom != nil, undoKind == .down else { return nil }
        let t = now.timeIntervalSince(start)
        return CGFloat(min(1, max(0, (t / ReviewTokens.undoFlight - 0.5) / 0.5)))
    }
    func alpha(_ now: Date) -> CGFloat {
        guard undoFrom != nil else { return 1 }
        return CGFloat(min(1, now.timeIntervalSince(start) / ReviewTokens.undoFlight / 0.15))
    }
    var duration: Double { undoFrom != nil ? ReviewTokens.undoFlight : 0.6 }
}

/// 当前 / 前后几张的大图缓存，按照片 id 取（不按「当前页」取，避免换页时显示上一张的图）。
@MainActor
final class ReviewImageStore: ObservableObject {
    struct Visual {
        let image: UIImage
        /// 环境光和第一版照片一起发布。替换大图时继续用这张环境光，避免背景跳变。
        let glow: UIImage?
    }

    @Published private var visuals: [String: Visual] = [:]
    /// 后台预先生成的单通道灰度位图，下滑去色时直接叠透明灰度层，零 CAFilter 离屏 pass。
    @Published private(set) var grays: [String: UIImage] = [:]
    /// 放大超过 1× 才解码的清楚图，按放大到上限时照片在屏幕上的大小解（见 `ZoomDecode`）。缩回 1× 不丢。
    @Published private(set) var zoomed: [String: UIImage] = [:]
    private var tokens: [String: ThumbnailToken] = [:]
    private var zoomTokens: [String: ThumbnailToken] = [:]
    private var legacyRequests: [String: PHImageRequestID] = [:]
    private var finalGrayScheduled: Set<String> = []
    private var deferredGray: Set<String> = []
    private var receivedFinal: Set<String> = []
    private var awaitingGlow: [String: (image: UIImage, degraded: Bool)] = [:]
    private var revs: [String: Int] = [:]
    nonisolated private static let glowQueue: OperationQueue = {
        let q = OperationQueue()
        q.name = "review.glow"
        q.maxConcurrentOperationCount = 1
        q.qualityOfService = .utility
        return q
    }()
    /// 调试 / 像素对比：-cpLiveGlow YES 退回实时模糊
    nonisolated static let liveGlow = UserDefaults.standard.bool(forKey: "cpLiveGlow") || PerfLegacy.on

    func visual(_ id: String) -> Visual? { visuals[id] }
    func image(_ id: String) -> UIImage? { visuals[id]?.image }
    func glow(_ id: String) -> UIImage? { visuals[id]?.glow }
    func gray(_ id: String) -> UIImage? { grays[id] }
    func zoomImage(_ id: String) -> UIImage? { zoomed[id] }
    /// 页内容的版本号：图 / 环境光 / 高清图任一更新都 +1（页视图按它判断要不要重画）。
    func rev(_ id: String) -> Int { revs[id, default: 0] }

    /// 共享元素展开时先垫上网格缩略图（Android placeholderMemoryCacheKey），大图到了再替换，过程中没有空白帧。
    func seed(_ id: String, _ visual: Visual) {
        guard visuals[id] == nil else { return }
        visuals[id] = visual
        revs[id, default: 0] += 1
    }

    /// 展开期间只请求当前页。没有网格小图时，第一版图和环境光也必须同时就绪。
    func ensurePriority(_ item: PhotoItem, library: PhotoLibraryService, page: CGSize, box: CGSize) {
        guard !PerfLegacy.on else { return }
        guard tokens[item.id] == nil else { return }
        deferredGray.insert(item.id)
        request(item, library: library, page: page, box: box, priority: true)
    }

    private func request(_ item: PhotoItem, library: PhotoLibraryService, page: CGSize, box: CGSize, priority: Bool) {
        let id = item.id
        guard tokens[id] == nil else { return }
        let scale = UIScreen.main.scale
        let fit = ReviewMath.fitSize(pixelWidth: item.asset.pixelWidth, pixelHeight: item.asset.pixelHeight, in: box)
        let letterboxed = ReviewMath.isLetterboxed(fit, in: box)
        let px = CGSize(width: (fit.width * scale).rounded(.up), height: (fit.height * scale).rounded(.up))
        let tok = library.thumbnails.requestFitImage(
            asset: item.asset,
            maxSidePoints: max(fit.width, fit.height),
            fitPixels: px,
            priority: priority ? .veryHigh : .normal
        ) { [weak self] shown, degraded in
            guard let self, let token = self.tokens[id] else { return }
            if let waiting = self.awaitingGlow[id] {
                if waiting.degraded { self.awaitingGlow[id] = (shown, degraded) }
                return
            }
            if letterboxed, !Self.liveGlow, self.visuals[id] == nil {
                self.awaitingGlow[id] = (shown, degraded)
                let op = BlockOperation { [weak self] in
                    guard !token.isCancelled else { return }
                    let glow = Self.makeGlow(shown, page: page)
                    DispatchQueue.main.async {
                        guard let self, self.tokens[id] === token, !token.isCancelled,
                              let ready = self.awaitingGlow.removeValue(forKey: id) else { return }
                        self.deliver(ready.image, glow: glow, id: id, degraded: ready.degraded, priority: priority, token: token)
                    }
                }
                // 用最先可用的图渲染一次环境光。等待时若大图到了，直接与这张环境光一起上屏。
                op.queuePriority = priority ? .veryHigh : .high
                token.attachOperation(op)
                Self.glowQueue.addOperation(op)
            } else {
                self.deliver(shown, glow: nil, id: id, degraded: degraded, priority: priority, token: token)
            }
        }
        tokens[id] = tok
    }

    private func deliver(_ shown: UIImage, glow: UIImage?, id: String, degraded: Bool, priority: Bool, token: ThumbnailToken) {
        guard !token.isCancelled, tokens[id] === token else { return }
        // 首版模糊可能还在队列里，最终图已经回调。禁止晚到的低清结果覆盖已交付的最终图。
        if degraded && receivedFinal.contains(id) { return }
        if !degraded { receivedFinal.insert(id) }
        let current = visuals[id]
        if current.map({ Self.pixelLongEdge(shown) >= Self.pixelLongEdge($0.image) }) ?? true {
            visuals[id] = Visual(image: shown, glow: current?.glow ?? glow)
            revs[id, default: 0] += 1
        }
        if !deferredGray.contains(id) {
            scheduleGray(id: id, shown: shown, degraded: degraded, priority: priority, activeTok: token)
        }
    }

    private func scheduleGray(
        id: String,
        shown: UIImage,
        degraded: Bool,
        priority: Bool,
        activeTok: ThumbnailToken
    ) {
        guard (!degraded || grays[id] == nil), !finalGrayScheduled.contains(id) else { return }
        if !degraded { finalGrayScheduled.insert(id) }
        let effectsOp = BlockOperation { [weak self] in
            guard !activeTok.isCancelled, let gray = Self.makeGray(shown) else { return }
            DispatchQueue.main.async {
                guard let self, !activeTok.isCancelled, self.tokens[id] === activeTok,
                      !degraded || self.grays[id] == nil else { return }
                self.grays[id] = gray
                self.revs[id, default: 0] += 1
            }
        }
        effectsOp.queuePriority = priority ? .normal : .low
        activeTok.attachOperation(effectsOp)
        Self.glowQueue.addOperation(effectsOp)
    }

    /// 按实际显示尺寸在后台准备邻页。页窗口外的 PhotoKit 请求与渲染操作一同取消。
    func ensure(
        _ items: [PhotoItem],
        keep: Set<String>,
        library: PhotoLibraryService,
        page: CGSize,
        box: CGSize,
        priorityId: String? = nil
    ) {
        let want = Set(items.map(\.id)).union(keep)
        if PerfLegacy.on {
            for item in items where legacyRequests[item.id] == nil {
                let id = item.id
                legacyRequests[id] = library.requestFullImage(for: item.asset, maxSide: max(page.width, page.height)) { [weak self] img in
                    Task { @MainActor in
                        guard let self, let img, self.legacyRequests[id] != nil else { return }
                        if let cur = self.image(id), Self.pixelLongEdge(img) < Self.pixelLongEdge(cur) { return }
                        self.visuals[id] = Visual(image: img, glow: nil)
                        self.revs[id, default: 0] += 1
                    }
                }
            }
            for (id, req) in legacyRequests where !want.contains(id) {
                library.cancelThumbnail(req)
                legacyRequests[id] = nil
                visuals[id] = nil
                grays[id] = nil
                revs[id] = nil
            }
            for (id, tok) in zoomTokens where !want.contains(id) {
                tok.cancel()
                zoomTokens[id] = nil
                zoomed[id] = nil
            }
            return
        }

        for item in items {
            let id = item.id
            if deferredGray.remove(id) != nil,
               let activeTok = tokens[id],
               let shown = image(id) {
                scheduleGray(
                    id: id,
                    shown: shown,
                    degraded: !receivedFinal.contains(id),
                    priority: id == priorityId,
                    activeTok: activeTok
                )
            }
            request(item, library: library, page: page, box: box, priority: id == priorityId)
        }

        for (id, tok) in tokens where !want.contains(id) {
            tok.cancel()
            tokens[id] = nil
            visuals[id] = nil
            grays[id] = nil
            finalGrayScheduled.remove(id)
            deferredGray.remove(id)
            receivedFinal.remove(id)
            awaitingGlow[id] = nil
            revs[id] = nil
        }
        for (id, tok) in zoomTokens where !want.contains(id) {
            tok.cancel()
            zoomTokens[id] = nil
            zoomed[id] = nil
        }
    }

    /// 放大当前这一张时补清楚图。`target` 来自 `ZoomDecode.target`（像素）：放大到上限时照片在屏幕上的大小，不超过原图。
    /// 失败、或解出来比屏幕上这张更小：保持原图。缩回 1× 后位图留着；翻出预取窗口才回收。不在这里预取邻页。
    func ensureZoom(_ item: PhotoItem, library: PhotoLibraryService, target: CGSize) {
        let id = item.id
        guard zoomTokens[id] == nil else { return }
        let tok = library.thumbnails.requestFitImage(
            asset: item.asset,
            maxSidePoints: max(target.width, target.height) / UIScreen.main.scale,
            fitPixels: target,
            priority: .veryHigh
        ) { [weak self] ready, _ in
            guard let self, self.zoomTokens[id] != nil else { return }
            if let cur = self.zoomed[id], Self.pixelLongEdge(ready) <= Self.pixelLongEdge(cur) { return }
            if let screen = self.image(id), Self.pixelLongEdge(ready) + 0.5 < Self.pixelLongEdge(screen) { return }
            self.zoomed[id] = ready
            self.revs[id, default: 0] += 1
        }
        zoomTokens[id] = tok
    }

    func cancelAll(library: PhotoLibraryService? = nil) {
        for tok in tokens.values { tok.cancel() }
        for tok in zoomTokens.values { tok.cancel() }
        if let library {
            for req in legacyRequests.values { library.cancelThumbnail(req) }
        }
        tokens.removeAll()
        zoomTokens.removeAll()
        legacyRequests.removeAll()
        finalGrayScheduled.removeAll()
        deferredGray.removeAll()
        receivedFinal.removeAll()
        awaitingGlow.removeAll()
        visuals.removeAll()
        grays.removeAll()
        zoomed.removeAll()
        revs.removeAll()
    }

    private static func pixelLongEdge(_ img: UIImage) -> CGFloat {
        max(img.size.width, img.size.height) * img.scale
    }

    nonisolated private static let ciContext = CIContext(options: [.workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                       .outputColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!])
    /// 环境光的像素密度（相对 pt）：模糊半径 36pt，1/4 密度下 9px，放大回去肉眼与实时模糊一致。
    nonisolated static let glowDensity: CGFloat = 0.25

    /// 复刻原来的 SwiftUI 链：scaledToFill 到整页 → scaleEffect(1.2) → blur(36) → saturation(1.3) → colorMultiply(0.4) → 裁到整页。
    nonisolated static func makeGlow(_ img: UIImage, page: CGSize, saturation: Double = 1.3, brightness: Double = 0.4) -> UIImage? {
        let k = glowDensity
        let radius = 36 * k
        let pad = (radius * 3).rounded(.up)
        let w = max(1, (page.width * k).rounded(.up)), h = max(1, (page.height * k).rounded(.up))
        let iw = max(1, img.size.width), ih = max(1, img.size.height)
        let fill = max(w / iw, h / ih) * 1.2
        let dw = iw * fill, dh = ih * fill
        let canvas = CGSize(width: w + pad * 2, height: h + pad * 2)
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        fmt.opaque = false
        let src = UIGraphicsImageRenderer(size: canvas, format: fmt).image { ctx in
            ctx.cgContext.interpolationQuality = .medium
            img.draw(in: CGRect(x: pad + (w - dw) / 2, y: pad + (h - dh) / 2, width: dw, height: dh))
        }
        guard let cg = src.cgImage else { return nil }
        let b = CGFloat(brightness)
        let out = CIImage(cgImage: cg)
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: radius])
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: saturation, kCIInputBrightnessKey: 0, kCIInputContrastKey: 1])
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: b, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: b, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: b, w: 0),
            ])
            .cropped(to: CGRect(x: pad, y: pad, width: w, height: h))
        guard let res = ciContext.createCGImage(out, from: out.extent) else { return nil }
        return UIImage(cgImage: res, scale: 1, orientation: .up)
    }

    nonisolated static func makeGray(_ img: UIImage) -> UIImage? {
        guard let cg = img.cgImage else { return nil }
        let w = cg.width, h = cg.height
        guard w > 0, h > 0 else { return nil }
        guard let ctx = CGContext(
            data: nil,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let out = ctx.makeImage() else { return nil }
        return UIImage(cgImage: out, scale: img.scale, orientation: img.imageOrientation)
    }
}

/// 只在 key 变化时才重算内容的包装：拖动时父视图每帧都在算 body，页内容 / 顶栏 / 导航这些跟 dx 无关的部分直接跳过。
struct EquatableBox<Key: Equatable, Content: View>: View, Equatable {
    nonisolated(unsafe) let key: Key
    @ViewBuilder let content: () -> Content
    nonisolated static func == (a: Self, b: Self) -> Bool { !PerfLegacy.on && a.key == b.key }
    var body: some View { content() }
}

/// 左右位移。清理页本身不订阅它：手指移动和落定弹簧只刷新真正跟着走的那几页。
/// 写在页面的 `@State` 上会让进度条、顶栏、教学每一帧都重算。
@MainActor
final class ReviewDragModel: ObservableObject {
    @Published private(set) var dx: CGFloat = 0

    private struct Spring {
        var from: CGFloat
        var to: CGFloat
        var velocity: CGFloat
        var damping: Double
        var stiffness: Double
        var start: CFTimeInterval
    }

    private var spring: Spring?
    private var link: ReviewDragLink?

    /// 手指接管。停掉落定弹簧，直接写位移。
    func set(_ x: CGFloat) {
        if spring != nil {
            spring = nil
            syncLink()
        }
        if dx != x { dx = x }
    }

    func cancelSpring() {
        guard spring != nil else { return }
        spring = nil
        syncLink()
    }

    /// 从 `from` 收到 0。翻页前先把 `from` 接成连续的位置。减弱动态效果直接落到 0。
    func settle(from: CGFloat, velocity: CGFloat, snappy: Bool, reduce: Bool) {
        spring = nil
        if reduce || abs(from) < 0.25 {
            if dx != 0 { dx = 0 }
            syncLink()
            return
        }
        let token = snappy ? SpringToken.snappy : SpringToken.settle
        spring = Spring(
            from: from,
            to: 0,
            velocity: velocity,
            damping: token.damping,
            stiffness: token.stiffness,
            start: CACurrentMediaTime()
        )
        dx = from
        syncLink()
    }

    func stop() {
        spring = nil
        link?.stop()
        link = nil
    }

    private func syncLink() {
        if spring != nil {
            if link == nil {
                link = ReviewDragLink { [weak self] in self?.tick() }
            }
            link?.start()
        } else {
            link?.stop()
        }
    }

    private func tick() {
        guard let spring else {
            syncLink()
            return
        }
        let step = ScopePagerMath.springStep(
            from: spring.from,
            to: spring.to,
            initialVelocity: spring.velocity,
            elapsed: CACurrentMediaTime() - spring.start,
            dampingRatio: spring.damping,
            stiffness: spring.stiffness
        )
        if step.settled {
            self.spring = nil
            if dx != spring.to { dx = spring.to }
            syncLink()
        } else if dx != step.x {
            dx = step.x
        }
    }
}

@MainActor
final class ReviewDragLink: NSObject {
    private final class Proxy: NSObject {
        weak var owner: ReviewDragLink?
        @objc func step() {
            let owner = owner
            MainActor.assumeIsolated { owner?.onFrame() }
        }
    }

    nonisolated(unsafe) private var link: CADisplayLink?
    private var proxy: Proxy?
    private let onFrame: @MainActor () -> Void

    init(onFrame: @escaping @MainActor () -> Void) {
        self.onFrame = onFrame
        super.init()
    }

    deinit { link?.invalidate() }

    func start() {
        guard link == nil else { return }
        let p = Proxy()
        p.owner = self
        proxy = p
        let display = CADisplayLink(target: p, selector: #selector(Proxy.step))
        display.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        display.add(to: .main, forMode: .common)
        link = display
    }

    func stop() {
        link?.invalidate()
        link = nil
        proxy = nil
    }
}

/// 清理页竖拖、缩放、门槛高亮与环境光去色状态：只让当前页的渲染叶视图与提示层订阅，
/// 手指移动和 120Hz 弹回不触发 `ReviewView` 顶栏、进度条、撤回条和静态页内容重算。
@MainActor
@Observable
final class ReviewStageMotion {
    private(set) var dy: CGFloat = 0
    private(set) var verticalDragging = false
    private(set) var past = false
    private(set) var pastAnim: CGFloat = 0
    private(set) var dockShown = false
    private(set) var dockIndex: Int = 0
    /// 是否已通过明确横拨解锁选袋；解锁期间托盘保持显示、格子进入就绪态，松手直接收入命中袋。
    private(set) var dockUnlocked = false
    /// 松手收进底片袋后，托盘停在命中格（过阈值那一档）等照片飞进去；nil = 不停。
    /// 照片要落进看得见的袋口，飞入期间托盘不能跟着竖拖状态一起收掉，底部胶囊也不能先回来。
    private(set) var dockHold: Int?
    private(set) var zoom: CGFloat = 1
    private(set) var zoomOffset: CGSize = .zero

    private(set) var activePhotoId: String?
    private var dockTracker = ReviewFilingGesture.DockSelectionTracker()
    /// 上一帧喂给选袋状态机的横纵坐标，用于从 SwiftUI 累计 translation 拆出逐帧增量（与安卓一致）。
    private var lastDockDx: CGFloat = 0
    private var lastDockDy: CGFloat = 0
    var rawZoom: CGFloat = 1
    var onZoomedChanged: ((Bool) -> Void)?
    private var lastZoomedFlag = false

    private struct VerticalSpring {
        var from: CGFloat
        var velocity: CGFloat
        var start: CFTimeInterval
    }

    private struct PastTween {
        var from: CGFloat
        var to: CGFloat
        var duration: Double
        var accelerate: Bool
        var start: CFTimeInterval
    }

    private struct ZoomSpring {
        var fromZoom: CGFloat
        var toZoom: CGFloat
        var fromOffset: CGSize
        var toOffset: CGSize
        var bouncy: Bool
        var start: CFTimeInterval
    }

    private var verticalSpring: VerticalSpring?
    private var pastTween: PastTween?
    private var zoomSpring: ZoomSpring?
    private var link: ReviewDragLink?

    func beginVertical(photoId: String?, defaultDockIndex: Int = 0, dockCount: Int = 2, startX: CGFloat, lockDx: CGFloat, width: CGFloat) {
        verticalSpring = nil
        activePhotoId = photoId
        lastDockDx = lockDx
        lastDockDy = 0
        dockTracker.reset(startIndex: defaultDockIndex, targetCount: max(1, dockCount), startX: startX, width: width)
        if dockIndex != dockTracker.activeIndex { dockIndex = dockTracker.activeIndex }
        if dockUnlocked { dockUnlocked = false }
        if dockShown { dockShown = false }
        if dockHold != nil { dockHold = nil }
        if !verticalDragging { verticalDragging = true }
        syncLink()
    }

    func holdDock(index: Int) {
        if dockHold != index { dockHold = index }
    }

    func releaseDockHold() {
        if dockHold != nil { dockHold = nil }
    }

    func updateVertical(dy nextDy: CGFloat, dx nextDx: CGFloat = 0, isSummary: Bool, reduce: Bool, cue: ReviewCueModel) {
        verticalSpring = nil
        if !verticalDragging { verticalDragging = true }
        if dy != nextDy { dy = nextDy }
        if !isSummary {
            let dxDelta = nextDx - lastDockDx
            let dyDelta = nextDy - lastDockDy
            lastDockDx = nextDx
            lastDockDy = nextDy
            let changed = dockTracker.onMove(dxDelta: dxDelta, dyDelta: dyDelta, dy: nextDy)
            let nowUnlocked = dockTracker.unlocked
            if dockUnlocked != nowUnlocked { dockUnlocked = nowUnlocked }
            let shouldShowDock = ReviewFilingGesture.showsTargets(dy: nextDy, unlocked: nowUnlocked)
            if dockShown != shouldShowDock { dockShown = shouldShowDock }
            if changed {
                if dockIndex != dockTracker.activeIndex { dockIndex = dockTracker.activeIndex }
                if nextDy > 0 && nowUnlocked {
                    ReviewHaptics.tick()
                }
            }
        } else {
            if dockShown { dockShown = false }
            if dockUnlocked { dockUnlocked = false }
        }
        let nowPast = ReviewStageMotionRules.isVerticalPast(
            dy: nextDy,
            threshold: ReviewTokens.verticalThreshold,
            isSummary: isSummary,
            dockUnlocked: dockUnlocked
        )
        if !isSummary && nowPast != past {
            setPast(nowPast, reduce: reduce, cue: cue)
        }
        syncLink()
    }

    func settleVertical(velocity: CGFloat, reduce: Bool, cue: ReviewCueModel) {
        if verticalDragging { verticalDragging = false }
        if dockShown { dockShown = false }
        if dockUnlocked { dockUnlocked = false }
        if past {
            setPast(false, reduce: reduce, cue: cue)
        }
        if reduce || abs(dy) < 0.25 {
            verticalSpring = nil
            if dy != 0 { dy = 0 }
            if !verticalDragging && pastAnim == 0 { activePhotoId = nil }
            syncLink()
            return
        }
        verticalSpring = VerticalSpring(from: dy, velocity: velocity, start: CACurrentMediaTime())
        syncLink()
    }

    func resetVerticalImmediate() {
        verticalSpring = nil
        pastTween = nil
        activePhotoId = nil
        if dy != 0 { dy = 0 }
        if verticalDragging { verticalDragging = false }
        if dockShown { dockShown = false }
        if dockUnlocked { dockUnlocked = false }
        if past { past = false }
        if pastAnim != 0 { pastAnim = 0 }
        syncLink()
    }

    func setPinch(zoom nextZoom: CGFloat, rawZoom nextRaw: CGFloat, offset nextOffset: CGSize) {
        zoomSpring = nil
        rawZoom = nextRaw
        if zoom != nextZoom { zoom = nextZoom }
        if zoomOffset != nextOffset { zoomOffset = nextOffset }
        syncZoomedFlag()
        syncLink()
    }

    func setPan(offset nextOffset: CGSize) {
        zoomSpring = nil
        if zoomOffset != nextOffset { zoomOffset = nextOffset }
        syncLink()
    }

    func animateZoom(to targetZoom: CGFloat, offset targetOffset: CGSize, bouncy: Bool, reduce: Bool) {
        rawZoom = targetZoom
        if reduce || (abs(zoom - targetZoom) < 0.0005 && abs(zoomOffset.width - targetOffset.width) < 0.25 && abs(zoomOffset.height - targetOffset.height) < 0.25) {
            zoomSpring = nil
            if zoom != targetZoom { zoom = targetZoom }
            if zoomOffset != targetOffset { zoomOffset = targetOffset }
            syncZoomedFlag()
            syncLink()
            return
        }
        zoomSpring = ZoomSpring(
            fromZoom: zoom,
            toZoom: targetZoom,
            fromOffset: zoomOffset,
            toOffset: targetOffset,
            bouncy: bouncy,
            start: CACurrentMediaTime()
        )
        syncZoomedFlag()
        syncLink()
    }

    func resetZoomImmediate() {
        zoomSpring = nil
        rawZoom = 1
        if zoom != 1 { zoom = 1 }
        if zoomOffset != .zero { zoomOffset = .zero }
        syncZoomedFlag()
        syncLink()
    }

    func stop() {
        verticalSpring = nil
        pastTween = nil
        zoomSpring = nil
        dockUnlocked = false
        dockHold = nil
        link?.stop()
        link = nil
    }

    private func setPast(_ nextPast: Bool, reduce: Bool, cue: ReviewCueModel) {
        past = nextPast
        if nextPast {
            ReviewHaptics.cross()
            cue.triggerPop(reduce: reduce)
            if reduce {
                pastTween = nil
                pastAnim = 1
            } else {
                pastTween = PastTween(from: pastAnim, to: 1, duration: DarkroomMotion.short, accelerate: false, start: CACurrentMediaTime())
            }
        } else {
            ReviewHaptics.back()
            if reduce {
                pastTween = nil
                pastAnim = 0
            } else {
                pastTween = PastTween(from: pastAnim, to: 0, duration: DarkroomMotion.micro, accelerate: true, start: CACurrentMediaTime())
            }
        }
    }

    private func syncZoomedFlag() {
        let z = ReviewStageMotionRules.isZoomed(zoom)
        if z != lastZoomedFlag {
            lastZoomedFlag = z
            onZoomedChanged?(z)
        }
    }

    private func syncLink() {
        if verticalSpring != nil || pastTween != nil || zoomSpring != nil {
            if link == nil {
                link = ReviewDragLink { [weak self] in self?.tick() }
            }
            link?.start()
        } else {
            link?.stop()
        }
    }

    private func tick() {
        let now = CACurrentMediaTime()
        if let s = verticalSpring {
            let step = ScopePagerMath.springStep(
                from: s.from,
                to: 0,
                initialVelocity: s.velocity,
                elapsed: now - s.start,
                dampingRatio: SpringToken.settle.damping,
                stiffness: SpringToken.settle.stiffness
            )
            if step.settled {
                verticalSpring = nil
                if dy != 0 { dy = 0 }
                if !verticalDragging && pastTween == nil { activePhotoId = nil }
            } else if dy != step.x {
                dy = step.x
            }
        }
        if let pt = pastTween {
            let p = min(1, max(0, (now - pt.start) / max(0.001, pt.duration)))
            let eased = CGFloat(pt.accelerate ? CubicBezier.accelerate(p) : CubicBezier.decelerate(p))
            let val = pt.from + (pt.to - pt.from) * eased
            if p >= 1 {
                pastTween = nil
                if pastAnim != pt.to { pastAnim = pt.to }
                if verticalSpring == nil && !verticalDragging && pt.to == 0 { activePhotoId = nil }
            } else if pastAnim != val {
                pastAnim = val
            }
        }
        if let zs = zoomSpring {
            let elapsed = now - zs.start
            let token = zs.bouncy ? SpringToken.bouncy : SpringToken.settle
            let zStep = ReviewStageMotionRules.unitlessSpringStep(
                from: zs.fromZoom,
                to: zs.toZoom,
                elapsed: elapsed,
                dampingRatio: token.damping,
                stiffness: token.stiffness
            )
            let xStep = ScopePagerMath.springStep(
                from: zs.fromOffset.width,
                to: zs.toOffset.width,
                initialVelocity: 0,
                elapsed: elapsed,
                dampingRatio: token.damping,
                stiffness: token.stiffness
            )
            let yStep = ScopePagerMath.springStep(
                from: zs.fromOffset.height,
                to: zs.toOffset.height,
                initialVelocity: 0,
                elapsed: elapsed,
                dampingRatio: token.damping,
                stiffness: token.stiffness
            )
            if zStep.settled && xStep.settled && yStep.settled {
                zoomSpring = nil
                if zoom != zs.toZoom { zoom = zs.toZoom }
                if zoomOffset != zs.toOffset { zoomOffset = zs.toOffset }
            } else {
                let nextOff = CGSize(width: xStep.x, height: yStep.x)
                if zoom != zStep.value { zoom = zStep.value }
                if zoomOffset != nextOff { zoomOffset = nextOff }
            }
            syncZoomedFlag()
        }
        syncLink()
    }
}

/// 方向提示圆的过阈值弹出过冲（1.14 → 1）与松手淡出（266ms）：只刷新提示层自身，不惊动主页面。
@MainActor
@Observable
final class ReviewCueModel {
    /// 松手后底部那片光的颜色：琥珀只给收藏，相册袋是牛皮纸暖褐，「取消收藏」「更多」是中性（`ReviewDockTint`）。
    enum ReleaseKind {
        case trash, favorite, album, neutral

        init(_ tint: ReviewDockTint) {
            switch tint {
            case .amber: self = .favorite
            case .kraft: self = .album
            case .neutral: self = .neutral
            }
        }
    }

    private(set) var popScale: CGFloat = 1
    private(set) var releaseKind: ReleaseKind = .trash
    private(set) var releaseAlpha: CGFloat = 0

    private var popStart: CFTimeInterval?
    private var releaseFadeStart: CFTimeInterval?
    private var link: ReviewDragLink?

    func triggerPop(reduce: Bool) {
        if reduce {
            popStart = nil
            if popScale != 1 { popScale = 1 }
            syncLink()
            return
        }
        popStart = CACurrentMediaTime()
        if popScale != 1 { popScale = 1 }
        syncLink()
    }

    func startReleaseFade(_ kind: ReleaseKind, reduce: Bool) {
        releaseKind = kind
        if reduce {
            releaseFadeStart = nil
            if releaseAlpha != 0 { releaseAlpha = 0 }
            syncLink()
            return
        }
        releaseAlpha = 1
        releaseFadeStart = CACurrentMediaTime()
        syncLink()
    }

    func resetPop() {
        popStart = nil
        if popScale != 1 { popScale = 1 }
        syncLink()
    }

    func stop() {
        popStart = nil
        releaseFadeStart = nil
        popScale = 1
        releaseAlpha = 0
        link?.stop()
        link = nil
    }

    private func syncLink() {
        if popStart != nil || releaseFadeStart != nil {
            if link == nil {
                link = ReviewDragLink { [weak self] in self?.tick() }
            }
            link?.start()
        } else {
            link?.stop()
        }
    }

    private func tick() {
        let now = CACurrentMediaTime()
        if let start = popStart {
            let step = ReviewStageMotionRules.cuePopStep(
                elapsed: now - start,
                riseDuration: DarkroomMotion.short,
                overshoot: ReviewTokens.popOvershoot,
                settleDamping: SpringToken.settle.damping,
                settleStiffness: SpringToken.settle.stiffness
            )
            if step.settled {
                popStart = nil
                if popScale != 1 { popScale = 1 }
            } else if popScale != step.scale {
                popScale = step.scale
            }
        }
        if let fadeStart = releaseFadeStart {
            let step = ReviewStageMotionRules.releaseFadeAlpha(
                elapsed: now - fadeStart,
                duration: ReviewTokens.releaseCueFade
            )
            if step.finished {
                releaseFadeStart = nil
                if releaseAlpha != 0 { releaseAlpha = 0 }
            } else if releaseAlpha != step.alpha {
                releaseAlpha = step.alpha
            }
        }
        syncLink()
    }
}

/// 竖拖时顶部进度条显隐只由叶包装视图订阅，避免触发 `chrome()` 重算。
@MainActor
final class ReviewChromeAlphaModel: ObservableObject {
    @Published private(set) var alpha: Double = 1
    @Published private(set) var duration: Double = DarkroomMotion.short

    func set(_ value: Double, duration: Double, reduce: Bool) {
        self.duration = reduce ? 0 : duration
        if alpha != value { alpha = value }
    }
}

/// 复用同一组反馈生成器并在开始上下拖动时 prepare：每次过阈值临时 new 一个生成器要在主线程现起 Taptic 引擎，正好卡在拖动那一帧。
@MainActor
enum ReviewHaptics {
    private static let medium = UIImpactFeedbackGenerator(style: .medium)
    private static let soft = UIImpactFeedbackGenerator(style: .soft)
    private static let selection = UISelectionFeedbackGenerator()
    static func prepare() { medium.prepare(); soft.prepare() }
    static func cross() { medium.impactOccurred(); medium.prepare() }
    static func back() { soft.impactOccurred(intensity: 0.5); soft.prepare() }
    static func tick() { selection.selectionChanged() }
}
