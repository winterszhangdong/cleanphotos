import SwiftUI
import UIKit

/// UIKit 侧暗房调色板，数值与 DarkroomColors 一致。
enum DarkroomUIColors {
    static let room = UIColor(red: 0x0F/255, green: 0x0E/255, blue: 0x0D/255, alpha: 1)
    static let listFadeMid = room.withAlphaComponent(0.92)
    static let tray = UIColor(red: 0x1A/255, green: 0x18/255, blue: 0x16/255, alpha: 1)
    static let tray2 = UIColor(red: 0x24/255, green: 0x21/255, blue: 0x1E/255, alpha: 1)
    static let rim = UIColor(red: 1, green: 240/255, blue: 225/255, alpha: 0.09)
    static let rim2 = UIColor(red: 1, green: 240/255, blue: 225/255, alpha: 0.16)
    static let paper = UIColor(red: 0xEE/255, green: 0xE9/255, blue: 0xE2/255, alpha: 1)
    static let dim = UIColor(red: 0x8C/255, green: 0x85/255, blue: 0x7D/255, alpha: 1)
    static let faint = UIColor(red: 0x5B/255, green: 0x55/255, blue: 0x4F/255, alpha: 1)
    static let fade = UIColor(red: 0x6E/255, green: 0x68/255, blue: 0x62/255, alpha: 1)
    static let delete = UIColor(red: 0xC4/255, green: 0x55/255, blue: 0x3F/255, alpha: 1)
    static let amber = UIColor(red: 0xF2/255, green: 0xA9/255, blue: 0x3B/255, alpha: 1)
    static let amberGlow = UIColor(red: 0xF2/255, green: 0xA9/255, blue: 0x3B/255, alpha: 0.6)
    static let tileFill = UIColor(red: 0x1C/255, green: 0x1A/255, blue: 0x18/255, alpha: 1)
    static let glass = UIColor(red: 0x14/255, green: 0x12/255, blue: 0x10/255, alpha: 0.56)
    static let glassRim = UIColor(red: 1, green: 240/255, blue: 225/255, alpha: 0.14)
    static let navGlass = UIColor(red: 0x1E/255, green: 0x1C/255, blue: 0x19/255, alpha: 0.72)
    static let navRim = UIColor(red: 1, green: 240/255, blue: 225/255, alpha: 0.10)
    static let navShadow = UIColor.black.withAlphaComponent(0.5)
    static let scrimBottom = UIColor(red: 0x0F/255, green: 0x0E/255, blue: 0x0D/255, alpha: 0.62)
    static let unseenDot = UIColor(red: 1, green: 251/255, blue: 245/255, alpha: 1)
    static let unseenRing = UIColor(red: 0x0F/255, green: 0x0E/255, blue: 0x0D/255, alpha: 0.5)
    static let unseenGlow = UIColor(red: 1, green: 246/255, blue: 232/255, alpha: 0.7)
    static let film = UIColor(red: 0x06/255, green: 0x06/255, blue: 0x05/255, alpha: 1)
    static let filmHole = UIColor(red: 0x1E/255, green: 0x1B/255, blue: 0x18/255, alpha: 1)
    static let filmEdgeText = UIColor(red: 0xEE/255, green: 0xE9/255, blue: 0xE2/255, alpha: 0.42)
    static let pen = UIColor(red: 0xEE/255, green: 0xE9/255, blue: 0xE2/255, alpha: 0.94)
    static let kraftHigh = UIColor(red: 0x8A/255, green: 0x71/255, blue: 0x52/255, alpha: 1)
    static let kraft = UIColor(red: 0x7C/255, green: 0x65/255, blue: 0x49/255, alpha: 1)
    static let kraftInside = UIColor(red: 0x4A/255, green: 0x3C/255, blue: 0x2C/255, alpha: 1)
    static let kraftFlapHigh = UIColor(red: 0x6B/255, green: 0x56/255, blue: 0x40/255, alpha: 1)
    static let kraftFlap = UIColor(red: 0x5F/255, green: 0x4C/255, blue: 0x37/255, alpha: 1)
    static let label = UIColor(red: 0xD8/255, green: 0xCD/255, blue: 0xBA/255, alpha: 1)
    static let labelInk = UIColor(red: 0x2A/255, green: 0x22/255, blue: 0x1A/255, alpha: 1)
    static let printBorder = UIColor(red: 0xE6/255, green: 0xE0/255, blue: 0xD6/255, alpha: 1)
    static let dialogScrim = UIColor(red: 0x0A/255, green: 0x09/255, blue: 0x08/255, alpha: 0.64)
    static let dialogShadow = UIColor.black.withAlphaComponent(0.5)
}

