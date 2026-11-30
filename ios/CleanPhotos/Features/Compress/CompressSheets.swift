import SwiftUI

/// 清理页顶栏右上角「压缩」药丸：平常显示图标 +「压缩」，当前这条正在队列或压制时显示进度环 / 队列态，点按打开队列抽屉。
struct ReviewCompressPill: View {
    let isRunningHere: Bool
    let isQueuedHere: Bool
    let percent: Int
    let chinese: Bool
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if isRunningHere {
                    CompressRing(fraction: Double(max(0, min(100, percent))) / 100.0, size: 15, lineWidth: 1.8)
                    Text(CompressCopy.percent(percent))
                        .font(DarkroomFonts.plexMono(size: 11, weight: .medium))
                        .foregroundStyle(DarkroomColors.paper)
                        .monospacedDigit()
                } else if isQueuedHere {
                    CompressRing(fraction: 0, size: 15, lineWidth: 1.8)
                    Text(CompressCopy.queueButton(zh: chinese))
                        .font(Font.custom("NotoSansSC-Medium", size: 12))
                        .foregroundStyle(DarkroomColors.paper)
                } else {
                    DarkroomIconView(icon: .compress, size: 16)
                        .foregroundStyle(DarkroomColors.paper)
                    Text(CompressCopy.button(zh: chinese))
                        .font(Font.custom("NotoSansSC-Medium", size: 12))
                        .foregroundStyle(DarkroomColors.paper)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 40)
            .background {
                Capsule()
                    .fill(DarkroomColors.glass)
                    .background { DarkroomBlurBackdrop().clipShape(Capsule()) }
                    .overlay(Capsule().strokeBorder(DarkroomColors.glassRim, lineWidth: 1))
            }
            .contentShape(Capsule())
        }
        .buttonStyle(DarkroomButtonStyle())
        .accessibilityLabel(isRunningHere ? CompressCopy.percent(percent) : CompressCopy.button(zh: chinese))
        .accessibilityIdentifier("review-compress")
        .animation(reduceMotion ? nil : DarkroomMotion.shortCurve, value: isRunningHere)
    }
}

private struct CompressRing: View {
    let fraction: Double
    let size: CGFloat
    let lineWidth: CGFloat

    var body: some View {
        ZStack {
            Circle()
                .stroke(DarkroomColors.paper.opacity(0.18), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: CGFloat(max(0, min(1, fraction))))
                .stroke(DarkroomColors.paper, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: size, height: size)
    }
}

/// 压缩确认托盘：120Hz 原生底板托管，展示高清/极致双预设和体积预估，按「开始压缩」入队。
struct CompressConfirmSheet: View {
    let request: CompressConfirmRequest?
    let chinese: Bool
    let onConfirm: (VideoCompressPreset) -> Void
    let onDismiss: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.locale) private var locale

