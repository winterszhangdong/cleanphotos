import Photos
import SwiftUI
import UIKit

/// 「随机一天」封皮页（风格 A · 35mm 底片灯箱）：
/// - 暗房底色 + 随抽中那天的代表图呼吸切换的模糊环境光；
/// - 眉标「几年前 · 周几 · 城市」（无定位自动省略）+ 里程表日期 + 视频/截图构成明细；
/// - 居中微斜 35mm 胶片条（上下齿孔 + 片边码 + 早/午/晚 3 格实拍，支持左滑抽下一天、右滑退回上一天）；
/// - 底部相纸白「翻开这一天」+ 轻量文字「换一天」，支持左缘右滑返回首页。
struct RandomDayCoverView: View {
    let drawn: RandomDayFlowView.DrawnDay
    let itemsById: [String: PhotoItem]
    let locale: Locale
    let chinese: Bool
    let canGoBack: Bool
    let onOpen: () -> Void
    let onForward: () -> Void
    let onBack: () -> Void
    let onClose: () -> Void

    @EnvironmentObject private var library: PhotoLibraryService
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var glowImage: UIImage?
    @State private var glowSourceId: String?
    @State private var glowToken: ThumbnailToken?
    @State private var stripDragX: CGFloat = 0
    @State private var stripDirection: CGFloat = 1
    @GestureState private var stripDragLive = false

    private var candidate: RandomDayCandidate { drawn.candidate }

    var body: some View {
        GeometryReader { geo in
            let insets = geo.safeAreaInsets
            let size = CGSize(
                width: geo.size.width + insets.leading + insets.trailing,
                height: geo.size.height + insets.top + insets.bottom
            )
            let isLandscape = size.width > size.height

            ZStack {
                DarkroomColors.room

                if let glowImage {
                    Image(uiImage: glowImage)
                        .resizable()
                        .interpolation(.medium)
                        .scaledToFill()
                        .frame(width: size.width, height: size.height)
                        .clipped()
                        .id(glowSourceId ?? "")
                        .transition(.opacity)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }

                VStack(spacing: 0) {
                    topBar
                        .padding(.horizontal, DarkroomDimens.screenSide)
                        .padding(.top, insets.top + 12)

                    centralStage(screenWidth: size.width, compact: isLandscape)

                    bottomButtons(compact: isLandscape)
                        .padding(.horizontal, 20)
                        .padding(.bottom, max(12, insets.bottom + (isLandscape ? 6 : 12)))
                }
                .frame(width: size.width, height: size.height)
            }
            .frame(width: size.width, height: size.height)
            .ignoresSafeArea()
            .onAppear { loadGlow(for: size) }
            .onChange(of: drawn.id) { _, _ in loadGlow(for: size) }
            .onDisappear {
                glowToken?.cancel()
                glowToken = nil
            }
        }
        .edgeSwipeBack(
            enabled: true,
            onBegin: {
                if stripDragX != 0 { stripDragX = 0 }
            },
            onCommit: onClose
        )
        .environment(\.locale, locale)
        .statusBarHidden(false)
    }

    // MARK: - Top Bar & Header

    private var topBar: some View {
        ZStack {
            HStack {
                GlassCircleButton(icon: .back, action: onClose)
                    .accessibilityLabel(Text(L10n.string("cd_back", locale: locale)))
                    .accessibilityIdentifier("random-day-back")
                Spacer()
            }
            Text(RandomDayCopy.coverTag(zh: chinese))
                .font(DarkroomFonts.plexMono(size: 11))
                .tracking(1.6)
                .foregroundStyle(DarkroomColors.paper.opacity(0.56))
                .allowsHitTesting(false)
        }
        .frame(height: 40)
    }

