import Photos
import UIKit

/// 照片页「全部 · 日期分组」顶部的一次性迷你灯箱引导卡数据模型。
struct RandomDayInviteBanner: Equatable {
    let candidate: RandomDayCandidate
    let coverItems: [PhotoItem?]
    let place: PlaceName?

    static let sliceHeight: CGFloat = 178
}

/// 照片页顶部「随机一天」一次性迷你灯箱引导卡（纯 UIKit frame 布局，无模糊/无 SwiftUI 子树，不含琥珀/删除红）。
@MainActor
final class RandomDayInviteCell: UICollectionViewCell, UIGestureRecognizerDelegate {
    static let reuseIdentifier = "RandomDayInviteCell"

    private static let cardHeight: CGFloat = 162
    private static let topMargin: CGFloat = 10
    private static let sidePad: CGFloat = 14
    private static let filmHeight: CGFloat = 60
    private static let thumbSide: CGFloat = 120

    private static let eyebrowFont = DarkroomUIFonts.plexMono(size: 11)
    private static let dateFont = DarkroomUIFonts.notoSC(size: 17, weight: .semibold)
    private static let subtitleFont = DarkroomUIFonts.notoSC(size: 12.5, weight: .regular)

    private let cardView: UIView = {
        let v = UIView()
        v.backgroundColor = DarkroomUIColors.tray
        v.isOpaque = true
        v.clipsToBounds = true
        v.layer.cornerRadius = 16
        v.layer.cornerCurve = .continuous
        v.layer.borderWidth = 1
        v.layer.borderColor = DarkroomUIColors.rim.cgColor
        return v
    }()

    private let tapAccessibilityView: UIView = {
        let v = UIView()
        v.backgroundColor = .clear
        v.isUserInteractionEnabled = false
        v.isAccessibilityElement = true
        v.accessibilityTraits = .button
        v.accessibilityIdentifier = "random-day-invite-card"
        return v
    }()

    private let diceView: UIImageView = {
        let iv = UIImageView(image: DarkroomIcons.template(.dice, size: 13))
        iv.tintColor = DarkroomUIColors.paper.withAlphaComponent(0.64)
        iv.contentMode = .scaleAspectFit
        iv.isAccessibilityElement = false
        return iv
    }()

    private let eyebrowLabel: UILabel = {
        let l = UILabel()
        l.font = RandomDayInviteCell.eyebrowFont
        l.textColor = DarkroomUIColors.paper.withAlphaComponent(0.62)
        l.lineBreakMode = .byTruncatingTail
        l.numberOfLines = 1
        l.isAccessibilityElement = false
        return l
    }()