/// UIKit 侧字体 token，PostScript 名称与 DarkroomType / Info.plist 注册一致。
enum DarkroomUIFonts {
    static func schibsted(size: CGFloat, weight: UIFont.Weight = .semibold) -> UIFont {
        let name: String
        switch weight {
        case .bold: name = "SchibstedGrotesk-Bold"
        case .medium: name = "SchibstedGrotesk-Medium"
        default: name = "SchibstedGrotesk-SemiBold"
        }
        return UIFont(name: name, size: size) ?? .systemFont(ofSize: size, weight: weight)
    }

    static func plexMono(size: CGFloat, weight: UIFont.Weight = .regular) -> UIFont {
        let name = weight == .medium ? "IBMPlexMono-Medium" : "IBMPlexMono-Regular"
        return UIFont(name: name, size: size) ?? .monospacedSystemFont(ofSize: size, weight: weight)
    }

    static func notoSC(size: CGFloat, weight: UIFont.Weight = .regular) -> UIFont {
        let name: String
        switch weight {
        case .bold: name = "NotoSansSC-Bold"
        case .semibold: name = "NotoSansSC-SemiBold"
        case .medium: name = "NotoSansSC-Medium"
        default: name = "NotoSansSC-Regular"
        }
        return UIFont(name: name, size: size) ?? .systemFont(ofSize: size, weight: weight)
    }
}

/// 瓦片无障碍日期文案的懒格式化器：只在屏幕朗读或 UITest 读取 accessibilityLabel 时调用，绝不在网格配置热路径里运行。
@MainActor
enum PhotoTileA11yFormatter {
    private static var formatters: [String: DateFormatter] = [:]

    private static func formatter(_ locale: Locale) -> DateFormatter {
        if let f = formatters[locale.identifier] { return f }
        let f = DateFormatter()
        f.locale = locale
        f.setLocalizedDateFormatFromTemplate("MMMdjmm")
        formatters[locale.identifier] = f
        return f
    }

    static func label(date: Date, unseen: Bool, durationText: String?, locale: Locale) -> String {
        var base = formatter(locale).string(from: date)
        if unseen {
            base += ", " + L10n.string("a11y_unseen", locale: locale)
        }
        if let durationText, !durationText.isEmpty {
            base += ", " + durationText
        }
        return base
    }
}

/// 底部导航胶囊的 UIKit 玻璃背景：用显式 `shadowPath` 避免透明圆角阴影离屏重绘，并避开 SwiftUI 叠加组离屏合成。
struct DarkroomGlassCapsuleBackground: UIViewRepresentable {
    func makeUIView(context: Context) -> DarkroomGlassCapsuleView {
        DarkroomGlassCapsuleView()
    }

    func updateUIView(_ uiView: DarkroomGlassCapsuleView, context: Context) {}

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: DarkroomGlassCapsuleView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }
}

final class DarkroomGlassCapsuleView: UIView {
    private let blurView: UIVisualEffectView = {
        let v = UIVisualEffectView(effect: UIBlurEffect(style: .dark))
        v.isUserInteractionEnabled = false
        v.clipsToBounds = true
        v.layer.cornerCurve = .continuous
        v.layer.borderWidth = 1
        v.layer.borderColor = DarkroomUIColors.navRim.cgColor
        return v
    }()

