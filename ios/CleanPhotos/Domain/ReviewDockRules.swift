import CoreGraphics
import Foundation

/// 清理页下滑底片袋托盘的几何（docs/ui-design.md 3.3，与安卓 `ReviewDockGeometry` 同一套数）。
/// 托盘怎么画、照片飞到哪个袋口都从这里取：两边各算一套时落点会对不上格子。
/// 坐标是整屏坐标（左上角为原点，单位 pt）。
struct ReviewDockGeometry: Equatable {
    static let marginH: CGFloat = 12
    static let landscapeMarginH: CGFloat = 64
    static let padH: CGFloat = 10
    static let gap: CGFloat = 6
    static let slotMaxWidth: CGFloat = 64
    static let slotHeight: CGFloat = 74
    /// 牛皮纸袋正面高度（贴格子底）。正面上沿就是袋口。
    static let envelopeFront: CGFloat = 52
    /// 托盘内上方留白要容得下过阈值那一档上浮 + 放大（10 + 74 × 0.04 ≈ 13）。
    static let padTop: CGFloat = 16
    static let padBottom: CGFloat = 12
    static let bottomGap: CGFloat = 14
    static let landscapeBottomGap: CGFloat = 10
    static let corner: CGFloat = 20
    static let liftHover: CGFloat = 6
    static let liftPast: CGFloat = 10
    static let scaleHover: CGFloat = 1.04
    static let scalePast: CGFloat = 1.08

    let count: Int
    let slotWidth: CGFloat
    let trayFrame: CGRect

    init(count: Int, screen: CGSize, safeBottom: CGFloat, landscape: Bool) {
        let n = max(1, count)
        let margin = landscape ? Self.landscapeMarginH : Self.marginH
        let avail = screen.width - 2 * margin - 2 * Self.padH - Self.gap * CGFloat(n - 1)
        let w = max(1, min(Self.slotMaxWidth, avail / CGFloat(n)))
        let trayW = w * CGFloat(n) + Self.gap * CGFloat(n - 1) + 2 * Self.padH
        let trayH = Self.padTop + Self.slotHeight + Self.padBottom
        let bottom = screen.height - safeBottom - (landscape ? Self.landscapeBottomGap : Self.bottomGap)
        self.count = n
        self.slotWidth = w
        self.trayFrame = CGRect(x: (screen.width - trayW) / 2, y: bottom - trayH, width: trayW, height: trayH)
    }

    /// 第 `index` 格静止时的外框（未上浮）。
    func slotFrame(_ index: Int) -> CGRect {
        let i = min(max(0, index), count - 1)
        return CGRect(
            x: trayFrame.minX + Self.padH + CGFloat(i) * (slotWidth + Self.gap),
            y: trayFrame.minY + Self.padTop,
            width: slotWidth,
            height: Self.slotHeight
        )
    }

    /// 命中格过阈值后（上浮 10、放大 1.08，绕格子中心）格内一点的屏幕位置。松手后托盘停在这一档，飞入按它对准。
    func liftedPoint(_ p: CGPoint, slot index: Int) -> CGPoint {
        let f = slotFrame(index)
        return CGPoint(
            x: f.midX + (p.x - f.midX) * Self.scalePast,
            y: f.midY + (p.y - f.midY) * Self.scalePast - Self.liftPast
        )
    }

    /// 命中格（过阈值那一档）袋口线的屏幕纵坐标。
    func mouthY(slot index: Int) -> CGFloat {
        let f = slotFrame(index)
        return liftedPoint(CGPoint(x: f.midX, y: f.maxY - Self.envelopeFront), slot: index).y
    }

    /// 命中格（过阈值那一档）中心。
    func liftedCenter(slot index: Int) -> CGPoint {
        let f = slotFrame(index)
        return liftedPoint(CGPoint(x: f.midX, y: f.midY), slot: index)
    }
}

/// 下滑收进底片袋的飞入路径（与安卓 `DockFlightPath` 同一套）：
/// 照片先缩成小相纸飞到命中格上方（到达时下沿正好贴着袋口），再加速塞进袋口，袋口以下被袋正面挡住。
/// 落在「收藏 / 取消收藏 / 更多」这类没有袋口的格子上时，最后一段在格子中心收小淡出。
struct ReviewDockFlightPath: Equatable {
    enum Landing: Equatable { case envelope, tile }

    /// 照片到达袋口上方的进度；之后是塞进去的一段。
    static let arrive: Double = 0.7
    /// 小相纸长边（落进袋口时的大小）。
    static let printSide: CGFloat = 34
    /// 小相纸的白边宽度和圆角。
    static let printBorder: CGFloat = 2
    static let printCorner: CGFloat = 2
    /// 收进没有袋口的格子时，最后收到小相纸的这个比例并淡出。
    static let tileEndScale: CGFloat = 0.5