    var body: some View {
        DarkroomBottomSheetHost(
            isPresented: request != nil,
            locale: locale,
            reduceMotion: reduceMotion,
            onDismiss: onDismiss
        ) {
            if let request {
                CompressConfirmSheetContent(
                    request: request,
                    chinese: chinese,
                    onConfirm: onConfirm,
                    onDismiss: onDismiss
                )
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(request != nil)
    }
}

private struct CompressConfirmSheetContent: View {
    let request: CompressConfirmRequest
    let chinese: Bool
    let onConfirm: (VideoCompressPreset) -> Void
    let onDismiss: () -> Void

    @State private var presetSelection: (requestId: UUID, preset: VideoCompressPreset)?

    private var selectedPreset: VideoCompressPreset {
        if let presetSelection, presetSelection.requestId == request.id {
            return presetSelection.preset
        }
        return .clear
    }

    var body: some View {
        let inspection = request.inspection
        let summary = inspection?.summary
        let estimate = summary?.estimates[selectedPreset]
        let clearEstimate = summary?.estimates[.clear]
        let compactEstimate = summary?.estimates[.compact]
        let hasHdrSource = inspection?.requests.contains(where: \.isHdr) == true
        let clearSubtitle = CompressCopy.presetClearSubtitle(
            zh: chinese,
            hasHdr: hasHdrSource,
            keepHdr: !(clearEstimate?.hasToneMapToSdr ?? false)
        )
        let extraSkipped = (inspection?.notOnDeviceCount ?? 0) + (inspection?.unsupportedCount ?? 0)
        let totalSkipped = (estimate?.skippedCount ?? 0) + extraSkipped
        let canStart = (estimate?.runnableCount ?? 0) > 0

        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    let eyebrow = buildEyebrow(request: request)
                    if !eyebrow.isEmpty {
                        Text(eyebrow)
                            .font(DarkroomFonts.plexMono(size: 11))
                            .foregroundStyle(DarkroomColors.dim)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Text(
                        request.photos.count <= 1
                            ? CompressCopy.confirmSingleTitle(zh: chinese)
                            : CompressCopy.confirmBatchTitle(zh: chinese, count: request.photos.count)
                    )
                    .font(DarkroomType.title)
                    .foregroundStyle(DarkroomColors.paper)
                }
                Spacer(minLength: 8)
                SheetCloseButton(chinese: chinese, onClick: onDismiss)
            }

            Spacer().frame(height: 12)

            estimateSummary(inspection: inspection, estimate: estimate)

            Spacer().frame(height: 12)

            PresetOptionCard(
                title: CompressCopy.presetClearTitle(zh: chinese),
                subtitle: clearSubtitle,
                estimatedBytes: (clearEstimate?.knownSizeCount ?? 0) > 0 && (clearEstimate?.runnableCount ?? 0) > 0
                    ? clearEstimate?.totalEstimatedOutputBytes
                    : nil,
                selected: selectedPreset == .clear,
                onClick: { presetSelection = (request.id, .clear) }
            )

            Spacer().frame(height: 8)

            PresetOptionCard(
                title: CompressCopy.presetCompactTitle(zh: chinese),
                subtitle: CompressCopy.presetCompactSubtitle,
                estimatedBytes: (compactEstimate?.knownSizeCount ?? 0) > 0 && (compactEstimate?.runnableCount ?? 0) > 0
                    ? compactEstimate?.totalEstimatedOutputBytes
                    : nil,
                selected: selectedPreset == .compact,
                onClick: { presetSelection = (request.id, .compact) }
            )

            if request.photos.count > 1, canStart, totalSkipped > 0 {
                Spacer().frame(height: 8)
                Text(CompressCopy.confirmSkipNote(zh: chinese, skipped: totalSkipped))
                    .font(DarkroomFonts.plexMono(size: 11))
                    .foregroundStyle(DarkroomColors.dim)
            }

            Spacer().frame(height: 16)

            Button {
                onConfirm(selectedPreset)
            } label: {
                Text(CompressCopy.confirmStart(zh: chinese))
                    .font(Font.custom("NotoSansSC-SemiBold", size: 14))
                    .foregroundStyle(canStart ? DarkroomColors.room : DarkroomColors.disabledButtonText)
                    .frame(maxWidth: .infinity, minHeight: DarkroomDimens.minTouch)
                    .background(canStart ? DarkroomColors.paper : DarkroomColors.disabledButtonFill, in: Capsule())
            }
            .buttonStyle(DarkroomButtonStyle())
            .disabled(!canStart)
            .accessibilityIdentifier("compress-confirm-start")
        }
        .padding(.horizontal, 18)
        .padding(.top, 18)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func estimateSummary(
        inspection: CompressConfirmInspection?,
        estimate: VideoCompressPlan.PresetEstimate?
    ) -> some View {
        Group {
            if let estimate,
               estimate.runnableCount > 0, estimate.knownSizeCount > 0, estimate.totalOriginalBytes > 0 {
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text(FileSizeFormatter.format(estimate.totalOriginalBytes))
                        .font(DarkroomFonts.plexMono(size: 13))
                        .foregroundStyle(DarkroomColors.dim)
                        .strikethrough()
                    Text(" → ")
                        .font(DarkroomFonts.plexMono(size: 13))
                        .foregroundStyle(DarkroomColors.dim)
                    Text(FileSizeFormatter.format(estimate.totalEstimatedOutputBytes))
                        .font(DarkroomFonts.schibsted(size: 20, weight: .semibold))
                        .foregroundStyle(DarkroomColors.paper)
                    Spacer(minLength: 8)
                    Text(CompressCopy.estimateFree(zh: chinese, sizeText: FileSizeFormatter.format(estimate.estimatedSavedBytes)))
                        .font(DarkroomFonts.plexMono(size: 11))
                        .foregroundStyle(DarkroomColors.dim)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            } else {
                Text(estimateStatus(inspection: inspection, estimate: estimate))
                    .font(DarkroomType.body)
                    .foregroundStyle(DarkroomColors.dim)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        // 锁定最小行高，避免异步检查完从 13pt 提示切到 20pt 数字时托盘高度中途跳动。
        .frame(maxWidth: .infinity, minHeight: 26, alignment: .leading)
    }

    private func estimateStatus(inspection: CompressConfirmInspection?, estimate: VideoCompressPlan.PresetEstimate?) -> String {
        guard let inspection, let estimate else { return CompressCopy.confirmProbing(zh: chinese) }
        if estimate.runnableCount > 0 { return CompressCopy.estimateUnknown(zh: chinese) }
        if inspection.requests.isEmpty {
            if inspection.notOnDeviceCount > 0, let text = CompressCopy.failure(.notOnDevice, zh: chinese) { return text }
            if inspection.unsupportedCount > 0, let text = CompressCopy.failure(.unsupported, zh: chinese) { return text }
        }
        return CompressCopy.confirmAllSkipped(zh: chinese)
    }

    private func buildEyebrow(request: CompressConfirmRequest) -> String {
        guard request.photos.count == 1 else { return "" }
        let name = request.initialFilename ?? request.inspection?.singleFilename ?? "—"
        guard let req = request.inspection?.requests.first else { return name }
        var parts = [name]
        if req.width > 0 && req.height > 0 {
            parts.append("\(req.width)×\(req.height)")
        }
        if let fps = req.framesPerSecond, fps > 0 {
            parts.append("\(Int(fps.rounded()))fps")
        }
        if req.isHdr {
            parts.append("HDR")
        }
        return parts.joined(separator: " · ")
    }
}

private struct PresetOptionCard: View {
    let title: String
    let subtitle: String
    let estimatedBytes: Int64?
    let selected: Bool
    let onClick: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
        let bg = selected ? DarkroomColors.paper.opacity(0.09) : DarkroomColors.room.opacity(0.25)
        let stroke = selected ? DarkroomColors.paper.opacity(0.34) : DarkroomColors.rim

        Button(action: onClick) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(selected ? DarkroomColors.paper : DarkroomColors.tray2)
                        .overlay(Circle().strokeBorder(selected ? DarkroomColors.paper : DarkroomColors.rim2, lineWidth: 1))
                        .frame(width: 20, height: 20)
                    if selected {
                        DarkroomIconView(icon: .checkBold, size: 12)
                            .foregroundStyle(DarkroomColors.room)
                    }
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(Font.custom("NotoSansSC-SemiBold", size: 15))
                        .foregroundStyle(DarkroomColors.paper)
                    Text(subtitle)
                        .font(Font.custom("NotoSansSC-Regular", size: 12))
                        .foregroundStyle(DarkroomColors.dim)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }

                Spacer(minLength: 8)

                if let estimatedBytes, estimatedBytes > 0 {
                    Text(FileSizeFormatter.format(estimatedBytes))
                        .font(DarkroomFonts.plexMono(size: 13))
                        .foregroundStyle(selected ? DarkroomColors.paper : DarkroomColors.dim)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .background(bg, in: shape)
            .overlay(shape.strokeBorder(stroke, lineWidth: 1))
            .contentShape(shape)
        }
        .buttonStyle(DarkroomButtonStyle())
    }
}

private struct SheetCloseButton: View {
    let chinese: Bool
    let onClick: () -> Void