    private var headerBlock: some View {
        let eyebrow = eyebrowText
        let epochDay = Int64(((candidate.date.timeIntervalSince1970 + Double(TimeZone.current.secondsFromGMT())) / 86400).rounded(.down))
        let dateFont = Font.custom("NotoSansSC-SemiBold", size: 28).monospacedDigit()
        let dateString = DateFormatCache.string(candidate.date, format: chinese ? "yyyy年 M月 d日" : "MMM d, yyyy", locale: locale)
        let meta = RandomDayCopy.metaLine(
            total: candidate.totalCount,
            videos: candidate.videoCount,
            screenshots: candidate.screenshotCount,
            zh: chinese
        )
        return VStack(spacing: 0) {
            Text(eyebrow)
                .font(DarkroomFonts.plexMono(size: 12))
                .tracking(1.4)
                .foregroundStyle(DarkroomColors.paper.opacity(0.68))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .frame(minHeight: 18)

            Group {
                if chinese {
                    let year = DateFormatCache.string(candidate.date, format: "yyyy", locale: locale)
                    let month = DateFormatCache.string(candidate.date, format: "M", locale: locale)
                    let day = DateFormatCache.string(candidate.date, format: "d", locale: locale)
                    HStack(spacing: 0) {
                        odometerDatePart(year, epochDay: epochDay, font: dateFont)
                        dateSeparator("年 ", font: dateFont)
                        odometerDatePart(month, epochDay: epochDay, font: dateFont)
                        dateSeparator("月 ", font: dateFont)
                        odometerDatePart(day, epochDay: epochDay, font: dateFont)
                        dateSeparator("日", font: dateFont)
                    }
                } else {
                    let month = DateFormatCache.string(candidate.date, format: "MMM", locale: locale)
                    let day = DateFormatCache.string(candidate.date, format: "d", locale: locale)
                    let year = DateFormatCache.string(candidate.date, format: "yyyy", locale: locale)
                    HStack(spacing: 0) {
                        odometerDatePart(month, epochDay: epochDay, font: dateFont)
                        dateSeparator(" ", font: dateFont)
                        odometerDatePart(day, epochDay: epochDay, font: dateFont)
                        dateSeparator(", ", font: dateFont)
                        odometerDatePart(year, epochDay: epochDay, font: dateFont)
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(dateString))
            .accessibilityIdentifier("random-day-date")
            .padding(.top, 6)

            Text(meta)
                .font(DarkroomFonts.plexMono(size: 11.5))
                .foregroundStyle(DarkroomColors.paper.opacity(0.62))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .padding(.top, 8)
                .accessibilityIdentifier("random-day-meta")
        }
        .multilineTextAlignment(.center)
        .transaction { $0.animation = nil }
    }

    private func odometerDatePart(_ text: String, epochDay: Int64, font: Font) -> some View {
        OdometerText(
            value: epochDay,
            text: text,
            font: font,
            color: DarkroomColors.paper,
            tracking: -0.4,
            rolls: !reduceMotion
        )
    }

    private func dateSeparator(_ text: String, font: Font) -> some View {
        Text(text)
            .font(font)
            .tracking(-0.4)
            .foregroundStyle(DarkroomColors.paper)
    }

    private var eyebrowText: String {
        let age = RandomDayRules.relativeAge(from: candidate.date, to: Date(), chinese: chinese)
        let weekday = DateFormatCache.string(candidate.date, format: "EEE", locale: locale)
        if let place = drawn.place?.localized(zh: chinese), !place.isEmpty {
            return "\(age) · \(weekday) · \(place)"
        }
        return "\(age) · \(weekday)"
    }

    // MARK: - 35mm Film Strip Lightbox

    private func centralStage(screenWidth: CGFloat, compact: Bool) -> some View {
        VStack(spacing: 0) {
            Spacer(minLength: compact ? 8 : 20)

            headerBlock
                .padding(.horizontal, 24)

            Spacer(minLength: compact ? 10 : 22)

            filmStripStage(screenWidth: screenWidth, compact: compact)

            Text(RandomDayCopy.hint(canGoBack: canGoBack, zh: chinese))
                .font(Font.custom("NotoSansSC-Regular", size: 11.5))
                .foregroundStyle(DarkroomColors.paper.opacity(0.48))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
                .padding(.top, compact ? 10 : 18)

            Spacer(minLength: compact ? 10 : 24)
        }
        .frame(width: screenWidth)
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 10, coordinateSpace: .global)
                .updating($stripDragLive) { _, live, _ in live = true }
                .onChanged { value in
                    guard value.startLocation.x > EdgeSwipeBackRules.edgeWidth else { return }
                    let dx = value.translation.width
                    if dx > 0 {
                        if canGoBack {
                            if stripDirection != -1 { stripDirection = -1 }
                            stripDragX = dx
                        } else {
                            stripDragX = ReviewMath.edgeResistance(dx, length: screenWidth * 0.18)
                        }
                    } else {
                        if stripDirection != 1 { stripDirection = 1 }
                        stripDragX = dx
                    }
                }
                .onEnded { value in
                    guard value.startLocation.x > EdgeSwipeBackRules.edgeWidth else {
                        if stripDragX != 0 {
                            withAnimation(reduceMotion ? nil : DarkroomMotion.settle) { stripDragX = 0 }
                        }
                        return
                    }
                    let dx = value.translation.width
                    let dy = value.translation.height
                    let vx = value.velocity.width
                    let horizontal = abs(dx) >= abs(dy) * 0.7 || abs(vx) > 500
                    if horizontal && (dx < -56 || vx < -500) {
                        triggerStep(direction: 1)
                    } else if horizontal && canGoBack && (dx > 56 || vx > 500) {
                        triggerStep(direction: -1)
                    } else {
                        withAnimation(reduceMotion ? nil : DarkroomMotion.settle) {
                            stripDragX = 0
                        }
                    }
                }
        )
        .onChange(of: stripDragLive) { _, live in
            if !live {
                DispatchQueue.main.async {
                    if stripDragX != 0 {
                        withAnimation(reduceMotion ? nil : DarkroomMotion.settle) {
                            stripDragX = 0
                        }
                    }
                }
            }
        }
    }