    struct Pose: Equatable {
        var center: CGPoint
        var size: CGSize
        var corner: CGFloat
        /// 白边显出的比例 0…1。
        var border: CGFloat
        var alpha: CGFloat
        /// 非 nil 时，这条线以下的部分被袋正面挡住，不画。
        var clipBottom: CGFloat?
    }

    let startCenter: CGPoint
    let startSize: CGSize
    let startCorner: CGFloat
    let landing: Landing
    /// 到达袋口上方（或格子中心）时小相纸的中心和大小。撤回从这里飞回。
    let hoverCenter: CGPoint
    let endSize: CGSize
    let mouthY: CGFloat?

    init(startCenter: CGPoint, startSize: CGSize, startCorner: CGFloat, geometry: ReviewDockGeometry, slot: Int, landing: Landing) {
        let k = Self.printSide / max(1, max(startSize.width, startSize.height))
        let end = CGSize(width: startSize.width * k, height: startSize.height * k)
        self.startCenter = startCenter
        self.startSize = startSize
        self.startCorner = startCorner
        self.landing = landing
        self.endSize = end
        switch landing {
        case .envelope:
            let mouth = geometry.mouthY(slot: slot)
            self.mouthY = mouth
            self.hoverCenter = CGPoint(x: geometry.liftedCenter(slot: slot).x, y: mouth - end.height / 2)
        case .tile:
            self.mouthY = nil
            self.hoverCenter = geometry.liftedCenter(slot: slot)
        }
    }

    func pose(_ progress: Double) -> Pose {
        let p = min(max(progress, 0), 1)
        if p < Self.arrive {
            let q = CGFloat(Self.standard(p / Self.arrive))
            return Pose(
                center: CGPoint(x: lerp(startCenter.x, hoverCenter.x, q), y: lerp(startCenter.y, hoverCenter.y, q)),
                size: CGSize(width: lerp(startSize.width, endSize.width, q), height: lerp(startSize.height, endSize.height, q)),
                corner: lerp(startCorner, Self.printCorner, q),
                border: min(1, max(0, (q - 0.4) / 0.6)),
                alpha: 1,
                clipBottom: nil
            )
        }
        let r = CGFloat(Self.accelerate((p - Self.arrive) / (1 - Self.arrive)))
        switch landing {
        case .envelope:
            return Pose(
                center: CGPoint(x: hoverCenter.x, y: hoverCenter.y + endSize.height * r),
                size: endSize,
                corner: Self.printCorner,
                border: 1,
                alpha: 1,
                clipBottom: mouthY
            )
        case .tile:
            let s = 1 - (1 - Self.tileEndScale) * r
            return Pose(
                center: hoverCenter,
                size: CGSize(width: endSize.width * s, height: endSize.height * s),
                corner: Self.printCorner,
                border: 1,
                alpha: 1 - r,
                clipBottom: nil
            )
        }
    }

    private func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { a + (b - a) * t }

    // 与 Design 里的 CubicBezier.standard / accelerate 同一组控制点；Domain 不依赖 SwiftUI，这里单独解一次。
    static func standard(_ x: Double) -> Double { bezier(x, 0.2, 0, 0, 1) }
    static func accelerate(_ x: Double) -> Double { bezier(x, 0.3, 0, 0.8, 0.15) }

    private static func bezier(_ x: Double, _ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) -> Double {
        let x = min(max(x, 0), 1)
        if x == 0 || x == 1 { return x }
        func b(_ t: Double, _ a: Double, _ c: Double) -> Double {
            let u = 1 - t
            return 3 * u * u * t * a + 3 * u * t * t * c + t * t * t
        }
        var lo = 0.0, hi = 1.0, t = x
        for _ in 0..<24 {
            let v = b(t, x1, x2)
            if abs(v - x) < 1e-5 { break }
            if v < x { lo = t } else { hi = t }
            t = (lo + hi) / 2
        }
        return b(t, y1, y2)
    }
}

/// 下滑时底部那片光、飞入落点和余影的颜色语义（AGENTS.md「颜色语义」）。
/// 琥珀只给「收藏」；相册袋是牛皮纸暖褐；「取消收藏」「更多」和还没算出落点时都是中性，不能借用琥珀。
enum ReviewDockTint: Equatable {
    case amber, kraft, neutral

    static func of(_ target: ReviewDropTarget?) -> Self {
        switch target {
        case .favorite: return .amber
        case .album: return .kraft
        case .unfavorite, .more, nil: return .neutral
        }
    }

    /// 落点格子的形状：相册袋有袋口，其余是平的格子。
    static func landing(_ target: ReviewDropTarget) -> ReviewDockFlightPath.Landing {
        if case .album = target { return .envelope }
        return .tile
    }
}
