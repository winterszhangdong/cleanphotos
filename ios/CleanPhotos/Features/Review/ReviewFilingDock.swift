import Photos
import SwiftUI

enum ReviewTargetPickerMode: Equatable {
    case selectDefault
    case fileCurrent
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

    /// 竖拖时、以及松手后托盘还停着等照片飞进袋口时都让开，飞入不能叠在胶囊上。
    private var shown: Bool { visible && !motion.verticalDragging && motion.dockHold == nil }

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
/// 托盘和每一格的位置都取自 `ReviewDockGeometry`，飞入落点用的是同一份，不在这里另排版。
/// 松手收进底片袋后托盘停在命中格（`motion.dockHold`），等照片塞进袋口再收。
/// 独立订阅 `ReviewStageMotion`，横拨切袋与过阈值高亮零主视图重算。
struct ReviewFilingDockTray: View {
    let motion: ReviewStageMotion
    let targets: [ReviewDropTarget]
    let isSummary: Bool
    let size: CGSize
    let insets: EdgeInsets
    let locale: Locale
    let pipeline: ThumbnailPipeline
    let assetForId: (String) -> PHAsset?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let idleOpacity: Double = 0.72
    /// 袋里探出的小相片：顶边离格子顶的距离（未选中 / 选中），袋正面盖住下半截。
    private static let printTopIdle: CGFloat = 10
    private static let printTopSelected: CGFloat = 4
    private static let printSide: CGFloat = 34

    private var held: Bool { motion.dockHold != nil }

    private var activeIndex: Int {
        min(max(0, motion.dockHold ?? motion.dockIndex), max(0, targets.count - 1))
    }

    private var visible: Bool {
        !isSummary && (motion.dockShown || held) && !targets.isEmpty
    }