    private func filmStripStage(screenWidth: CGFloat, compact: Bool) -> some View {
        let stripWidth = screenWidth + 32
        let edgeCodeLeft = "CP 400 · " + DateFormatCache.string(candidate.date, format: "yyyy.MM.dd", locale: locale)
        let expStr = candidate.totalCount < 10 ? "0\(candidate.totalCount)" : "\(candidate.totalCount)"
        let edgeCodeRight = "▸01 — ▸\(expStr) EXP"
        let coverItems: [PhotoItem?] = (0..<3).map { idx in
            guard candidate.coverPhotoIds.indices.contains(idx) else { return nil }
            return itemsById[candidate.coverPhotoIds[idx]]
        }

        return ZStack {
            // 灯箱背光柔晕：不引新色，用相纸微光衬出底片通透感
            Capsule()
                .fill(DarkroomColors.paper.opacity(0.08))
                .frame(width: screenWidth * 0.88, height: compact ? 108 : 138)
                .blur(radius: 32)
                .allowsHitTesting(false)

            ZStack {
                filmStripCard(
                    width: stripWidth,
                    edgeLeft: edgeCodeLeft,
                    edgeRight: edgeCodeRight,
                    frames: coverItems,
                    compact: compact
                )
                .id(drawn.id)
                .transition(reduceMotion ? .identity : .asymmetric(
                    insertion: .offset(x: stripDirection * screenWidth * 0.52).combined(with: .opacity),
                    removal: .offset(x: -stripDirection * screenWidth * 0.52).combined(with: .opacity)
                ))
            }
            .offset(x: stripDragX)
            .rotationEffect(.degrees(-1.6 + Double(stripDragX / max(1, screenWidth)) * 2.2))
        }
        .frame(width: screenWidth, height: compact ? 156 : 194)
        .clipped()
    }

