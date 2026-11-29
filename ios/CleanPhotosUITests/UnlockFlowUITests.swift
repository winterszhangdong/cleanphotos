import StoreKitTest
import XCTest

@MainActor
final class UnlockFlowUITests: XCTestCase {
    func testResetLocalPurchase() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["CP_RESET_LOCAL_PURCHASE"] == "1")
        let configuration = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "CleanPhotos", withExtension: "storekit"))
        let session = try SKTestSession(contentsOf: configuration)
        let productID = "com.winters.cleanphotos.full_unlock"
        let purchases = session.allTransactions().filter { $0.productIdentifier == productID }
        for purchase in purchases {
            try session.deleteTransaction(identifier: purchase.identifier)
        }
        XCTAssertFalse(session.allTransactions().contains { $0.productIdentifier == productID })
        print("[StoreKit] 已清除 \(purchases.count) 笔理照买断测试交易")
    }

    private var outDir: String {
        ProcessInfo.processInfo.environment["CP_UNLOCK_SHOTS_OUT"] ?? NSTemporaryDirectory()
    }

    func testMenuQuotaAndExhaustedReviewSheet() throws {
        continueAfterFailure = false
        let out = outDir
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)

        let app = XCUIApplication()
        app.launchArguments += [
            "-AppleLanguages", "(zh-Hans)",
            "-AppleLocale", "zh_CN",
            "-cpQuotaWelcomeRemaining", "1",
        ]
        app.launch()

        let elements = app.descendants(matching: .any)
        let firstTile = elements.matching(NSPredicate(format: "identifier BEGINSWITH 'tile-0-'")).firstMatch
        XCTAssertTrue(firstTile.waitForExistence(timeout: 15), "相册列表应加载出首张照片")

        // 1. 打开 ⋯ 菜单，检查「解锁完整版 / 余 1」
        let moreButton = app.buttons["更多"]
        XCTAssertTrue(moreButton.waitForExistence(timeout: 5))
        moreButton.tap()

        let menuUnlock = app.buttons.matching(NSPredicate(format: "label CONTAINS '解锁完整版'")).firstMatch
        XCTAssertTrue(menuUnlock.waitForExistence(timeout: 4), "⋯ 菜单底部应显示「解锁完整版」")
        XCTAssertTrue(
            app.staticTexts["余 1"].waitForExistence(timeout: 2)
                || menuUnlock.label.contains("余 1"),
            "菜单右侧应显示「余 1」"
        )
        saveShot(name: "01-menu-welcome-1.png", in: out)

        // 2. 从菜单打开暗房买断页并校验按钮热区 ≥ 48pt
        menuUnlock.tap()
        let sheet = elements["unlock-sheet"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 4), "点击菜单入口应弹出暗房买断页")

        let primary = app.buttons["unlock-primary"]
        let restore = app.buttons["unlock-restore"]
        let close = app.buttons["unlock-close"]
        XCTAssertTrue(primary.waitForExistence(timeout: 3))
        XCTAssertTrue(restore.exists)
        XCTAssertTrue(close.exists)
        XCTAssertGreaterThanOrEqual(primary.frame.height, 48)
        XCTAssertGreaterThanOrEqual(restore.frame.height, 48)
        XCTAssertGreaterThanOrEqual(close.frame.width, 48)
        XCTAssertGreaterThanOrEqual(close.frame.height, 48)
        saveShot(name: "02-unlock-sheet-manual.png", in: out)

        close.tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 4))

        // 3. 进入清理页：先消耗最后 1 张首赠，再上滑 1 张触发拦截买断页
        firstTile.tap()
        usleep(700_000)

        swipeUp(in: app)
        usleep(500_000)
        swipeUp(in: app)

        XCTAssertTrue(sheet.waitForExistence(timeout: 4), "用完额度后继续上滑应弹性回弹并弹出买断页")
        XCTAssertTrue(app.staticTexts["200 张免费体验已用完"].waitForExistence(timeout: 3))
        saveShot(name: "03-unlock-sheet-exhausted.png", in: out)

        close.tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 4))

        // 若第 1 张刚触发的 4 秒撤回胶囊还在，顺手撤回恢复测试相册原状
        let undo = app.buttons["撤回"]
        if undo.exists {
            undo.tap()
            usleep(400_000)
        }

        // 4. 用 -cpResetQuota 复位模拟器的 Keychain 额度，避免污染后续测试
        app.terminate()
        let resetApp = XCUIApplication()
        resetApp.launchArguments += ["-cpResetQuota"]
        resetApp.launch()
        usleep(500_000)
        resetApp.terminate()
    }

    private func swipeUp(in app: XCUIApplication) {
        let win = app.windows.firstMatch
        let start = win.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.62))
        let end = win.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25))
        start.press(forDuration: 0.02, thenDragTo: end, withVelocity: 700, thenHoldForDuration: 0)
    }

    private func saveShot(name: String, in dir: String) {
        let data = XCUIScreen.main.screenshot().pngRepresentation
        let url = URL(fileURLWithPath: dir).appendingPathComponent(name)
        try? data.write(to: url)
    }
}