    var body: some View {
        let past = motion.past || held
        let g = ReviewDockGeometry(count: targets.count, screen: size, safeBottom: insets.bottom, landscape: size.width > size.height)
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: ReviewDockGeometry.corner, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [DarkroomColors.tray.opacity(0.95), DarkroomColors.dockTrayLow],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: ReviewDockGeometry.corner, style: .continuous)
                        .strokeBorder(DarkroomColors.rim2, lineWidth: 1)
                )
                .shadow(color: .black.opacity(0.55), radius: 24, y: 10)
                .frame(width: g.trayFrame.width, height: g.trayFrame.height)
                .position(x: g.trayFrame.midX, y: g.trayFrame.midY)
            ForEach(Array(targets.enumerated()), id: \.offset) { idx, target in
                let isSelected = idx == activeIndex
                let frame = g.slotFrame(idx)
                dockSlot(target: target, selected: isSelected, past: past)
                    .frame(width: frame.width, height: frame.height)
                    .compositingGroup()
                    .scaleEffect(isSelected ? (past ? ReviewDockGeometry.scalePast : ReviewDockGeometry.scaleHover) : 1)
                    .offset(y: isSelected ? -(past ? ReviewDockGeometry.liftPast : ReviewDockGeometry.liftHover) : 0)
                    .opacity(isSelected ? 1 : Self.idleOpacity)
                    .animation(reduceMotion ? nil : SpringToken.snappy.animation(), value: activeIndex)
                    .animation(reduceMotion ? nil : SpringToken.snappy.animation(), value: past)
                    .position(x: frame.midX, y: frame.midY)
            }
        }
        .frame(width: size.width, height: size.height)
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

    /// 「收藏」是琥珀；「取消收藏」不是收藏动作，用中性相纸白，不借琥珀。
    private func favoriteSlot(unfavorite: Bool, selected: Bool, past: Bool) -> some View {
        let amber = !unfavorite
        let rimColor: Color = {
            guard selected else { return DarkroomColors.rim2 }
            return amber ? DarkroomColors.amber.opacity(past ? 1 : 0.72) : DarkroomColors.paper.opacity(past ? 0.95 : 0.65)
        }()
        let bgTop = (selected && amber) ? DarkroomColors.dockFavoriteHigh : DarkroomColors.tray2
        let bgBottom = (selected && amber) ? DarkroomColors.dockFavoriteLow : DarkroomColors.tray
        return VStack(spacing: 6) {
            DarkroomIconView(icon: unfavorite ? .star : .starSolid, size: 20)
                .foregroundStyle(amber ? DarkroomColors.amber : DarkroomColors.paper)
            Text(L10n.string(unfavorite ? "dock_unfavorite_short" : "dock_favorite_short", locale: locale))
                .font(DarkroomType.dockSlot)
                .foregroundStyle(selected ? DarkroomColors.paper : DarkroomColors.dim)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .padding(.horizontal, 3)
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
        .shadow(color: (selected && amber) ? DarkroomColors.amber.opacity(past ? 0.35 : 0.16) : .black.opacity(0.3), radius: 10, y: 4)
    }

    private func albumEnvelopeSlot(album: FilingAlbumRef, selected: Bool, past: Bool) -> some View {
        let coverAsset = album.recentIds.first.flatMap(assetForId)
        let tilt = FilmGeometryRules.coverTilt(id: album.recentIds.first ?? album.id)
        let front = ReviewDockGeometry.envelopeFront
        return ZStack(alignment: .top) {
            // 袋内里：从袋口往上露出一截，探出的相片插在它前面
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(DarkroomColors.kraftInside)
                .frame(height: front + 8)
                .frame(maxHeight: .infinity, alignment: .bottom)
            // 探头小相片：整张都在格子里（顶边离格子顶 10 / 选中 4），袋正面盖住下半截。
            if let coverAsset {
                WhitePrint(asset: coverAsset, pipeline: pipeline, width: Self.printSide, height: Self.printSide, tilt: tilt)
                    .padding(.top, selected ? Self.printTopSelected : Self.printTopIdle)
            }
            // 牛皮纸袋正面：上沿就是袋口（飞入按 `ReviewDockGeometry.mouthY` 对准这条线）
            EnvelopeFrontShape(notch: 7, bottomCorner: 4)
                .fill(
                    LinearGradient(
                        colors: [DarkroomColors.kraftHigh, DarkroomColors.kraft],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(height: front)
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
                .overlay(alignment: .bottom) {
                    // 米白纸标签
                    Text(album.title.isEmpty ? "—" : album.title)
                        .font(DarkroomType.dockLabel)
                        .foregroundStyle(DarkroomColors.labelInk)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .truncationMode(.tail)
                        .padding(.horizontal, 2)
                        .frame(maxWidth: .infinity)
                        .frame(height: 20)
                        .background(DarkroomColors.label, in: RoundedRectangle(cornerRadius: 2, style: .continuous))
                        .padding(.horizontal, 3)
                        .padding(.bottom, 7)
                }
                .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .shadow(color: .black.opacity(selected ? 0.55 : 0.3), radius: selected ? 12 : 6, y: 4)
    }

    private func moreSlot(selected: Bool, past: Bool) -> some View {
        VStack(spacing: 6) {
            DarkroomIconView(icon: .more, size: 20)
                .foregroundStyle(selected ? DarkroomColors.paper : DarkroomColors.dim)
            Text(L10n.string("dock_more", locale: locale))
                .font(DarkroomType.dockSlot)
                .foregroundStyle(selected ? DarkroomColors.paper : DarkroomColors.dim)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            DarkroomColors.tray.opacity(selected ? 0.92 : 0.72),
            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(
                    selected ? DarkroomColors.paper.opacity(past ? 1 : 0.6) : DarkroomColors.rim2,
                    style: StrokeStyle(lineWidth: selected ? 1.5 : 1, dash: [4, 3])
                )
        )
    }
}

/// 清理页暗房目标选择面板：点底部胶囊时切换「默认收入」，下滑松手在「更多」时直接「放进相册」。
/// 顶部标题 + 右上「+ 新相册」胶囊（点开在标题下方出输入行，再点收起）；下拉或点暗处关闭。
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
                        newAlbumPill
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .padding(.bottom, 8)

                    if creating {
                        createRow
                    }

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
                    // 琥珀只给「收藏」；「取消收藏」的勾是中性相纸白。
                    DarkroomIconView(icon: .check, size: 18)
                        .foregroundStyle(unfavorite ? DarkroomColors.paper : DarkroomColors.amber)
                }
            }
            .padding(.horizontal, 16)
            .frame(height: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// 右上「+ 新相册」胶囊：点开输入行，正在新建时变「取消」。热区 48pt。
    private var newAlbumPill: some View {
        Button {
            creating.toggle()
            if creating {
                DispatchQueue.main.async { nameFocused = true }
            } else {
                newName = ""
                nameFocused = false
            }
        } label: {
            Text(creating ? FilingCopy.cancel(locale) : L10n.string("dock_new_album", locale: locale))
                .font(DarkroomType.traySwitch)
                .foregroundStyle(DarkroomColors.paper)
                .padding(.horizontal, 12)
                .frame(height: 34)
                .background(DarkroomColors.tray2, in: Capsule())
                .overlay(Capsule().strokeBorder(DarkroomColors.rim2, lineWidth: 1))
                .frame(minHeight: 48)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("review-picker-new-album")
    }

    private var createRow: some View {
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