    var body: some View {
        Button(action: onClick) {
            DarkroomIconView(icon: .close, size: 18)
                .foregroundStyle(DarkroomColors.dim)
                .frame(width: DarkroomDimens.minTouch, height: DarkroomDimens.minTouch)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(CompressCopy.close(zh: chinese))
    }
}

/// 顶部全局浮动进度药丸：运行中展示当前序号与百分比，后台超时暂停后展示「已暂停 · 还剩 N 条」与「继续」。
struct CompressQueuePill: View {
    @ObservedObject var queue: VideoCompressQueue
    let chinese: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        let isPaused = queue.isPaused
        let percent = min(100, max(0, queue.currentPercent))
        let label: String = {
            if isPaused {
                return CompressCopy.pillPaused(zh: chinese, remaining: queue.remainingPausedCount)
            }
            return CompressCopy.pillRunning(
                zh: chinese,
                index: queue.currentIndex,
                total: queue.totalCount,
                percent: percent
            )
        }()
        let subtitle: String = {
            if isPaused {
                return queue.pendingEntries.first?.filename ?? ""
            }
            return queue.currentEntry?.filename ?? ""
        }()

        VStack(spacing: 0) {
            HStack(spacing: 10) {
                CompressRing(fraction: isPaused ? 0 : Double(percent) / 100.0, size: 22, lineWidth: 2)

                VStack(alignment: .leading, spacing: 2) {
                    Text(label)
                        .font(Font.custom("NotoSansSC-Medium", size: 13.5))
                        .foregroundStyle(DarkroomColors.paper)
                        .lineLimit(1)
                        .monospacedDigit()
                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(DarkroomFonts.plexMono(size: 11))
                            .foregroundStyle(DarkroomColors.dim)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }

                Spacer(minLength: 8)

                if isPaused {
                    Button {
                        queue.resumePaused()
                    } label: {
                        Text(CompressCopy.pillResume(zh: chinese))
                            .font(Font.custom("NotoSansSC-SemiBold", size: 12))
                            .foregroundStyle(DarkroomColors.room)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(DarkroomColors.paper, in: Capsule())
                    }
                    .buttonStyle(DarkroomButtonStyle())
                } else {
                    Text(CompressCopy.queueButton(zh: chinese))
                        .font(Font.custom("NotoSansSC-Medium", size: 12))
                        .foregroundStyle(DarkroomColors.paper)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(DarkroomColors.tray2, in: Capsule())
                        .overlay(Capsule().strokeBorder(DarkroomColors.rim, lineWidth: 1))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

        }
        .background(DarkroomColors.tray.opacity(0.92), in: shape)
        .clipShape(shape)
        .overlay(shape.strokeBorder(DarkroomColors.rim2, lineWidth: 1))
        .shadow(color: DarkroomColors.dialogShadow, radius: 16, y: 6)
        .contentShape(shape)
        .onTapGesture {
            queue.openDrawer()
        }
        .accessibilityIdentifier("compress-queue-pill")
    }
}

/// 压缩队列底部抽屉：复用 120Hz 原生底板，展示正在压、等待/暂停列表、已完成列表，并支持单条取消、移除等待项或停止剩余队列。
struct CompressQueueDrawer: View {
    let queue: VideoCompressQueue
    let isOpen: Bool
    let chinese: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.locale) private var locale