    private func filmStripCard(width: CGFloat, edgeLeft: String, edgeRight: String, frames: [PhotoItem?], compact: Bool) -> some View {
        let holeCount = 12
        let sidePad: CGFloat = 18
        let frameSpacing: CGFloat = 7
        let innerWidth = max(120, width - sidePad * 2)
        let frameWidth = (innerWidth - frameSpacing * 2) / 3
        let frameHeight = compact ? frameWidth * 0.68 : frameWidth * 0.75

        return VStack(spacing: 0) {
            sprocketRow(count: holeCount)
                .padding(.horizontal, 16)
                .padding(.top, 7)

            HStack {
                Text(edgeLeft)
                Spacer()
                Text(edgeRight)
            }
            .font(DarkroomFonts.plexMono(size: 8.5))
            .tracking(1.1)
            .foregroundStyle(DarkroomColors.filmEdgeText)
            .padding(.horizontal, sidePad + 2)
            .padding(.top, 5)
            .padding(.bottom, 5)

            HStack(spacing: frameSpacing) {
                ForEach(0..<3, id: \.self) { idx in
                    let item = frames[idx]
                    FilmCoverFrameView(
                        item: item,
                        timeText: item.map { DateFormatCache.string($0.creationDate, format: "HH:mm", locale: locale) },
                        durationText: item.flatMap { $0.isVideo && $0.duration > 0 ? ScopeRules.formatDuration(seconds: $0.duration) : nil },
                        frameSize: CGSize(width: frameWidth, height: frameHeight)
                    )
                }
            }
            .padding(.horizontal, sidePad)

            sprocketRow(count: holeCount)
                .padding(.horizontal, 16)
                .padding(.top, 7)
                .padding(.bottom, 7)
        }
        .frame(width: width)
        .background(DarkroomColors.film)
        .overlay(
            Rectangle()
                .strokeBorder(DarkroomColors.rim, lineWidth: 0.75)
        )
        .shadow(color: .black.opacity(0.68), radius: 24, y: 14)
    }

    private func sprocketRow(count: Int) -> some View {
        HStack(spacing: 0) {
            ForEach(0..<count, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(DarkroomColors.paper.opacity(0.14))
                    .frame(width: 9, height: 5.5)
                if i < count - 1 {
                    Spacer(minLength: 4)
                }
            }
        }
    }

    // MARK: - Bottom Actions

