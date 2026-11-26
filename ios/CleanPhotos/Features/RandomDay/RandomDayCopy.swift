import Foundation

/// 「随机一天」双语文案（不往 Localizable.xcstrings 加词条，与 PhotoPageCopy / SimilarCopy 一致）。
enum RandomDayCopy {
    static func entryLabel(zh: Bool) -> String {
        zh ? "随机一天" : "Random day"
    }

    static func coverTag(zh: Bool) -> String {
        zh ? "随机一天" : "RANDOM DAY"
    }

    static func metaLine(total: Int, videos: Int, screenshots: Int, zh: Bool) -> String {
        if zh {
            if videos > 0 && screenshots > 0 {
                return "\(total) 张 · 含 \(videos) 段视频、\(screenshots) 张截图"
            }
            if videos > 0 {
                return "\(total) 张 · 含 \(videos) 段视频"
            }
            if screenshots > 0 {
                return "\(total) 张 · 含 \(screenshots) 张截图"
            }
            return "\(total) 张照片"
        }

        let itemWord = total == 1 ? "item" : "items"
        let photoWord = total == 1 ? "photo" : "photos"
        let vidWord = videos == 1 ? "video" : "videos"
        let shotWord = screenshots == 1 ? "screenshot" : "screenshots"
        if videos > 0 && screenshots > 0 {
            return "\(total) \(itemWord) · \(videos) \(vidWord), \(screenshots) \(shotWord)"
        }
        if videos > 0 {
            return "\(total) \(itemWord) · \(videos) \(vidWord)"
        }
        if screenshots > 0 {
            return "\(total) \(itemWord) · \(screenshots) \(shotWord)"
        }
        return "\(total) \(photoWord)"
    }

    static func hint(zh: Bool) -> String {
        zh ? "从早到晚重走这一天 · 左滑换一天" : "Relive the day in order · Swipe left to shuffle"
    }

    static func openDay(zh: Bool) -> String {
        zh ? "翻开这一天" : "Open this day"
    }

    static func anotherDay(zh: Bool) -> String {
        zh ? "换一天" : "Another day"
    }

    static func drawAnother(zh: Bool) -> String {
        zh ? "再抽一天" : "Draw another day"
    }

    static func remainingDays(_ count: Int, zh: Bool) -> String {
        if count <= 0 {
            return zh ? "已全部整理过" : "All days reviewed"
        }
        if zh {
            return "还有 \(count) 天未整理"
        }
        return count == 1 ? "1 day left" : "\(count) days left"
    }

    static func emptyTitle(zh: Bool) -> String {
        zh ? "没有可抽取的日子" : "No dated photos yet"
    }

    static func emptyBody(zh: Bool) -> String {
        zh ? "相册里还没有带拍摄日期的照片。" : "Photos with capture dates will appear here."
    }

    static func backToPhotos(zh: Bool) -> String {
        zh ? "回到照片" : "Back to photos"
    }
}