    var body: some View {
        DarkroomBottomSheetHost(
            isPresented: isOpen,
            locale: locale,
            reduceMotion: reduceMotion,
            onDismiss: { queue.closeDrawer() }
        ) {
            CompressQueueDrawerContent(queue: queue, chinese: chinese)
        }
        .ignoresSafeArea()
        .allowsHitTesting(isOpen)
    }
}

private struct CompressQueueDrawerContent: View {
    @ObservedObject var queue: VideoCompressQueue
    let chinese: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(CompressCopy.drawerTitle(zh: chinese))
                    .font(DarkroomType.title)
                    .foregroundStyle(DarkroomColors.paper)
                Spacer()
                SheetCloseButton(chinese: chinese) { queue.closeDrawer() }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if let running = queue.currentEntry {
                        let percent: Int = {
                            if case .running(let p) = running.status { return p }
                            return 0
                        }()
                        Spacer().frame(height: 10)
                        Text(CompressCopy.drawerCurrent(zh: chinese))
                            .font(DarkroomType.menuHeader)
                            .foregroundStyle(DarkroomColors.dim)
                        Spacer().frame(height: 6)
                        QueueItemCard {
                            VStack(spacing: 8) {
                                HStack(spacing: 10) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(running.filename)
                                            .font(DarkroomType.sheetRowName)
                                            .foregroundStyle(DarkroomColors.paper)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                        Text(CompressCopy.percent(percent))
                                            .font(DarkroomFonts.plexMono(size: 11))
                                            .foregroundStyle(DarkroomColors.dim)
                                    }
                                    Spacer(minLength: 8)
                                    Button {
                                        queue.cancelCurrent()
                                    } label: {
                                        Text(CompressCopy.cancel(zh: chinese))
                                            .font(Font.custom("NotoSansSC-Medium", size: 12))
                                            .foregroundStyle(DarkroomColors.paper)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 8)
                                            .background(DarkroomColors.tray, in: Capsule())
                                            .overlay(Capsule().strokeBorder(DarkroomColors.rim, lineWidth: 1))
                                    }
                                    .buttonStyle(DarkroomButtonStyle())
                                }
                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                                            .fill(DarkroomColors.paper.opacity(0.09))
                                        RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                                            .fill(DarkroomColors.paper)
                                            .frame(width: geo.size.width * CGFloat(min(100, max(0, percent))) / 100.0)
                                    }
                                }
                                .frame(height: 3)
                            }
                        }
                    }

                    let pending = queue.pendingEntries
                    if !pending.isEmpty {
                        Spacer().frame(height: 14)
                        Text(CompressCopy.drawerPending(zh: chinese, count: pending.count))
                            .font(DarkroomType.menuHeader)
                            .foregroundStyle(DarkroomColors.dim)
                        Spacer().frame(height: 6)
                        VStack(spacing: 6) {
                            ForEach(pending) { entry in
                                QueueItemCard {
                                    HStack(spacing: 10) {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(entry.filename)
                                                .font(DarkroomType.sheetRowName)
                                                .foregroundStyle(DarkroomColors.paper)
                                                .lineLimit(1)
                                                .truncationMode(.middle)
                                            if entry.byteSize > 0 {
                                                Text(FileSizeFormatter.format(entry.byteSize))
                                                    .font(DarkroomFonts.plexMono(size: 11))
                                                    .foregroundStyle(DarkroomColors.dim)
                                            }
                                        }
                                        Spacer(minLength: 8)
                                        Button {
                                            queue.removePending(entry.id)
                                        } label: {
                                            Text(CompressCopy.drawerRemove(zh: chinese))
                                                .font(Font.custom("NotoSansSC-Medium", size: 12))
                                                .foregroundStyle(DarkroomColors.dim)
                                                .padding(.horizontal, 12)
                                                .padding(.vertical, 8)
                                        }
                                        .buttonStyle(DarkroomButtonStyle())
                                    }
                                }
                            }
                        }
                    }

                    let completed = queue.completedEntries
                    if !completed.isEmpty {
                        Spacer().frame(height: 14)
                        Text(CompressCopy.drawerCompleted(zh: chinese, count: completed.count))
                            .font(DarkroomType.menuHeader)
                            .foregroundStyle(DarkroomColors.dim)
                        Spacer().frame(height: 6)
                        VStack(spacing: 6) {
                            ForEach(completed) { entry in
                                let subtitle = completedSubtitle(entry)
                                QueueItemCard {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(entry.filename)
                                            .font(DarkroomType.sheetRowName)
                                            .foregroundStyle(DarkroomColors.paper)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                        if let subtitle, !subtitle.isEmpty {
                                            Text(subtitle)
                                                .font(DarkroomFonts.plexMono(size: 11))
                                                .foregroundStyle(DarkroomColors.dim)
                                                .lineLimit(1)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                        }
                    }
                }
            }
            .frame(maxHeight: 420)

            if queue.isPaused {
                Spacer().frame(height: 14)
                HStack(spacing: 10) {
                    Button {
                        queue.stopRemaining()
                    } label: {
                        Text(CompressCopy.drawerStopRemaining(zh: chinese))
                            .font(Font.custom("NotoSansSC-Medium", size: 14))
                            .foregroundStyle(DarkroomColors.paper)
                            .frame(maxWidth: .infinity, minHeight: DarkroomDimens.minTouch)
                            .background(DarkroomColors.tray2, in: Capsule())
                            .overlay(Capsule().strokeBorder(DarkroomColors.rim2, lineWidth: 1))
                    }
                    .buttonStyle(DarkroomButtonStyle())

                    Button {
                        queue.resumePaused()
                    } label: {
                        Text(CompressCopy.pillResume(zh: chinese))
                            .font(Font.custom("NotoSansSC-SemiBold", size: 14))
                            .foregroundStyle(DarkroomColors.room)
                            .frame(maxWidth: .infinity, minHeight: DarkroomDimens.minTouch)
                            .background(DarkroomColors.paper, in: Capsule())
                    }
                    .buttonStyle(DarkroomButtonStyle())
                }
            } else if queue.isRunning {
                Spacer().frame(height: 14)
                Button {
                    queue.stopRemaining()
                } label: {
                    Text(CompressCopy.drawerStopRemaining(zh: chinese))
                        .font(Font.custom("NotoSansSC-Medium", size: 14))
                        .foregroundStyle(DarkroomColors.paper)
                        .frame(maxWidth: .infinity, minHeight: DarkroomDimens.minTouch)
                        .background(DarkroomColors.tray2, in: Capsule())
                        .overlay(Capsule().strokeBorder(DarkroomColors.rim2, lineWidth: 1))
                }
                .buttonStyle(DarkroomButtonStyle())
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 18)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity)
    }

    private func completedSubtitle(_ entry: CompressQueueEntry) -> String? {
        switch entry.status {
        case .succeeded(_, let orig, let out):
            let savedPercent: Int = orig > 0
                ? min(99, max(0, Int(((Double(max(0, orig - out)) * 100.0) / Double(orig)).rounded())))
                : 0
            return CompressCopy.drawerItemSaved(
                orig: FileSizeFormatter.format(orig),
                out: FileSizeFormatter.format(out),
                savedPercent: savedPercent
            )
        case .failed(let failure):
            return CompressCopy.failure(failure, zh: chinese)
        case .cancelled:
            return CompressCopy.cancel(zh: chinese)
        case .pending, .running, .paused:
            return nil
        }
    }
}