    private func bottomButtons(compact: Bool) -> some View {
        VStack(spacing: compact ? 4 : 8) {
            Button(action: onOpen) {
                HStack(spacing: 6) {
                    Text(RandomDayCopy.openDay(zh: chinese))
                        .font(Font.custom("NotoSansSC-SemiBold", size: 15))
                    DarkroomIconView(icon: .arrow, size: 17)
                }
                .foregroundStyle(DarkroomColors.room)
                .frame(maxWidth: .infinity)
                .frame(height: compact ? 46 : 52)
                .background(DarkroomColors.paper, in: Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("random-day-open")

            Button { triggerStep(direction: 1) } label: {
                HStack(spacing: 5) {
                    DarkroomIconView(icon: .dice, size: 14)
                    Text(RandomDayCopy.anotherDay(zh: chinese))
                        .font(Font.custom("NotoSansSC-Regular", size: 13))
                }
                .foregroundStyle(DarkroomColors.paper.opacity(0.68))
                .padding(.horizontal, 20)
                .frame(minHeight: compact ? 38 : 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("random-day-shuffle")
        }
    }

    // MARK: - Actions & Glow

    private func triggerStep(direction: CGFloat) {
        ReviewHaptics.tick()
        let action = direction > 0 ? onForward : onBack
        if reduceMotion {
            stripDirection = direction
            stripDragX = 0
            action()
            return
        }
        if stripDirection != direction {
            var tx = Transaction(animation: nil)
            tx.disablesAnimations = true
            withTransaction(tx) {
                stripDirection = direction
            }
            Task { @MainActor in
                withAnimation(DarkroomMotion.settle) {
                    stripDragX = 0
                    action()
                }
            }
        } else {
            withAnimation(DarkroomMotion.settle) {
                stripDragX = 0
                action()
            }
        }
    }

    private func loadGlow(for pageSize: CGSize) {
        glowToken?.cancel()
        glowToken = nil
        guard let glowId = candidate.glowPhotoId,
              let asset = (itemsById[glowId] ?? library.allById[glowId])?.asset else {
            setGlowImage(nil, id: nil)
            return
        }
        let targetSize = CGSize(width: max(1, pageSize.width), height: max(1, pageSize.height))
        if let thumb = library.thumbnails.cached(id: glowId, side: 120, style: .normal) {
            renderGlow(from: thumb, id: glowId, targetSize: targetSize)
            return
        }
        glowToken = library.thumbnails.request(asset: asset, side: 120, style: .normal) { img, degraded in
            guard !degraded || glowSourceId != glowId else { return }
            renderGlow(from: img, id: glowId, targetSize: targetSize)
        }
    }

    private func renderGlow(from thumb: UIImage, id: String, targetSize: CGSize) {
        DispatchQueue.global(qos: .utility).async {
            let rendered = ReviewImageStore.makeGlow(thumb, page: targetSize, saturation: 1.25, brightness: 0.36) ?? thumb
            DispatchQueue.main.async {
                guard self.candidate.glowPhotoId == id else { return }
                self.setGlowImage(rendered, id: id)
            }
        }
    }

    private func setGlowImage(_ img: UIImage?, id: String?) {
        if reduceMotion {
            glowSourceId = id
            glowImage = img
        } else {
            withAnimation(DarkroomMotion.standard) {
                glowSourceId = id
                glowImage = img
            }
        }
    }
}

/// 35mm 胶片条里的单个相框。空槽画暗房未曝光底片框，保持胶片比例完整。
private struct FilmCoverFrameView: View {
    let item: PhotoItem?
    let timeText: String?
    let durationText: String?
    let frameSize: CGSize

    @EnvironmentObject private var library: PhotoLibraryService
    @State private var image: UIImage?
    @State private var token: ThumbnailToken?
    @State private var loadedId: String?

    var body: some View {
        ZStack {
            if let item {
                DarkroomColors.tileFill
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: frameSize.width, height: frameSize.height)
                        .clipped()
                        .accessibilityHidden(true)
                }
                LinearGradient(
                    colors: [.clear, Color.black.opacity(0.55)],
                    startPoint: .center,
                    endPoint: .bottom
                )
                .allowsHitTesting(false)

                VStack {
                    if let durationText {
                        HStack {
                            Spacer()
                            Text(durationText)
                                .font(DarkroomFonts.plexMono(size: 8.5))
                                .foregroundStyle(DarkroomColors.paper.opacity(0.92))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(DarkroomColors.room.opacity(0.72), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                                .padding(5)
                        }
                    }
                    Spacer()
                    if let timeText {
                        HStack {
                            Text(timeText)
                                .font(DarkroomFonts.plexMono(size: 9))
                                .foregroundStyle(DarkroomColors.paper.opacity(0.88))
                                .shadow(color: .black.opacity(0.85), radius: 3, y: 1)
                            Spacer()
                        }
                        .padding(.horizontal, 6)
                        .padding(.bottom, 5)
                    }
                }
                .allowsHitTesting(false)
                .task(id: item.id) { load(item) }
            } else {
                DarkroomColors.tray.opacity(0.55)
            }
        }
        .frame(width: frameSize.width, height: frameSize.height)
        .clipShape(RoundedRectangle(cornerRadius: 2.5, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                .strokeBorder(DarkroomColors.rim, lineWidth: 0.6)
        )
        .onDisappear {
            token?.cancel()
            token = nil
        }
    }

    private func load(_ item: PhotoItem) {
        if loadedId == item.id, image != nil { return }
        token?.cancel()
        loadedId = item.id
        let side = max(frameSize.width, 160)
        if let hit = library.thumbnails.cached(id: item.id, side: side, style: .normal) {
            image = hit
            return
        }
        image = nil
        token = library.thumbnails.request(asset: item.asset, side: side, style: .normal) { img, _ in
            guard loadedId == item.id else { return }
            image = img
        }
    }
}
