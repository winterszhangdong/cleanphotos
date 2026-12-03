import Photos
import SwiftUI

enum ReviewTargetPickerMode: Equatable {
    case selectDefault
    case fileCurrent
}

enum ReviewDockLayout {
    static let slotHeight: CGFloat = 74
    static let slotMaxWidth: CGFloat = 68
    static let slotSpacing: CGFloat = 8

    /// 计算第 `index` 个底片袋槽位相对屏幕中心的坐标，让松手飞入落到对应槽位上。
    static func slotTarget(index: Int, count: Int, size: CGSize, insets: EdgeInsets) -> CGPoint {
        let safeCount = max(1, count)
        let clamped = min(max(0, index), safeCount - 1)
        let sidePad: CGFloat = 16
        let availW = max(1, size.width - sidePad * 2)
        let slotW = min(slotMaxWidth, (availW - slotSpacing * CGFloat(safeCount - 1)) / CGFloat(safeCount))
        let totalW = slotW * CGFloat(safeCount) + slotSpacing * CGFloat(safeCount - 1)
        let startX = -totalW / 2 + slotW / 2
        let x = startX + CGFloat(clamped) * (slotW + slotSpacing)
        let bottomPad = insets.bottom + (size.width > size.height ? 12 : 24)
        let y = size.height / 2 - bottomPad - slotHeight / 2
        return CGPoint(x: x, y: y)
    }
}

/// 清理页底部常驻目标胶囊：仅展示「图标 + 目标名 + ⌄」，无教学提示文案。
/// 独立订阅 `ReviewStageMotion`，竖拖时自己淡出，不让 `ReviewView` 整页重算。
struct ReviewTargetPillHost: View {
    let motion: ReviewStageMotion
    let target: ReviewDropTarget
    let visible: Bool
    let locale: Locale
    let onTap: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var shown: Bool { visible && !motion.verticalDragging }

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 6) {
                leadingIcon
                Text(label)
                    .font(Font.custom("NotoSansSC-Medium", size: 13))
                    .foregroundStyle(DarkroomColors.paper)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: 168, alignment: .leading)
                    .fixedSize(horizontal: true, vertical: false)
                DarkroomIconView(icon: .chevron, size: 12)
                    .foregroundStyle(DarkroomColors.dim)
                    .rotationEffect(.degrees(90))
            }
            .padding(.leading, 12)
            .padding(.trailing, 10)
            .frame(height: 36)
            .background {
                Capsule()
                    .fill(DarkroomColors.glass)
                    .background { DarkroomBlurBackdrop().clipShape(Capsule()) }
                    .overlay(Capsule().strokeBorder(DarkroomColors.glassRim, lineWidth: 1))
                    .shadow(color: .black.opacity(0.32), radius: 12, y: 6)
            }
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(shown ? 1 : 0)
        .allowsHitTesting(shown)
        .accessibilityHidden(!shown)
        .accessibilityIdentifier("review-target-pill")
        .animation(
            reduceMotion ? nil : .timingCurve(0.2, 0, 0, 1, duration: shown ? DarkroomMotion.short : DarkroomMotion.micro),
            value: shown
        )
    }

    @ViewBuilder
    private var leadingIcon: some View {
        switch target {
        case .favorite:
            DarkroomIconView(icon: .starSolid, size: 14)
                .foregroundStyle(DarkroomColors.amber)
        case .unfavorite:
            DarkroomIconView(icon: .star, size: 14)
                .foregroundStyle(DarkroomColors.paper.opacity(0.85))
        case .album:
            MiniKraftIcon()
        case .more:
            DarkroomIconView(icon: .more, size: 14)
                .foregroundStyle(DarkroomColors.paper)
        }
    }

    private var label: String {
        switch target {
        case .favorite: return L10n.string("dock_favorite_short", locale: locale)
        case .unfavorite: return L10n.string("dock_unfavorite_short", locale: locale)
        case .album(let album): return album.title.isEmpty ? "—" : album.title
        case .more: return L10n.string("dock_more", locale: locale)
        }
    }
}