private struct QueueItemCard<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        content()
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DarkroomColors.tray2, in: shape)
            .overlay(shape.strokeBorder(DarkroomColors.rim, lineWidth: 1))
    }
}

/// 批量 / 离开清理页后的完成胶囊：56pt 玻璃底，带「去清空」直接切到垃圾桶。
struct CompressCompletionCapsule: View {
    let banner: CompressCompletionBanner
    let chinese: Bool
    let onGoToTrash: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        let savedText = FileSizeFormatter.format(banner.savedBytes)
        let title: String = {
            if banner.isSingle {
                return CompressCopy.doneSingleTitle(zh: chinese, saved: savedText)
            }
            return CompressCopy.doneBatchTitle(
                zh: chinese,
                succeeded: banner.succeededCount,
                skipped: banner.skippedCount,
                saved: savedText
            )
        }()
        let subtitle: String = {
            if banner.isSingle {
                return CompressCopy.doneSingleSubtitle(
                    zh: chinese,
                    orig: FileSizeFormatter.format(banner.totalOriginalBytes),
                    out: FileSizeFormatter.format(banner.totalOutputBytes)
                )
            }
            return CompressCopy.doneBatchSubtitle(zh: chinese)
        }()

        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(Font.custom("NotoSansSC-Medium", size: 13.5))
                    .foregroundStyle(DarkroomColors.paper)
                    .lineLimit(1)
                Text(subtitle)
                    .font(DarkroomFonts.plexMono(size: 10.5))
                    .foregroundStyle(DarkroomColors.dim)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            PaperButton(title: CompressCopy.doneGoTrash(zh: chinese), action: onGoToTrash)
        }
        .padding(.leading, 18)
        .padding(.trailing, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 56)
        .background(DarkroomGlassCapsuleBackground())
        .clipShape(Capsule())
        .overlay(Capsule().strokeBorder(DarkroomColors.glassRim, lineWidth: 1))
        .shadow(color: DarkroomColors.dialogShadow, radius: 14, y: 10)
        .onTapGesture(perform: onDismiss)
        .task(id: banner.generation) {
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            guard !Task.isCancelled else { return }
            onDismiss()
        }
    }
}

