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
    let filmDays: [RandomDayFlowView.DrawnDay]
    let filmIndex: Int
    let itemsById: [String: PhotoItem]
    let locale: Locale
    let chinese: Bool
    let onOpen: () -> Void
    let onForward: () -> Void
    let onBack: () -> Void
    let onClose: () -> Void
    let edgeBackEnabled: Bool

    @EnvironmentObject private var library: PhotoLibraryService
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct GlowLayer: Identifiable {
        let id = UUID()
        let requestID: UUID
        let image: UIImage?
    }

    @State private var glowLayers: [GlowLayer] = []
    @State private var glowRequestID = UUID()
    @State private var glowToken: ThumbnailToken?
    @State private var stripMotion = ReviewDragModel()
    @State private var stripDragBase: CGFloat?
    // 封皮只保存控制器引用，逐帧位移由侧滑层订阅。
    @State private var edgeBack = EdgeSwipeBackController()
    @GestureState private var stripDragLive = false

    private var candidate: RandomDayCandidate { drawn.candidate }
    private var canGoBack: Bool { filmIndex > 0 }
    private static let stripOverhang: CGFloat = 32
    private static let stripGap: CGFloat = 8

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

                ambientGlow(size: size)

                VStack(spacing: 0) {
                    topBar(screenWidth: size.width)
                        .padding(.horizontal, DarkroomDimens.screenSide)
                        .padding(.top, insets.top + 12)

                    centralStage(screenWidth: size.width, compact: isLandscape)

                    bottomButtons(compact: isLandscape, pitch: filmPitch(size.width))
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
                stripMotion.stop()
                glowRequestID = UUID()
                glowToken?.cancel()
                glowToken = nil
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityHidden(!edgeBackEnabled)
        .allowsHitTesting(edgeBackEnabled)
        .edgeSwipeBack(
            controller: edgeBack,
            enabled: edgeBackEnabled,
            onBegin: {
                stripDragBase = nil
                stripMotion.set(0)
            },
            onCommit: onClose
        )
        .environment(\.locale, locale)
        .statusBarHidden(false)
    }

    // MARK: - Top Bar & Header

    private func topBar(screenWidth: CGFloat) -> some View {
        ZStack {
            HStack {
                GlassCircleButton(icon: .back) { edgeBack.commitFromButton(width: screenWidth) }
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
        let pitch = filmPitch(screenWidth)
        return VStack(spacing: 0) {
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
        .gesture(filmDrag(screenWidth: screenWidth, pitch: pitch))
        .onChange(of: stripDragLive) { _, live in
            guard !live else { return }
            DispatchQueue.main.async {
                if !stripDragLive, stripDragBase != nil { settleStrip() }
            }
        }
    }

    private func filmDrag(screenWidth: CGFloat, pitch: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .global)
            .updating($stripDragLive) { _, live, _ in live = true }
            .onChanged { value in
                guard value.startLocation.x > EdgeSwipeBackRules.edgeWidth else { return }
                let base = stripDragBase ?? stripMotion.dx
                if stripDragBase == nil { stripDragBase = base }
                updateStripDrag(base + value.translation.width, base: base, screenWidth: screenWidth, pitch: pitch)
            }
            .onEnded { value in
                guard value.startLocation.x > EdgeSwipeBackRules.edgeWidth else { return }
                let dx = value.translation.width
                let dy = value.translation.height
                let vx = value.velocity.width
                let horizontal = abs(dx) >= abs(dy) * 0.7 || abs(vx) > 500
                if let base = stripDragBase {
                    updateStripDrag(base + dx, base: base, screenWidth: screenWidth, pitch: pitch)
                }
                if horizontal && (dx < -56 || vx < -500) {
                    triggerStep(direction: 1, pitch: pitch, velocity: vx)
                } else if horizontal && canGoBack && (dx > 56 || vx > 500) {
                    triggerStep(direction: -1, pitch: pitch, velocity: vx)
                } else {
                    settleStrip()
                }
            }
    }

    private func updateStripDrag(_ x: CGFloat, base: CGFloat, screenWidth: CGFloat, pitch: CGFloat) {
        let offset = x > 0 && !canGoBack ? ReviewMath.edgeResistance(x, length: screenWidth * 0.18) : x
        // 连点后可能还没滑完一格，新手势从当前画面接手。
        stripMotion.set(min(max(pitch, base), max(min(-pitch, base), offset)))
    }

    private func filmPitch(_ screenWidth: CGFloat) -> CGFloat {
        screenWidth + Self.stripOverhang + Self.stripGap
    }

    private func filmStripStage(screenWidth: CGFloat, compact: Bool) -> some View {
        ZStack {
            // 灯箱背光柔晕：不引新色，用相纸微光衬出底片通透感
            Capsule()
                .fill(DarkroomColors.paper.opacity(0.08))
                .frame(width: screenWidth * 0.88, height: compact ? 108 : 138)
                .blur(radius: 32)
                .allowsHitTesting(false)

            FilmStripTrack(motion: stripMotion, index: filmIndex, count: filmDays.count, pitch: filmPitch(screenWidth)) { slot in
                let day = filmDays[slot]
                filmStripCard(day.candidate, width: screenWidth + Self.stripOverhang, compact: compact)
                    .id(day.id)
            }
        }
        .frame(width: screenWidth, height: compact ? 156 : 194)
        .clipped()
    }

    private func filmStripCard(_ day: RandomDayCandidate, width: CGFloat, compact: Bool) -> some View {
        let edgeLeft = "CP 400 · " + DateFormatCache.string(day.date, format: "yyyy.MM.dd", locale: locale)
        let exp = day.totalCount < 10 ? "0\(day.totalCount)" : "\(day.totalCount)"
        let edgeRight = "▸01 — ▸\(exp) EXP"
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
                    let item = day.coverPhotoIds.indices.contains(idx) ? itemsById[day.coverPhotoIds[idx]] : nil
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

    private func bottomButtons(compact: Bool, pitch: CGFloat) -> some View {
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

            Button { triggerStep(direction: 1, pitch: pitch) } label: {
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

    private func triggerStep(direction: CGFloat, pitch: CGFloat, velocity: CGFloat = 0) {
        ReviewHaptics.tick()
        stripDragBase = nil
        // 切换下标时补偿一格位移，松手前后每条胶片仍在原来的屏幕位置。
        let from = stripMotion.dx + direction * pitch
        let approachVelocity = from * velocity < 0 ? velocity : 0
        (direction > 0 ? onForward : onBack)()
        stripMotion.settle(from: from, velocity: approachVelocity, snappy: false, reduce: reduceMotion)
    }

    private func settleStrip() {
        stripDragBase = nil
        stripMotion.settle(from: stripMotion.dx, velocity: 0, snappy: false, reduce: reduceMotion)
    }

    /// 换天时旧环境光留在底下，新的一层在上面淡入，淡完再移除旧层。
    /// 不要改成换 `.id` 做淡出淡入：交叉的那几帧会露出暗房底色，整页背景闪一下。
    private func ambientGlow(size: CGSize) -> some View {
        ZStack {
            ForEach(glowLayers) { layer in
                ZStack {
                    DarkroomColors.room
                    if let image = layer.image {
                        Image(uiImage: image)
                            .resizable()
                            .interpolation(.medium)
                            .scaledToFill()
                    }
                }
                .frame(width: size.width, height: size.height)
                .clipped()
                .compositingGroup()
                .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func loadGlow(for pageSize: CGSize) {
        glowToken?.cancel()
        glowToken = nil
        let requestID = UUID()
        glowRequestID = requestID
        guard let glowId = candidate.glowPhotoId,
              let asset = (itemsById[glowId] ?? library.allById[glowId])?.asset else {
            showGlow(GlowLayer(requestID: requestID, image: nil))
            return
        }
        let targetSize = CGSize(width: max(1, pageSize.width), height: max(1, pageSize.height))
        if let thumb = library.thumbnails.cached(id: glowId, side: 120, style: .normal) {
            renderGlow(from: thumb, requestID: requestID, targetSize: targetSize, degraded: false)
            return
        }
        glowToken = library.thumbnails.request(asset: asset, side: 120, style: .normal) { img, degraded in
            renderGlow(from: img, requestID: requestID, targetSize: targetSize, degraded: degraded)
        }
    }

    private func renderGlow(from thumb: UIImage, requestID: UUID, targetSize: CGSize, degraded: Bool) {
        DispatchQueue.global(qos: .utility).async {
            let rendered = ReviewImageStore.makeGlow(thumb, page: targetSize, saturation: 1.25, brightness: 0.36) ?? thumb
            DispatchQueue.main.async {
                guard glowRequestID == requestID,
                      !degraded || glowLayers.last?.requestID != requestID else { return }
                showGlow(GlowLayer(requestID: requestID, image: rendered))
            }
        }
    }

    private func showGlow(_ layer: GlowLayer) {
        if reduceMotion {
            glowLayers = [layer]
        } else {
            // 旧灯光留在下方，直到新灯光完全盖住它，避免中间露出暗室底色。
            withAnimation(DarkroomMotion.standard, completionCriteria: .removed) {
                glowLayers.append(layer)
            } completion: {
                guard let index = glowLayers.firstIndex(where: { $0.id == layer.id }) else { return }
                glowLayers.removeFirst(index)
            }
        }
    }
}

/// 只让胶片轨道订阅位移。照片、片边码和齿孔在同一个视图里一起移动。
private struct FilmStripTrack<Content: View>: View {
    @ObservedObject var motion: ReviewDragModel
    let index: Int
    let count: Int
    let pitch: CGFloat
    @ViewBuilder let content: (Int) -> Content

    var body: some View {
        let dx = motion.dx
        // 连续换片时仍保留实际位于视口附近的胶片，直到它滑出屏幕。
        let visible = min(count - 1, max(0, index - Int((dx / pitch).rounded())))
        ZStack {
            ForEach(max(0, visible - 1)..<min(count, visible + 2), id: \.self) { slot in
                let x = CGFloat(slot - index) * pitch + dx
                let tilt = -1.6 + Double(min(1, max(-1, x / pitch))) * 2.2
                content(slot)
                    .visualEffect { view, _ in
                        view.rotationEffect(.degrees(tilt)).offset(x: x)
                    }
                    .accessibilityHidden(slot != index)
            }
        }
        .transaction { $0.animation = nil }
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