/// 胶囊与列表中用的迷你牛皮纸袋图标（14×12）。
private struct MiniKraftIcon: View {
    var body: some View {
        ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(DarkroomColors.kraftInside)
                .frame(width: 14, height: 12)
            EnvelopeFrontShape(notch: 3, bottomCorner: 2)
                .fill(
                    LinearGradient(
                        colors: [DarkroomColors.kraftHigh, DarkroomColors.kraft],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 14, height: 10)
            RoundedRectangle(cornerRadius: 0.75, style: .continuous)
                .fill(DarkroomColors.label)
                .frame(width: 8, height: 3)
                .padding(.bottom, 2)
        }
        .frame(width: 14, height: 12)
        .accessibilityHidden(true)
    }
}

/// 下滑 > 24pt 浮出的底部底片袋托盘（0 号收藏/取消收藏 + 最多 3 只牛皮纸相册袋 + 更多）。
/// 不配提示文字：命中格上浮、放大；过阈值再多抬一点、描边提亮（配合触感），落点只靠格子本身表达。
/// 独立订阅 `ReviewStageMotion`，横拨切袋与过阈值高亮零主视图重算。
struct ReviewFilingDockTray: View {
    let motion: ReviewStageMotion
    let targets: [ReviewDropTarget]
    let isSummary: Bool
    let insets: EdgeInsets
    let landscape: Bool
    let locale: Locale
    let pipeline: ThumbnailPipeline
    let assetForId: (String) -> PHAsset?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 命中格上浮与放大：悬停一档，过阈值再抬一档。托盘上方留白 `padTop` 要容得下过阈值那一档。
    private static let liftHover: CGFloat = 6
    private static let liftPast: CGFloat = 10
    private static let scaleHover: CGFloat = 1.04
    private static let scalePast: CGFloat = 1.08
    private static let idleOpacity: Double = 0.72
    private static let padTop: CGFloat = 16
    private static let padBottom: CGFloat = 12

    private var activeIndex: Int {
        min(max(0, motion.dockIndex), max(0, targets.count - 1))
    }

    private var visible: Bool {
        !isSummary && motion.dockShown && !targets.isEmpty
    }