/// 顶层挂载所有全局压缩浮层：把订阅拆到各自叶视图，避免抽屉开关或进度变化带动宿主页面整棵重算。
struct DarkroomCompressOverlayModifier: ViewModifier {
    let scope: UnlockPresentationScope
    let isActive: Bool
    let hasBottomBar: Bool
    let onGoToTrash: () -> Void

    @Environment(\.compressQueue) private var queue
    @EnvironmentObject private var language: LanguageStore

    private var chinese: Bool { language.isChineseUI }
    private var bottomPadding: CGFloat {
        hasBottomBar
            ? DarkroomDimens.navBottom + DarkroomDimens.navHeight + DarkroomDimens.undoAboveNav
            : DarkroomDimens.navBottom + 16
    }

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                if isActive, let queue {
                    CompressQueuePillOverlay(queue: queue, drawer: queue.drawerPresentation, chinese: chinese)
                }
            }
            .overlay(alignment: .bottom) {
                if isActive, let queue {
                    CompressFeedbackOverlay(
                        queue: queue,
                        drawer: queue.drawerPresentation,
                        bottomPadding: bottomPadding,
                        chinese: chinese,
                        onGoToTrash: onGoToTrash
                    )
                }
            }
            .overlay {
                if isActive, let queue {
                    CompressQueueDrawerOverlay(queue: queue, drawer: queue.drawerPresentation, chinese: chinese)
                }
            }
            .overlay {
                if let queue {
                    CompressConfirmSheetOverlay(
                        presentation: queue.confirmPresentation,
                        scope: scope,
                        chinese: chinese,
                        onConfirm: { preset in queue.confirmAndEnqueue(preset: preset) },
                        onDismiss: { queue.dismissConfirm() },
                        onScopeDisappear: { queue.dismissConfirm(scope: scope) }
                    )
                }
            }
    }
}

