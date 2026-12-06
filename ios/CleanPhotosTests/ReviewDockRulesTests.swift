import XCTest

final class ReviewDockRulesTests: XCTestCase {
    private let iPhone18Pro = CGSize(width: 402, height: 874)
    private let iPhoneSE = CGSize(width: 320, height: 568)

    // MARK: 托盘排得下

    func testFiveSlotsFitOnNarrowAndWideScreens() {
        for screen in [iPhone18Pro, iPhoneSE, CGSize(width: 375, height: 667)] {
            let g = ReviewDockGeometry(count: 5, screen: screen, safeBottom: 34, landscape: false)
            XCTAssertGreaterThanOrEqual(g.trayFrame.minX, ReviewDockGeometry.marginH - 0.001, "\(screen)")
            XCTAssertLessThanOrEqual(g.trayFrame.maxX, screen.width - ReviewDockGeometry.marginH + 0.001, "\(screen)")
            XCTAssertLessThanOrEqual(g.slotFrame(4).maxX, g.trayFrame.maxX - ReviewDockGeometry.padH + 0.001)
            XCTAssertEqual(g.slotFrame(0).minX, g.trayFrame.minX + ReviewDockGeometry.padH, accuracy: 0.001)
        }
    }

    func testSlotsShareOneWidthAndTrayIsCentered() {
        let g = ReviewDockGeometry(count: 5, screen: iPhone18Pro, safeBottom: 34, landscape: false)
        XCTAssertEqual(g.slotWidth, ReviewDockGeometry.slotMaxWidth)
        XCTAssertEqual(g.trayFrame.midX, iPhone18Pro.width / 2, accuracy: 0.001)
        for i in 0..<5 { XCTAssertEqual(g.slotFrame(i).width, g.slotWidth) }
        XCTAssertEqual(g.slotFrame(1).minX - g.slotFrame(0).maxX, ReviewDockGeometry.gap, accuracy: 0.001)
    }

    func testLiftedSlotStaysInsideTray() {
        let g = ReviewDockGeometry(count: 5, screen: iPhone18Pro, safeBottom: 34, landscape: false)
        let f = g.slotFrame(2)
        let top = g.liftedPoint(CGPoint(x: f.midX, y: f.minY), slot: 2).y
        XCTAssertGreaterThanOrEqual(top, g.trayFrame.minY)
        XCTAssertEqual(g.trayFrame.maxY, iPhone18Pro.height - 34 - ReviewDockGeometry.bottomGap, accuracy: 0.001)
    }

    // MARK: 飞进袋口

    private func flight(_ landing: ReviewDockFlightPath.Landing, slot: Int = 2) -> (ReviewDockFlightPath, ReviewDockGeometry) {
        let g = ReviewDockGeometry(count: 5, screen: iPhone18Pro, safeBottom: 34, landscape: false)
        let f = ReviewDockFlightPath(
            startCenter: CGPoint(x: 201, y: 560),
            startSize: CGSize(width: 362, height: 482),
            startCorner: 29,
            geometry: g,
            slot: slot,
            landing: landing
        )
        return (f, g)
    }

    func testPrintShrinksToPrintSideAboveTheMouth() {
        let (f, g) = flight(.envelope)
        let arrive = f.pose(ReviewDockFlightPath.arrive)
        XCTAssertEqual(max(arrive.size.width, arrive.size.height), ReviewDockFlightPath.printSide, accuracy: 0.01)
        XCTAssertEqual(arrive.center.x, g.slotFrame(2).midX, accuracy: 0.01)
        // 到达时下沿正好贴着袋口：打开遮挡那一帧画面不跳
        XCTAssertEqual(arrive.center.y + arrive.size.height / 2, g.mouthY(slot: 2), accuracy: 0.01)
        XCTAssertNil(f.pose(ReviewDockFlightPath.arrive - 0.01).clipBottom)
    }

    func testPrintEndsFullyBehindEnvelopeFront() {
        let (f, g) = flight(.envelope)
        let end = f.pose(1)
        XCTAssertEqual(end.clipBottom, g.mouthY(slot: 2))
        XCTAssertGreaterThanOrEqual(end.center.y - end.size.height / 2, g.mouthY(slot: 2) - 0.01)
        XCTAssertEqual(end.alpha, 1)
    }

    func testStartPoseMatchesReleasedPhoto() {
        let (f, _) = flight(.envelope)
        let start = f.pose(0)
        XCTAssertEqual(start.center, CGPoint(x: 201, y: 560))
        XCTAssertEqual(start.size, CGSize(width: 362, height: 482))
        XCTAssertEqual(start.corner, 29)
        XCTAssertEqual(start.border, 0)
    }

    func testTileLandingFadesAtSlotCenter() {
        let (f, g) = flight(.tile, slot: 0)
        let end = f.pose(1)
        XCTAssertEqual(end.center.x, g.liftedCenter(slot: 0).x, accuracy: 0.01)
        XCTAssertEqual(end.center.y, g.liftedCenter(slot: 0).y, accuracy: 0.01)
        XCTAssertEqual(end.alpha, 0, accuracy: 0.001)
        XCTAssertNil(end.clipBottom)
    }

    func testFlightNeverGrowsOnTheWayIn() {
        let (f, _) = flight(.envelope)
        var last = CGFloat.greatestFiniteMagnitude
        for i in 0...50 {
            let w = f.pose(Double(i) / 50).size.width
            XCTAssertLessThanOrEqual(w, last + 0.001)
            last = w
        }
    }
}

final class ReviewDockTintTests: XCTestCase {
    func testAmberOnlyForFavorite() {
        let album = ReviewDropTarget.album(FilingAlbumRef(id: "a", title: "Sleeve 01", count: 3, lastFiledAt: nil))
        XCTAssertEqual(ReviewDockTint.of(.favorite), .amber)
        XCTAssertEqual(ReviewDockTint.of(album), .kraft)
        XCTAssertEqual(ReviewDockTint.of(.unfavorite), .neutral)
        XCTAssertEqual(ReviewDockTint.of(.more), .neutral)
        XCTAssertEqual(ReviewDockTint.of(nil), .neutral)
    }

    func testOnlyAlbumsHaveAMouth() {
        let album = ReviewDropTarget.album(FilingAlbumRef(id: "a", title: "Sleeve 01", count: 3, lastFiledAt: nil))
        XCTAssertEqual(ReviewDockTint.landing(album), .envelope)
        XCTAssertEqual(ReviewDockTint.landing(.favorite), .tile)
        XCTAssertEqual(ReviewDockTint.landing(.unfavorite), .tile)
        XCTAssertEqual(ReviewDockTint.landing(.more), .tile)
    }
}
