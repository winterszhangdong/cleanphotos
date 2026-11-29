import UIKit
import XCTest

@MainActor
final class FilingHandoffUITests: XCTestCase {
    // 专用模拟器需有同一天的两张未收藏照片，且当天没有已冲洗记录。
    func testFilingHandoffPreservesUndoDropTargetAndCounts() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()

        let elements = app.descendants(matching: .any)
        let second = elements.matching(NSPredicate(format: "identifier BEGINSWITH 'tile-1-'")).firstMatch
        XCTAssertTrue(second.waitForExistence(timeout: 15))
        let day = String(second.identifier.dropFirst("tile-1-".count))
        elements["tile-0-\(day)"].press(forDuration: 0.6)
        second.tap()
        app.buttons["收藏"].tap()
        app.buttons["收藏"].tap()
        let sort = elements["favorites-sort-day-\(day)"]
        XCTAssertTrue(sort.waitForExistence(timeout: 5))
        XCTAssertTrue(sort.label.hasSuffix("2 张"))
        sort.tap()

        let cell = app.collectionViews.firstMatch.cells.firstMatch
        XCTAssertTrue(cell.waitForExistence(timeout: 5))
        let sample = cell.frame.insetBy(dx: cell.frame.width / 3, dy: cell.frame.height / 3)
        cell.tap()
        let sleeve = app.staticTexts["新袋子"]
        XCTAssertTrue(sleeve.waitForExistence(timeout: 4))
        let before = try pixels(in: sample, of: app)
        sleeve.tap()
        let name = app.textFields["相册名"]
        XCTAssertTrue(name.waitForExistence(timeout: 4))
        name.tap()
        let album = "QA\(UUID().uuidString.prefix(4))"
        name.typeText(album)
        app.buttons["放进"].tap()

        let undo = app.buttons["撤回"]
        XCTAssertTrue(undo.waitForExistence(timeout: 8))
        XCTAssertTrue(undo.isEnabled)
        undo.tap()
        XCTAssertTrue(app.staticTexts["2 张待整理"].waitForExistence(timeout: 6))
        XCTAssertEqual(try pixels(in: sample, of: app), before, "撤回应恢复原格照片")

        cell.tap()
        let strip = app.scrollViews.firstMatch
        let bag = strip.staticTexts[album].firstMatch
        XCTAssertTrue(bag.waitForExistence(timeout: 5))
        bag.tap()
        XCTAssertTrue(app.staticTexts["1 张待整理"].waitForExistence(timeout: 8))

        cell.tap()
        XCTAssertTrue(bag.waitForExistence(timeout: 4))
        let systemFavorite = app.buttons["加系统收藏"]
        let unfavorite = app.buttons["取消收藏"]
        XCTAssertGreaterThanOrEqual(systemFavorite.frame.height, 48)
        XCTAssertGreaterThanOrEqual(unfavorite.frame.height, 48)
        XCTAssertGreaterThanOrEqual(strip.frame.minY - systemFavorite.frame.maxY, 12,
                                    "标题操作需要和相册袋口分开")
        let tray = XCTAttachment(screenshot: app.screenshot())
        tray.name = "整理托盘"
        tray.lifetime = .keepAlways
        add(tray)
        let lastPhoto = try pixels(in: sample, of: app)
        let source = cell.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let beyondBag = strip.coordinate(withNormalizedOffset: CGVector(
            dx: (bag.frame.midX - strip.frame.minX) / strip.frame.width,
            dy: 0.99
        ))
        source.press(forDuration: 0.6, thenDragTo: beyondBag, withVelocity: .slow, thenHoldForDuration: 0)
        XCTAssertTrue(app.staticTexts["已圈 1 张"].waitForExistence(timeout: 4))
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertEqual(try pixels(in: sample, of: app), lastPhoto, "在袋子外松手应回原格")

        app.buttons["返回"].tap()
        XCTAssertTrue(sort.waitForExistence(timeout: 5))
        XCTAssertTrue(sort.label.hasSuffix("1 张"), sort.label)
        XCTAssertTrue(app.staticTexts["已冲洗 · 1 张"].exists)
        sort.tap()
        XCTAssertTrue(cell.waitForExistence(timeout: 4))
        cell.tap()
        XCTAssertTrue(bag.waitForExistence(timeout: 4))
        bag.tap()
        XCTAssertTrue(app.staticTexts["这一天冲洗完了"].waitForExistence(timeout: 8))
        // 留出卷片和小结显影，再操作显示完成后的按钮。
        Thread.sleep(forTimeInterval: 1)
        let summary = XCTAttachment(screenshot: app.screenshot())
        summary.name = "整理完成的小结"
        summary.lifetime = .keepAlways
        add(summary)
        app.buttons["回到收藏"].tap()
        XCTAssertTrue(app.staticTexts["已冲洗 · 2 张"].waitForExistence(timeout: 5))
    }

    // 专用模拟器需有同一天的三张收藏、十个相册，其中一个叫 Sleeve 01。
    func testParkedStackFilesIntoAlbumPanelAndUndoes() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        app.buttons["收藏"].tap()
        let sort = app.cells.matching(NSPredicate(format: "identifier BEGINSWITH 'favorites-sort-day-'")).firstMatch
        XCTAssertTrue(sort.waitForExistence(timeout: 5))
        sort.tap()
        let cell = app.collectionViews.firstMatch.cells.firstMatch
        XCTAssertTrue(cell.waitForExistence(timeout: 5))
        let sample = cell.frame.insetBy(dx: cell.frame.width / 3, dy: cell.frame.height / 3)
        cell.tap()
        let before = try pixels(in: sample, of: app)
        let tray = app.scrollViews.firstMatch
        let more = app.staticTexts["还有 2 个"]
        XCTAssertTrue(tray.waitForExistence(timeout: 5))
        for _ in 0..<5 where !more.isHittable { tray.swipeLeft() }
        XCTAssertTrue(more.isHittable)
        let center = CGVector(dx: 0.5, dy: 0.5)
        cell.coordinate(withNormalizedOffset: center).press(
            forDuration: 0.6, thenDragTo: more.coordinate(withNormalizedOffset: center),
            withVelocity: .slow, thenHoldForDuration: 0
        )
        let parked = app.staticTexts["点一个相册放进去"]
        XCTAssertTrue(parked.waitForExistence(timeout: 5))
        let album = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Sleeve 01、")).firstMatch
        XCTAssertTrue(album.isHittable)
        album.tap()
        let undo = app.buttons["撤回"]
        XCTAssertTrue(undo.waitForExistence(timeout: 8))
        XCTAssertFalse(parked.exists)
        undo.tap()
        XCTAssertTrue(app.staticTexts["3 张待整理"].waitForExistence(timeout: 6))
        XCTAssertEqual(try pixels(in: sample, of: app), before, "面板装袋撤回应恢复原格照片")
    }

    private func pixels(in rect: CGRect, of app: XCUIApplication) throws -> Data {
        let screenshot = app.screenshot().image
        let scale = screenshot.size.width / app.frame.width * screenshot.scale
        let scaled = rect.applying(CGAffineTransform(scaleX: scale, y: scale)).integral
        let cropped = try XCTUnwrap(screenshot.cgImage?.cropping(to: scaled))
        return try XCTUnwrap(UIImage(cgImage: cropped).pngData())
    }
}