    var body: some View {
        let past = motion.past
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            HStack(spacing: ReviewDockLayout.slotSpacing) {
                ForEach(Array(targets.enumerated()), id: \.offset) { idx, target in
                    let isSelected = idx == activeIndex
                    dockSlot(target: target, selected: isSelected, past: past)
                        .frame(maxWidth: ReviewDockLayout.slotMaxWidth)
                        .frame(height: ReviewDockLayout.slotHeight)
                        .compositingGroup()
                        .scaleEffect(isSelected ? (past ? Self.scalePast : Self.scaleHover) : 1)
                        .offset(y: isSelected ? -(past ? Self.liftPast : Self.liftHover) : 0)
                        .opacity(isSelected ? 1 : Self.idleOpacity)
                        .animation(reduceMotion ? nil : SpringToken.snappy.animation(), value: activeIndex)
                        .animation(reduceMotion ? nil : SpringToken.snappy.animation(), value: past)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, Self.padTop)
            .padding(.bottom, Self.padBottom)
            .background {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [DarkroomColors.tray.opacity(0.95), Color(red: 0x14/255, green: 0x12/255, blue: 0x10/255).opacity(0.97)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .strokeBorder(DarkroomColors.rim2, lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.55), radius: 24, y: 10)
            }
            .padding(.horizontal, landscape ? 64 : 12)
            .padding(.bottom, insets.bottom + (landscape ? 10 : 14))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .opacity(visible ? 1 : 0)
        .offset(y: visible ? 0 : 28)
        .animation(
            reduceMotion ? nil : (visible ? SpringToken.snappy.animation() : .timingCurve(0.2, 0, 0, 1, duration: DarkroomMotion.micro)),
            value: visible
        )
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func dockSlot(target: ReviewDropTarget, selected: Bool, past: Bool) -> some View {
        switch target {
        case .favorite:
            favoriteSlot(unfavorite: false, selected: selected, past: past)
        case .unfavorite:
            favoriteSlot(unfavorite: true, selected: selected, past: past)
        case .album(let album):
            albumEnvelopeSlot(album: album, selected: selected, past: past)
        case .more:
            moreSlot(selected: selected, past: past)
        }
    }

    private func favoriteSlot(unfavorite: Bool, selected: Bool, past: Bool) -> some View {
        let rimColor: Color = {
            if selected {
                return unfavorite ? DarkroomColors.paper.opacity(0.85) : DarkroomColors.amber.opacity(past ? 1 : 0.72)
            }
            return DarkroomColors.rim2
        }()
        let bgTop = (selected && !unfavorite)
            ? Color(red: 0x2B/255, green: 0x23/255, blue: 0x18/255)
            : DarkroomColors.tray2
        let bgBottom = (selected && !unfavorite)
            ? Color(red: 0x1E/255, green: 0x19/255, blue: 0x12/255)
            : DarkroomColors.tray
        return VStack(spacing: 6) {
            DarkroomIconView(icon: unfavorite ? .star : .starSolid, size: 20)
                .foregroundStyle(unfavorite ? DarkroomColors.paper : DarkroomColors.amber)
            Text(L10n.string(unfavorite ? "dock_unfavorite_short" : "dock_favorite_short", locale: locale))
                .font(Font.custom("NotoSansSC-Medium", size: 10.5))
                .foregroundStyle(selected ? DarkroomColors.paper : DarkroomColors.dim)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            LinearGradient(colors: [bgTop, bgBottom], startPoint: .top, endPoint: .bottom),
            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(rimColor, lineWidth: selected ? 1.5 : 1)
        )
        .shadow(color: (selected && !unfavorite) ? DarkroomColors.amber.opacity(past ? 0.35 : 0.16) : .black.opacity(0.3), radius: 10, y: 4)
    }

    private func albumEnvelopeSlot(album: FilingAlbumRef, selected: Bool, past: Bool) -> some View {
        let coverAsset = album.recentIds.first.flatMap(assetForId)
        let tilt = FilmGeometryRules.coverTilt(id: album.recentIds.first ?? album.id)
        return ZStack(alignment: .bottom) {
            // 袋内里
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(DarkroomColors.kraftInside)
                .frame(height: 60)
            // 探头小照片：顶边留在槽位框内（未选中离顶 10pt、选中 4pt），袋正面盖住下半截，与安卓同一比例。
            if let coverAsset {
                WhitePrint(asset: coverAsset, pipeline: pipeline, width: 34, height: 34, tilt: tilt)
                    .offset(y: selected ? -36 : -30)
            }
            // 牛皮纸袋正面
            EnvelopeFrontShape(notch: 7, bottomCorner: 4)
                .fill(
                    LinearGradient(
                        colors: [DarkroomColors.kraftHigh, DarkroomColors.kraft],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(height: 52)
                .overlay(alignment: .top) {
                    EnvelopeTopHighlightShape(notch: 7)
                        .stroke(DarkroomColors.paper.opacity(selected ? 0.38 : 0.18), lineWidth: 1)
                }
                .overlay {
                    if selected {
                        EnvelopeFrontShape(notch: 7, bottomCorner: 4)
                            .stroke(DarkroomColors.label.opacity(past ? 0.9 : 0.55), lineWidth: 1.2)
                    }
                }
            // 米白纸标签
            Text(album.title.isEmpty ? "—" : album.title)
                .font(Font.custom("NotoSansSC-Medium", size: 10))
                .foregroundStyle(DarkroomColors.labelInk)
                .lineLimit(1)
                .truncationMode(.tail)
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity)
                .frame(height: 18)
                .background(DarkroomColors.label, in: RoundedRectangle(cornerRadius: 2, style: .continuous))
                .padding(.horizontal, 5)
                .padding(.bottom, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .shadow(color: .black.opacity(selected ? 0.55 : 0.3), radius: selected ? 12 : 6, y: 4)
    }

    private func moreSlot(selected: Bool, past: Bool) -> some View {
        VStack(spacing: 6) {
            DarkroomIconView(icon: .more, size: 20)
                .foregroundStyle(selected ? DarkroomColors.paper : DarkroomColors.dim)
            Text(L10n.string("dock_more", locale: locale))
                .font(Font.custom("NotoSansSC-Medium", size: 10.5))
                .foregroundStyle(selected ? DarkroomColors.paper : DarkroomColors.dim)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            DarkroomColors.tray.opacity(selected ? 0.92 : 0.72),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    selected ? DarkroomColors.paper.opacity(past ? 0.95 : 0.65) : DarkroomColors.rim2,
                    style: StrokeStyle(lineWidth: selected ? 1.5 : 1, dash: [4, 3])
                )
        )
    }
}

/// 清理页暗房目标选择面板：点底部胶囊时切换「默认放入」，下滑松手在「更多」时直接「放进相册」。
struct ReviewTargetPickerSheet: View {
    let mode: ReviewTargetPickerMode
    let scope: ReviewScope
    let defaultTarget: ReviewDropTarget
    let albums: [FilingAlbumRef]
    let locale: Locale
    let pipeline: ThumbnailPipeline
    let assetForId: (String) -> PHAsset?
    let onSelectTarget: (ReviewDropTarget) -> Void
    let onCreateAlbum: (String) -> Void
    let onDismiss: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var query = ""
    @State private var creating = false
    @State private var newName = ""
    @State private var keyboard: CGFloat = 0
    @State private var pull: CGFloat = 0
    @FocusState private var nameFocused: Bool

    private var filtered: [FilingAlbumRef] { AlbumSearch.filter(albums, query: query) }
    private var sanitizedNew: String { AlbumNameRules.sanitize(newName).trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canCreate: Bool { AlbumNameRules.isValid(sanitizedNew) }
    private var matchingExisting: FilingAlbumRef? { AlbumNameRules.existing(name: sanitizedNew, albums: albums) }

    var body: some View {
        GeometryReader { geo in
            let maxH = min(geo.size.height * 0.68, 520)
            let lift = min(keyboard, max(0, geo.size.height - maxH - geo.safeAreaInsets.top - 24))
            ZStack(alignment: .bottom) {
                DarkroomColors.room.opacity(0.62)
                    .ignoresSafeArea()
                    .onTapGesture { onDismiss() }

                VStack(spacing: 0) {
                    Capsule()
                        .fill(DarkroomColors.rim2)
                        .frame(width: 32, height: 4)
                        .padding(.top, 8)

                    HStack {
                        Text(L10n.string(mode == .selectDefault ? "dock_default_title" : "dock_file_into_title", locale: locale))
                            .font(DarkroomType.trayTitle)
                            .foregroundStyle(DarkroomColors.paper)
                        Spacer()
                        Button(action: onDismiss) {
                            DarkroomIconView(icon: .close, size: 16)
                                .foregroundStyle(DarkroomColors.dim)
                                .frame(width: 36, height: 36)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.leading, 16)
                    .padding(.trailing, 8)
                    .padding(.top, 10)
                    .padding(.bottom, 8)

                    if albums.count > 6 {
                        searchField
                            .padding(.horizontal, 16)
                            .padding(.bottom, 8)
                    }

                    ScrollView {
                        LazyVStack(spacing: 0) {
                            if mode == .selectDefault {
                                let first = ReviewDropTarget.first(for: scope)
                                favoriteRow(target: first, selected: defaultTarget == first)
                            }
                            createRow
                            ForEach(filtered, id: \.id) { album in
                                let isSelected = mode == .selectDefault && defaultTarget == .album(album)
                                albumRow(album: album, selected: isSelected)
                            }
                        }
                        .padding(.bottom, max(geo.safeAreaInsets.bottom, 16) + 8)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(maxHeight: maxH)
                .background {
                    UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24)
                        .fill(DarkroomColors.tray)
                        .ignoresSafeArea(edges: .bottom)
                }
                .overlay {
                    UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24)
                        .strokeBorder(DarkroomColors.rim2, lineWidth: 1)
                        .ignoresSafeArea(edges: .bottom)
                }
                .offset(y: max(0, pull) - lift)
                .gesture(
                    DragGesture()
                        .onChanged { pull = max(0, $0.translation.height) }
                        .onEnded { v in
                            if v.translation.height > 90 { onDismiss() }
                            else { withAnimation(reduceMotion ? nil : SpringToken.settle.animation()) { pull = 0 } }
                        }
                )
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
            guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
            keyboard = max(0, UIScreen.main.bounds.height - frame.minY)
        }
        .accessibilityIdentifier("review-target-picker")
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            DarkroomIconView(icon: .search, size: 16).foregroundStyle(DarkroomColors.dim)
            TextField(FilingCopy.searchHint(locale), text: $query)
                .font(DarkroomType.body)
                .foregroundStyle(DarkroomColors.paper)
            if !query.isEmpty {
                Button { query = "" } label: {
                    DarkroomIconView(icon: .close, size: 14).foregroundStyle(DarkroomColors.dim)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 40)
        .background(DarkroomColors.tray2, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func favoriteRow(target: ReviewDropTarget, selected: Bool) -> some View {
        let unfavorite = target == .unfavorite
        return Button { onSelectTarget(target) } label: {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(DarkroomColors.tray2)
                        .frame(width: 40, height: 40)
                    DarkroomIconView(icon: unfavorite ? .star : .starSolid, size: 18)
                        .foregroundStyle(unfavorite ? DarkroomColors.paper : DarkroomColors.amber)
                }
                Text(L10n.string(unfavorite ? "dock_unfavorite_short" : "dock_favorite_short", locale: locale))
                    .font(Font.custom("NotoSansSC-Medium", size: 15))
                    .foregroundStyle(DarkroomColors.paper)
                Spacer()
                if selected {
                    DarkroomIconView(icon: .check, size: 18)
                        .foregroundStyle(DarkroomColors.amber)
                }
            }
            .padding(.horizontal, 16)
            .frame(height: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var createRow: some View {
        if creating {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    TextField(FilingCopy.albumPlaceholder(locale), text: $newName)
                        .font(DarkroomType.body)
                        .foregroundStyle(DarkroomColors.paper)
                        .focused($nameFocused)
                        .submitLabel(.done)
                        .onSubmit { submitCreate() }
                        .onChange(of: newName) { _, val in
                            let clean = AlbumNameRules.sanitize(val)
                            if clean != val { newName = clean }
                        }
                        .padding(.horizontal, 14)
                        .frame(height: 40)
                        .background(DarkroomColors.tray2, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                    Button { submitCreate() } label: {
                        Text(FilingCopy.putIn(locale))
                            .font(Font.custom("NotoSansSC-SemiBold", size: 13))
                            .foregroundStyle(canCreate ? DarkroomColors.room : DarkroomColors.disabledButtonText)
                            .padding(.horizontal, 16)
                            .frame(height: 40)
                            .background(canCreate ? DarkroomColors.paper : DarkroomColors.disabledButtonFill, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(!canCreate)
                }
                if matchingExisting != nil {
                    Text(FilingCopy.mergeHint(locale))
                        .font(DarkroomType.dayMeta)
                        .foregroundStyle(DarkroomColors.dim)
                        .padding(.leading, 4)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        } else {
            Button {
                creating = true
                DispatchQueue.main.async { nameFocused = true }
            } label: {
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(DarkroomColors.rim2, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                            .frame(width: 40, height: 40)
                        DarkroomIconView(icon: .plus, size: 18)
                            .foregroundStyle(DarkroomColors.paper)
                    }
                    Text(L10n.string("dock_new_album", locale: locale))
                        .font(Font.custom("NotoSansSC-Medium", size: 15))
                        .foregroundStyle(DarkroomColors.paper)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .frame(height: 56)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("review-picker-new-album")
        }
    }

    private func albumRow(album: FilingAlbumRef, selected: Bool) -> some View {
        let cover = album.recentIds.first.flatMap(assetForId)
        return Button { onSelectTarget(.album(album)) } label: {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(DarkroomColors.kraftInside)
                        .frame(width: 40, height: 40)
                    if let cover {
                        PipelineImage(asset: cover, side: 40, pipeline: pipeline)
                            .frame(width: 40, height: 40)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    } else {
                        MiniKraftIcon()
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(album.title.isEmpty ? "—" : album.title)
                        .font(Font.custom("NotoSansSC-Medium", size: 15))
                        .foregroundStyle(DarkroomColors.paper)
                        .lineLimit(1)
                    Text(FilingCopy.albumCount(album.count, locale: locale))
                        .font(DarkroomType.dayMeta)
                        .foregroundStyle(DarkroomColors.dim)
                }
                Spacer()
                if selected {
                    DarkroomIconView(icon: .check, size: 18)
                        .foregroundStyle(DarkroomColors.kraftHigh)
                }
            }
            .padding(.horizontal, 16)
            .frame(height: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func submitCreate() {
        guard canCreate else { return }
        if let existing = matchingExisting {
            onSelectTarget(.album(existing))
        } else {
            onCreateAlbum(sanitizedNew)
        }
    }
}