    private let tintView: UIView = {
        let v = UIView()
        v.isUserInteractionEnabled = false
        v.backgroundColor = DarkroomUIColors.navGlass
        return v
    }()

    private var lastShadowBounds: CGRect = .zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        clipsToBounds = false
        layer.shadowColor = DarkroomUIColors.navShadow.cgColor
        layer.shadowOpacity = 1
        layer.shadowRadius = 16
        layer.shadowOffset = CGSize(width: 0, height: 12)
        blurView.contentView.addSubview(tintView)
        addSubview(blurView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let b = bounds
        blurView.frame = b
        let r = b.height / 2
        blurView.layer.cornerRadius = r
        tintView.frame = blurView.contentView.bounds
        if b != lastShadowBounds {
            lastShadowBounds = b
            layer.shadowPath = UIBezierPath(roundedRect: b, cornerRadius: r).cgPath
        }
    }
}

/// 暖暗房模糊：只用 `.dark`，去掉系统超薄材质自带的冷灰提亮。上面只叠一层暖色 tint。
struct DarkroomBlurBackdrop: UIViewRepresentable {
    func makeUIView(context: Context) -> UIVisualEffectView {
        let view = UIVisualEffectView(effect: UIBlurEffect(style: .dark))
        view.isUserInteractionEnabled = false
        view.clipsToBounds = true
        return view
    }

    func updateUIView(_ uiView: UIVisualEffectView, context: Context) {}

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UIVisualEffectView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }
}

/// 年份 / 已冲洗分隔行：左标题 + 右侧 1pt 细线（纯 frame 布局，零约束解算）。
final class DarkroomDividerCell: UICollectionViewCell {
    static let reuseIdentifier = "DarkroomDividerCell"

    private let titleLabel: UILabel = {
        let l = UILabel()
        l.font = DarkroomUIFonts.plexMono(size: 11)
        l.textColor = DarkroomUIColors.dim
        l.numberOfLines = 1
        return l
    }()

    private let lineView: UIView = {
        let v = UIView()
        v.backgroundColor = DarkroomUIColors.rim
        return v
    }()

    private var topPadding: CGFloat = 0
    private var currentTitle: String?
    private var currentTracking: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.backgroundColor = .clear
        contentView.addSubview(titleLabel)
        contentView.addSubview(lineView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func preferredLayoutAttributesFitting(_ layoutAttributes: UICollectionViewLayoutAttributes) -> UICollectionViewLayoutAttributes {
        layoutAttributes
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let b = contentView.bounds
        let availH = max(0, b.height - topPadding)
        let maxLabelW = max(0, b.width - 32 - 20)
        let labelSize = titleLabel.sizeThatFits(CGSize(width: maxLabelW, height: availH))
        let lw = min(maxLabelW, ceil(labelSize.width))
        titleLabel.frame = CGRect(x: 16, y: topPadding, width: lw, height: availH)
        let lineX = 16 + lw + 12
        let lineW = max(0, b.width - 16 - lineX)
        lineView.frame = CGRect(x: lineX, y: topPadding + (availH - 1) / 2, width: lineW, height: 1)
    }

    func configure(title: String, topPadding: CGFloat, tracking: CGFloat = 0) {
        guard title != currentTitle
                || abs(topPadding - self.topPadding) > 0.5
                || abs(tracking - currentTracking) > 0.01 else { return }
        currentTitle = title
        self.topPadding = topPadding
        currentTracking = tracking
        if tracking != 0 {
            titleLabel.attributedText = NSAttributedString(
                string: title,
                attributes: [
                    .font: DarkroomUIFonts.plexMono(size: 11),
                    .foregroundColor: DarkroomUIColors.dim,
                    .kern: tracking,
                ]
            )
        } else {
            titleLabel.attributedText = nil
            titleLabel.text = title
        }
        setNeedsLayout()
    }
}
