import Foundation

/// 视频压缩全部多语言文案（中英文），与 Android `strings.xml` / `values-zh/strings.xml` 对齐。
enum CompressCopy {
    static func button(zh: Bool) -> String { zh ? "压缩" : "Compress" }
    static func queueButton(zh: Bool) -> String { zh ? "队列" : "Queue" }
    static func cancel(zh: Bool) -> String { zh ? "取消" : "Cancel" }
    static func close(zh: Bool) -> String { zh ? "关闭" : "Close" }

    static func barAction(zh: Bool, mixedCount: Int?) -> String {
        if zh { return "压缩视频" }
        if let mixedCount { return "Compress \(mixedCount)" }
        return "Compress"
    }

    static func barTrash(zh: Bool) -> String { zh ? "移走" : "Trash" }

    static func confirmSingleTitle(zh: Bool) -> String { zh ? "压缩这条视频" : "Compress this video" }
    static func confirmBatchTitle(zh: Bool, count: Int) -> String {
        zh ? "压缩 \(count) 条视频" : "Compress \(count) videos"
    }
    static func confirmBatchMeta(zh: Bool, count: Int, sizeText: String) -> String {
        zh ? "\(count) 条视频 · \(sizeText)" : "\(count) videos · \(sizeText)"
    }
    static func confirmProbing(zh: Bool) -> String { zh ? "正在检查视频…" : "Checking video…" }

    static func presetClearTitle(zh: Bool) -> String { zh ? "高清压缩" : "Clear" }
    static func presetClearTag(zh: Bool) -> String { zh ? "默认" : "Default" }
    static func presetClearSubtitle(zh: Bool, hasHdr: Bool, keepHdr: Bool) -> String {
        guard hasHdr else {
            return zh ? "1080p · 保持原帧率" : "1080p · Keep frame rate"
        }
        if keepHdr {
            return zh ? "1080p · 保持原帧率 · 保留 HDR" : "1080p · Keep frame rate · Keep HDR"
        }
        return zh ? "1080p · 保持原帧率 · 转为普通色彩" : "1080p · Keep frame rate · Standard color"
    }

    static func presetCompactTitle(zh: Bool) -> String { zh ? "极致压缩" : "Compact" }
    static func presetCompactSubtitle(zh: Bool) -> String { zh ? "720p · 30fps · 更小文件" : "720p · 30fps · Smaller file" }

    static func estimateFree(zh: Bool, sizeText: String) -> String {
        zh ? "可空出 \(sizeText)" : "Save \(sizeText)"
    }
    static func estimateRatio(zh: Bool, keptPercent: Int) -> String {
        zh ? "压缩后约占 \(keptPercent)%" : "About \(keptPercent)% of original"
    }
    static func estimatePercentDiff(_ savedPercent: Int) -> String { "−\(savedPercent)%" }
    static func estimateUnknown(zh: Bool) -> String { zh ? "体积未知" : "Size unknown" }

    static func confirmHdrWarning(zh: Bool) -> String {
        zh ? "当前设备不支持 HDR 编码，压缩后将转为普通色彩。" : "HDR isn't supported on this device; compressed video will use standard color."
    }
    static func confirmBody(zh: Bool) -> String {
        zh
            ? "原片移入垃圾桶，清空后才会空出空间；拍摄时间、地点与所属相册原样保留。"
            : "Originals move to the trash, and space is freed after emptying. Capture time, location, and albums are preserved."
    }
    static func confirmStart(zh: Bool) -> String { zh ? "开始压缩" : "Start compressing" }
    static func confirmAllSkipped(zh: Bool) -> String {
        zh ? "所选视频已经足够小，无需再压缩" : "Already small enough to skip"
    }
    static func confirmSkipNote(zh: Bool, skipped: Int) -> String {
        zh ? "其中 \(skipped) 条已足够小，将自动跳过" : "\(skipped) already small will be skipped"
    }

    static func percent(_ value: Int) -> String { "\(value)%" }

    static func pillRunning(zh: Bool, index: Int, total: Int, percent: Int) -> String {
        if total > 1 {
            return zh ? "正在压缩 \(index)/\(total) · \(percent)%" : "Compressing \(index)/\(total) · \(percent)%"
        }
        return zh ? "正在压缩 · \(percent)%" : "Compressing · \(percent)%"
    }

    static func pillPaused(zh: Bool, remaining: Int) -> String {
        zh ? "已暂停 · 还剩 \(remaining) 条" : "Paused · \(remaining) left"
    }

    static func pillResume(zh: Bool) -> String { zh ? "继续" : "Resume" }

    static func drawerTitle(zh: Bool) -> String { zh ? "压缩队列" : "Compression queue" }
    static func drawerCurrent(zh: Bool) -> String { zh ? "正在压缩" : "Compressing" }
    static func drawerPending(zh: Bool, count: Int) -> String {
        zh ? "等待中 · \(count)" : "Queued · \(count)"
    }
    static func drawerCompleted(zh: Bool, count: Int) -> String {
        zh ? "已完成 · \(count)" : "Completed · \(count)"
    }
    static func drawerRemove(zh: Bool) -> String { zh ? "移除" : "Remove" }
    static func drawerStopRemaining(zh: Bool) -> String { zh ? "停止剩余队列" : "Stop remaining" }
    static func drawerItemSaved(orig: String, out: String, savedPercent: Int) -> String {
        "\(orig) → \(out) · −\(savedPercent)%"
    }

    static func doneSingleTitle(zh: Bool, saved: String) -> String {
        zh ? "已压缩 · 空出 \(saved)" : "Compressed · Saved \(saved)"
    }
    static func doneSingleSubtitle(zh: Bool, orig: String, out: String) -> String {
        zh ? "\(orig) → \(out) · 原片已进垃圾桶" : "\(orig) → \(out) · Original moved to trash"
    }

    static func doneBatchTitle(zh: Bool, succeeded: Int, skipped: Int, saved: String) -> String {
        if skipped > 0 {
            return zh
                ? "已压缩 \(succeeded) 条 · 跳过 \(skipped) 条 · 空出 \(saved)"
                : "Compressed \(succeeded) · \(skipped) skipped · Saved \(saved)"
        }
        return zh ? "已压缩 \(succeeded) 条 · 空出 \(saved)" : "Compressed \(succeeded) · Saved \(saved)"
    }

    static func doneBatchSubtitle(zh: Bool) -> String {
        zh ? "原片已进垃圾桶，清空即可释放" : "Originals in trash; empty to free space."
    }
    static func doneGoTrash(zh: Bool) -> String { zh ? "去清空" : "Empty trash" }

    static func failure(_ failure: VideoCompressFailure, zh: Bool) -> String? {
        switch failure {
        case .unsupported:
            return zh ? "这部手机解不了这种视频" : "This phone can't decode this video"
        case .notEnoughSpace:
            return zh ? "空间不够" : "Not enough space"
        case .durationMismatch:
            return zh ? "压完时长和原来对不上，已停止" : "The length doesn't match the original, so it stopped"
        case .alreadySmall:
            return zh ? "已经够小" : "Already small enough"
        case .notWorthwhile:
            return zh ? "压后空不出足够空间，已保留原片" : "Not enough space saved; kept original"
        case .notOnDevice:
            return zh ? "视频不在这台手机上，请先下载到本机" : "This video isn't on this phone; download it first"
        case .failed:
            return zh ? "没能压完" : "Couldn't finish compressing"
        case .cancelled:
            return nil
        }
    }
}
