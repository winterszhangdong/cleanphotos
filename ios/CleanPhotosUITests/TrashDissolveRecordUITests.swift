import XCTest

/// 清空垃圾桶录屏（#9 溶解 / #10 对话框），与 Android 同节奏：
/// 清理页下滑 3 张 → 垃圾桶 → 清空（对话框）→ 点暗幕取消 → 再清空 → 删除 → 系统确认 → 溶解 → 空状态。
@MainActor
final class TrashDissolveRecordUITests: XCTestCase {
    // 使用专用模拟器里的两张测试照片，最后会确认系统删除。
    func testLongPressSelectionAndClearTrash() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-cpBadgeShot", "2", "-cpTab", "trash"]
        app.launch()

        let first = app.descendants(matching: .any)["trash-tile-0"]
        let second = app.descendants(matching: .any)["trash-tile-1"]
        let select = app.buttons["trash-select"]
        let cancel = app.buttons["trash-select-cancel"]
        let restore = app.buttons["trash-batch-restore"]
        let empty = app.buttons["trash-empty"]
        XCTAssertTrue(second.waitForExistence(timeout: 15))

        select.tap()
        XCTAssertTrue(restore.exists)
        XCTAssertFalse(restore.isEnabled)
        let disabled = XCTAttachment(screenshot: app.screenshot())
        disabled.name = "垃圾桶未选中照片时的移出按钮"
        disabled.lifetime = .keepAlways
        add(disabled)
        cancel.tap()

        first.press(forDuration: 0.6)
        XCTAssertTrue(restore.waitForExistence(timeout: 3))
        XCTAssertTrue(first.isSelected)
        XCTAssertFalse(second.isSelected)
        XCTAssertTrue(restore.isEnabled)
        XCTAssertFalse(empty.exists)
        second.tap()
        XCTAssertTrue(second.isSelected)
        cancel.tap()

        empty.tap()
        app.buttons["dialog-cancel"].tap()
        XCTAssertTrue(second.exists)
        empty.tap()
        app.buttons["dialog-delete"].tap()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let delete = springboard.buttons["Delete"]
        XCTAssertTrue(delete.waitForExistence(timeout: 8))
        delete.tap()
        XCTAssertTrue(app.staticTexts["Trash is empty"].waitForExistence(timeout: 8))
        let total = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Freed ' AND label ENDSWITH ' in total'")).firstMatch
        XCTAssertTrue(total.waitForExistence(timeout: 3))
        XCTAssertEqual(app.state, .runningForeground)
    }

    func testRecordTrashDissolve() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let win = app.windows.firstMatch
        func pt(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate { win.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }
        func any(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }
        let n = Int(ProcessInfo.processInfo.environment["TRASH_N"] ?? "3") ?? 3
        let tile = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "tile-1-")).firstMatch
        XCTAssertTrue(tile.waitForExistence(timeout: 15))
        if n > 0 {
        sleep(1); tile.tap(); sleep(3)
        if any("tutorial-ok").waitForExistence(timeout: 2) { any("tutorial-ok").tap(); sleep(1) }
        for _ in 0..<n {
            pt(0.5, 0.36).press(forDuration: 0.02, thenDragTo: pt(0.5, 0.67), withVelocity: 450, thenHoldForDuration: 0)
            sleep(2)
        }
        sleep(3)
        if any("review-back").waitForExistence(timeout: 2) { any("review-back").tap() }
        sleep(2)
        }
        let tab = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Trash'")).allElementsBoundByIndex
            .filter { $0.frame.minY > win.frame.height * 0.8 }.first
        tab?.tap()
        sleep(3)
        XCTAssertTrue(any("trash-empty").waitForExistence(timeout: 3))
        any("trash-empty").tap(); sleep(2)
        pt(0.5, 0.85).tap(); sleep(2)                 // 点暗幕关闭
        any("trash-empty").tap(); sleep(2)
        any("dialog-delete").tap()
        let sb = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for l in ["Delete", "删除"] {
            let b = sb.buttons[l]
            if b.waitForExistence(timeout: 4) { b.tap(); break }
        }
        sleep(5)
    }
}