private struct CompressQueuePillOverlay: View {
    @ObservedObject var queue: VideoCompressQueue
    @ObservedObject var drawer: VideoCompressQueue.DrawerPresentation
    let chinese: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var visible: Bool { queue.showQueuePill && !drawer.isOpen }

    var body: some View {
        Group {
            if visible {
                CompressQueuePill(queue: queue, chinese: chinese)
                    .padding(.horizontal, 14)
                    .padding(.top, 46)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : DarkroomMotion.standard, value: visible)
    }
}

private struct CompressFeedbackOverlay: View {
    @ObservedObject var queue: VideoCompressQueue
    @ObservedObject var drawer: VideoCompressQueue.DrawerPresentation
    let bottomPadding: CGFloat
    let chinese: Bool
    let onGoToTrash: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var showCompletion: Bool {
        queue.completionBanner != nil && !queue.isRunning && !queue.isPaused && !drawer.isOpen
    }

    var body: some View {
        VStack(spacing: 10) {
            if let error = queue.lastError,
               let text = CompressCopy.failure(error.failure, zh: chinese) {
                DarkToast(text: text)
                    .padding(.horizontal, 24)
                    .transition(.opacity)
                    .task(id: error.generation) {
                        try? await Task.sleep(nanoseconds: 2_500_000_000)
                        guard !Task.isCancelled else { return }
                        queue.dismissError()
                    }
            }
            if showCompletion, let banner = queue.completionBanner {
                CompressCompletionCapsule(
                    banner: banner,
                    chinese: chinese,
                    onGoToTrash: {
                        queue.dismissBanner()
                        onGoToTrash()
                    },
                    onDismiss: { queue.dismissBanner() }
                )
                .padding(.horizontal, DarkroomDimens.screenSide)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(.bottom, bottomPadding)
        .animation(reduceMotion ? nil : DarkroomMotion.standard, value: queue.completionBanner?.generation)
        .animation(reduceMotion ? nil : DarkroomMotion.shortCurve, value: queue.lastError?.generation)
    }
}

private struct CompressQueueDrawerOverlay: View {
    let queue: VideoCompressQueue
    @ObservedObject var drawer: VideoCompressQueue.DrawerPresentation
    let chinese: Bool

    var body: some View {
        CompressQueueDrawer(queue: queue, isOpen: drawer.isOpen, chinese: chinese)
    }
}

private struct CompressConfirmSheetOverlay: View {
    @ObservedObject var presentation: VideoCompressQueue.ConfirmPresentation
    let scope: UnlockPresentationScope
    let chinese: Bool
    let onConfirm: (VideoCompressPreset) -> Void
    let onDismiss: () -> Void
    let onScopeDisappear: () -> Void

    private var scopedRequest: CompressConfirmRequest? {
        guard let req = presentation.request, req.scope == scope else { return nil }
        return req
    }

    var body: some View {
        CompressConfirmSheet(
            request: scopedRequest,
            chinese: chinese,
            onConfirm: onConfirm,
            onDismiss: onDismiss
        )
        .onDisappear(perform: onScopeDisappear)
    }
}

extension View {
    func darkroomCompressOverlay(
        scope: UnlockPresentationScope,
        isActive: Bool = true,
        hasBottomBar: Bool = true,
        onGoToTrash: @escaping () -> Void = {}
    ) -> some View {
        modifier(
            DarkroomCompressOverlayModifier(
                scope: scope,
                isActive: isActive,
                hasBottomBar: hasBottomBar,
                onGoToTrash: onGoToTrash
            )
        )
    }
}