    private lazy var dismissButton: UIButton = {
        let b = UIButton(type: .custom)
        b.setImage(DarkroomIcons.template(.close, size: 14), for: .normal)
        b.tintColor = DarkroomUIColors.dim
        b.accessibilityIdentifier = "random-day-invite-dismiss"
        b.addTarget(self, action: #selector(tappedDismiss), for: .touchUpInside)
        return b
    }()

    private let dateLabel: UILabel = {
        let l = UILabel()
        l.font = RandomDayInviteCell.dateFont
        l.textColor = DarkroomUIColors.paper
        l.lineBreakMode = .byTruncatingTail
        l.numberOfLines = 1
        l.isAccessibilityElement = false
        return l
    }()

    private let arrowView: UIImageView = {
        let iv = UIImageView(image: DarkroomIcons.template(.arrow, size: 15))
        iv.tintColor = DarkroomUIColors.paper.withAlphaComponent(0.76)
        iv.contentMode = .scaleAspectFit
        iv.isAccessibilityElement = false
        return iv
    }()

    private let subtitleLabel: UILabel = {
        let l = UILabel()
        l.font = RandomDayInviteCell.subtitleFont
        l.textColor = DarkroomUIColors.dim
        l.lineBreakMode = .byTruncatingTail
        l.numberOfLines = 1
        l.isAccessibilityElement = false
        return l
    }()

    private let filmView: UIView = {
        let v = UIView()
        v.backgroundColor = DarkroomUIColors.film
        v.isOpaque = true
        v.clipsToBounds = true
        v.layer.cornerRadius = 6
        v.layer.cornerCurve = .continuous
        v.layer.borderWidth = 0.75
        v.layer.borderColor = DarkroomUIColors.rim.cgColor
        v.isUserInteractionEnabled = false
        return v
    }()

    private let sprocketLayer: CAShapeLayer = {
        let l = CAShapeLayer()
        l.fillColor = DarkroomUIColors.paper.withAlphaComponent(0.14).cgColor
        return l
    }()

    private let slotImageViews: [UIImageView] = (0..<3).map { _ in
        let iv = UIImageView()
        iv.backgroundColor = DarkroomUIColors.tileFill
        iv.isOpaque = true
        iv.contentMode = .scaleAspectFill
        iv.clipsToBounds = true
        iv.layer.cornerRadius = 2.5
        iv.layer.cornerCurve = .continuous
        iv.layer.borderWidth = 0.5
        iv.layer.borderColor = DarkroomUIColors.rim.cgColor
        iv.isAccessibilityElement = false
        return iv
    }

    private lazy var tapRecognizer: UITapGestureRecognizer = {
        let g = UITapGestureRecognizer(target: self, action: #selector(tappedCard))
        g.delegate = self
        return g
    }()

    private var slotIds: [String?] = [nil, nil, nil]
    private var slotHasFinal: [Bool] = [false, false, false]
    nonisolated(unsafe) private var tokens: [ThumbnailToken?] = [nil, nil, nil]
    private var lastFilmSize: CGSize = .zero
    private var currentMetaKey = ""

    var onOpen: (() -> Void)?
    var onDismiss: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.backgroundColor = .clear
        contentView.addSubview(cardView)
        cardView.addSubview(tapAccessibilityView)
        cardView.addSubview(diceView)
        cardView.addSubview(eyebrowLabel)
        cardView.addSubview(dateLabel)
        cardView.addSubview(arrowView)
        cardView.addSubview(subtitleLabel)
        cardView.addSubview(filmView)
        cardView.addSubview(dismissButton)
        filmView.layer.addSublayer(sprocketLayer)
        for iv in slotImageViews {
            filmView.addSubview(iv)
        }
        cardView.addGestureRecognizer(tapRecognizer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        for token in tokens {
            token?.cancel()
        }
    }

    override func preferredLayoutAttributesFitting(_ layoutAttributes: UICollectionViewLayoutAttributes) -> UICollectionViewLayoutAttributes {
        layoutAttributes
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        cancelAllTokens()
        slotIds = [nil, nil, nil]
        slotHasFinal = [false, false, false]
        currentMetaKey = ""
        onOpen = nil
        onDismiss = nil
        setInteractive(true)
        for iv in slotImageViews {
            iv.image = nil
            iv.backgroundColor = DarkroomUIColors.tileFill
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let b = contentView.bounds
        let cardW = max(0, b.width - DarkroomDimens.screenSide * 2)
        cardView.frame = CGRect(x: DarkroomDimens.screenSide, y: Self.topMargin, width: cardW, height: Self.cardHeight)
        tapAccessibilityView.frame = cardView.bounds

        let dismissSize: CGFloat = 44
        dismissButton.frame = CGRect(x: max(0, cardW - dismissSize), y: 0, width: dismissSize, height: dismissSize)

        let side = Self.sidePad
        let diceSide: CGFloat = 13
        diceView.frame = CGRect(x: side, y: 12 + (20 - diceSide) / 2, width: diceSide, height: diceSide)

        let eyebrowX = side + diceSide + 5
        let eyebrowW = max(0, dismissButton.frame.minX - 4 - eyebrowX)
        eyebrowLabel.frame = CGRect(x: eyebrowX, y: 12, width: eyebrowW, height: 20)

        let arrowSide: CGFloat = 15
        arrowView.frame = CGRect(x: max(0, cardW - side - arrowSide), y: 36 + (22 - arrowSide) / 2, width: arrowSide, height: arrowSide)
        let dateW = max(0, arrowView.frame.minX - 8 - side)
        dateLabel.frame = CGRect(x: side, y: 36, width: dateW, height: 22)

        subtitleLabel.frame = CGRect(x: side, y: 61, width: max(0, cardW - side * 2), height: 18)

        let filmW = max(0, cardW - side * 2)
        filmView.frame = CGRect(x: side, y: 88, width: filmW, height: Self.filmHeight)

        if filmView.bounds.size != lastFilmSize {
            lastFilmSize = filmView.bounds.size
            layoutFilmStrip(filmWidth: filmW)
        }
    }

    private func layoutFilmStrip(filmWidth: CGFloat) {
        sprocketLayer.frame = filmView.bounds
        let holeCount = 12
        let holeW: CGFloat = 5
        let holeH: CGFloat = 2.5
        let holeMargin: CGFloat = 10
        let path = UIBezierPath()
        if filmWidth > holeMargin * 2 + holeW {
            let span = filmWidth - holeMargin * 2 - holeW
            let step = span / CGFloat(holeCount - 1)
            for i in 0..<holeCount {
                let x = holeMargin + CGFloat(i) * step
                path.append(UIBezierPath(roundedRect: CGRect(x: x, y: 3, width: holeW, height: holeH), cornerRadius: 1))
                path.append(UIBezierPath(roundedRect: CGRect(x: x, y: Self.filmHeight - 3 - holeH, width: holeW, height: holeH), cornerRadius: 1))
            }
        }
        sprocketLayer.path = path.cgPath

        let innerPad: CGFloat = 8
        let gap: CGFloat = 5
        let slotW = max(1, (filmWidth - innerPad * 2 - gap * 2) / 3)
        let slotH: CGFloat = 42
        for (i, iv) in slotImageViews.enumerated() {
            iv.frame = CGRect(
                x: innerPad + CGFloat(i) * (slotW + gap),
                y: 9,
                width: slotW,
                height: slotH
            )
        }
    }

    func configure(banner: RandomDayInviteBanner, chinese: Bool, locale: Locale, pipeline: ThumbnailPipeline) {
        updateMeta(banner: banner, chinese: chinese, locale: locale)

        for idx in 0..<3 {
            let item = banner.coverItems.indices.contains(idx) ? banner.coverItems[idx] : nil
            let iv = slotImageViews[idx]
            guard let item else {
                tokens[idx]?.cancel()
                tokens[idx] = nil
                slotIds[idx] = nil
                slotHasFinal[idx] = false
                iv.image = nil
                iv.backgroundColor = DarkroomUIColors.tray.withAlphaComponent(0.55)
                iv.isOpaque = false
                continue
            }

            iv.backgroundColor = DarkroomUIColors.tileFill
            iv.isOpaque = true

            if slotIds[idx] == item.id && (iv.image != nil || tokens[idx] != nil) {
                continue
            }

            tokens[idx]?.cancel()
            tokens[idx] = nil
            slotIds[idx] = item.id
            slotHasFinal[idx] = false

            if let hit = pipeline.cached(id: item.id, side: Self.thumbSide, style: .normal) {
                iv.image = hit
                slotHasFinal[idx] = true
                continue
            }

            iv.image = nil
            let targetId = item.id
            tokens[idx] = pipeline.request(asset: item.asset, side: Self.thumbSide, style: .normal) { [weak self] img, degraded in
                guard let self, self.slotIds[idx] == targetId else { return }
                if degraded && self.slotHasFinal[idx] { return }
                if !degraded { self.slotHasFinal[idx] = true }
                self.slotImageViews[idx].image = img
            }
        }
    }

    func updateMeta(banner: RandomDayInviteBanner, chinese: Bool, locale: Locale) {
        let placeText = banner.place?.localized(zh: chinese) ?? ""
        let key = "\(banner.candidate.dayKey)|\(banner.candidate.totalCount)|\(placeText)|\(chinese ? 1 : 0)|\(locale.identifier)"
        guard key != currentMetaKey else { return }
        currentMetaKey = key

        let age = RandomDayRules.relativeAge(from: banner.candidate.date, to: Date(), chinese: chinese)
        eyebrowLabel.text = RandomDayCopy.inviteEyebrow(age: age, place: placeText, zh: chinese)

        let dateString = DateFormatCache.string(
            banner.candidate.date,
            format: chinese ? "yyyy年 M月 d日" : "MMM d, yyyy",
            locale: locale
        )
        dateLabel.text = dateString
        subtitleLabel.text = RandomDayCopy.inviteSubtitle(total: banner.candidate.totalCount, zh: chinese)

        dismissButton.accessibilityLabel = RandomDayCopy.inviteDismissLabel(zh: chinese)
        tapAccessibilityView.accessibilityLabel = RandomDayCopy.inviteOpenLabel(dateText: dateString, zh: chinese)
    }

    private func cancelAllTokens() {
        for i in tokens.indices {
            tokens[i]?.cancel()
            tokens[i] = nil
        }
    }

    /// 多选时卡片留在原位，只关掉点击。收起这 178pt 会把下面的照片墙整段顶上去。
    func setInteractive(_ interactive: Bool) {
        tapRecognizer.isEnabled = interactive
        dismissButton.isEnabled = interactive
        tapAccessibilityView.accessibilityElementsHidden = !interactive
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if let touched = touch.view, touched.isDescendant(of: dismissButton) {
            return false
        }
        return true
    }

    @objc private func tappedCard() {
        onOpen?()
    }

    @objc private func tappedDismiss() {
        onDismiss?()
    }
}
