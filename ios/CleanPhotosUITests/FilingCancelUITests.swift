import UIKit
import XCTest

@MainActor
final class FilingCancelUITests: XCTestCase {
    // 专用模拟器需有同一天的测试照片，且照片尚未收藏。
    func testCancelNewAlbumAfterDraggingSelectedPhotos() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()

        let elements = app.descendants(matching: .any)
        let second = elements.matching(NSPredicate(format: "identifier BEGINSWITH 'tile-1-'")).firstMatch
        XCTAssertTrue(second.waitForExistence(timeout: 15))
        let day = String(second.identifier.dropFirst("tile-1-".count))
        let first = elements["tile-0-\(day)"]
        XCTAssertTrue(first.exists)
        first.press(forDuration: 0.6)
        second.tap()
        app.buttons["收藏"].tap()
        app.buttons["收藏"].tap()
        let sort = elements["favorites-sort-day-\(day)"]
        XCTAssertTrue(sort.waitForExistence(timeout: 4))
        sort.tap()

        let circleAll = app.buttons["全圈"]
        XCTAssertTrue(circleAll.waitForExistence(timeout: 4))
        circleAll.tap()
        let sleeve = app.staticTexts["新袋子"]
        XCTAssertTrue(sleeve.waitForExistence(timeout: 4))
        let cell = app.collectionViews.firstMatch.cells.firstMatch
        XCTAssertTrue(cell.exists)
        let center = CGVector(dx: 0.5, dy: 0.5)
        let start = cell.coordinate(withNormalizedOffset: center)
        let destination = sleeve.coordinate(withNormalizedOffset: center)
        let sample = cell.frame.insetBy(dx: cell.frame.width / 3, dy: cell.frame.height / 3)
        let before = try pixels(in: sample, of: app)

        start.press(forDuration: 0.6, thenDragTo: destination, withVelocity: .slow, thenHoldForDuration: 0)
        let name = app.textFields["相册名"]
        XCTAssertTrue(name.waitForExistence(timeout: 4))
        XCTAssertEqual(name.placeholderValue, "相册名")
        XCTAssertFalse(app.buttons["放进"].isEnabled)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "新袋子占位文字和禁用按钮"
        attachment.lifetime = .keepAlways
        add(attachment)

        app.buttons["filing-new-album-cancel"].tap()
        XCTAssertTrue(name.waitForNonExistence(timeout: 4))
        XCTAssertTrue(app.staticTexts["已圈 2 张"].waitForExistence(timeout: 4))
        // 等归位动画播完再核对原先隐藏的胶片缩略图。
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertTrue(try pixels(in: sample, of: app) == before, "取消后原格必须重新显示照片")
    }

    private func pixels(in rect: CGRect, of app: XCUIApplication) throws -> Data {
        let screenshot = app.screenshot().image
        let scale = screenshot.size.width / app.frame.width * screenshot.scale
        let scaled = rect.applying(CGAffineTransform(scaleX: scale, y: scale)).integral
        let cropped = try XCTUnwrap(screenshot.cgImage?.cropping(to: scaled))
        return try XCTUnwrap(UIImage(cgImage: cropped).pngData())
    }
}
