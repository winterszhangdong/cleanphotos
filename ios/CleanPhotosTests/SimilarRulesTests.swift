import CoreGraphics
import UIKit
import XCTest

final class SimilarRulesTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_700_000_000)

    func testGapAndHammingAreClosedIntervals() {
        let within = [ref("a", 0), ref("b", 10)]
        let hashesTen = hashes(("a", 0), ("b", bits(10)))
        XCTAssertEqual(SimilarRules.group(within, hashes: hashesTen).map(\.ids), [["a", "b"]])

        let pastGap = [ref("a", 0), ref("b", 10 + 0.001)]
        XCTAssertTrue(SimilarRules.group(pastGap, hashes: hashes(("a", 0), ("b", 0))).isEmpty)

        XCTAssertTrue(SimilarRules.group(within, hashes: hashes(("a", 0), ("b", bits(11)))).isEmpty)
        XCTAssertEqual(SimilarRules.hamming(0, bits(10)), 10)
        XCTAssertEqual(SimilarRules.hamming(0, bits(11)), 11)
    }

    func testChainComparesOnlyWithPreviousPhoto() {
        // A–C 相隔 20 秒。B 与 A 距离 10，C 与 B 距离 10，C 与 A 距离 20。只和前一张比才三张一组。
        let photos = [ref("a", 0), ref("b", 10), ref("c", 20)]
        let b = bits(10)
        let c = b | (b << 10)
        XCTAssertEqual(SimilarRules.hamming(0, b), 10)
        XCTAssertEqual(SimilarRules.hamming(b, c), 10)
        XCTAssertGreaterThan(SimilarRules.hamming(0, c), SimilarRules.maxHamming)
        XCTAssertEqual(
            SimilarRules.group(photos, hashes: hashes(("a", 0), ("b", b), ("c", c))).map(\.ids),
            [["a", "b", "c"]]
        )
    }

    func testMissingHashIsSkippedAndSidesCanStillJoin() {
        let photos = [ref("a", 0), ref("b", 5), ref("c", 10)]
        XCTAssertEqual(SimilarRules.group(photos, hashes: hashes(("a", 0), ("c", 0))).map(\.ids), [["a", "c"]])
    }

    func testNoDateVideoAndLonersAreNotHashed() {
        let far = ref("far", 10 + 0.001 + 60)
        let video = SimilarPhotoRef(id: "vid", takenAt: t0, pixelCount: 1, byteSize: 1, isImage: false)
        let undated = SimilarPhotoRef(id: "none", takenAt: nil, pixelCount: 1, byteSize: 1)
        let zero = SimilarPhotoRef(id: "zero", takenAt: Date(timeIntervalSince1970: 0), pixelCount: 1, byteSize: 1)
        let photos = [ref("a", 0), ref("b", 10), far, video, undated, zero]
        XCTAssertEqual(SimilarRules.hashCandidateIds(photos), ["a", "b"])
        XCTAssertTrue(SimilarRules.hashCandidateIds([ref("solo", 5)]).isEmpty)
        XCTAssertTrue(SimilarRules.group([ref("solo", 5)], hashes: hashes(("solo", 0))).isEmpty)
    }

    func testNewerBurstIsListedFirst() {
        let photos = [ref("a", 0), ref("b", 1), ref("c", 100), ref("d", 101)]
        let grouped = SimilarRules.group(photos, hashes: hashes(("a", 0), ("b", 0), ("c", 0), ("d", 0)))
        XCTAssertEqual(grouped.map(\.ids), [["c", "d"], ["a", "b"]])
    }

    func testRecommendationFallsBackWithoutSharpness() {
        let biggerPixels = ref("pixels", 2, pixels: 200 * 100, bytes: 1)
        let biggerFile = ref("file", 3, pixels: 100, bytes: 50)
        let earlier = ref("early", 1, pixels: 100, bytes: 50)
        let later = ref("late", 4, pixels: 100, bytes: 50)
        XCTAssertEqual(SimilarRules.chooseRecommended([biggerFile, biggerPixels, earlier]), "pixels")
        XCTAssertEqual(SimilarRules.chooseRecommended([later, earlier, biggerFile]), "early")
        let same = [ref("m", 1, pixels: 100, bytes: 10), ref("a", 1, pixels: 100, bytes: 10)]
        XCTAssertEqual(SimilarRules.chooseRecommended(same), "a")

        let sharpSmall = ref("sharp", 2, pixels: 100, bytes: 1)
        let blurryBig = ref("blur", 1, pixels: 400 * 400, bytes: 90)
        XCTAssertEqual(
            SimilarRules.chooseRecommended([blurryBig, sharpSmall], sharpness: ["sharp": 20, "blur": 1]),
            "sharp"
        )
        XCTAssertEqual(
            SimilarRules.chooseRecommended([sharpSmall, blurryBig], sharpness: ["blur": 4]),
            "blur"
        )
        XCTAssertEqual(
            SimilarRules.chooseRecommended([blurryBig, sharpSmall], sharpness: ["sharp": 3, "blur": 3]),
            "blur"
        )
    }

    func testHandledKeySuppressesSubsetGroups() {
        XCTAssertNil(SimilarRules.handledKey(remainingIds: ["only"]))
        XCTAssertEqual(SimilarRules.handledKey(remainingIds: ["b", "a"]), "a,b")

        let ab = SimilarRules.parseHandledKeys(["a,b"])
        let abc = SimilarRules.parseHandledKeys(["a,b,c"])
        XCTAssertTrue(SimilarRules.isSuppressed(groupIds: ["b", "a"], handledSets: ab))
        XCTAssertTrue(SimilarRules.isSuppressed(groupIds: ["a", "b"], handledSets: abc))
        XCTAssertFalse(SimilarRules.isSuppressed(groupIds: ["a", "b", "c"], handledSets: ab))
        XCTAssertFalse(SimilarRules.isSuppressed(groupIds: ["a", "b"], handledSets: SimilarRules.parseHandledKeys([] as [String])))

        let photos = [ref("a", 0), ref("b", 1), ref("c", 2)]
        let groups = SimilarRules.group(photos, hashes: hashes(("a", 0), ("b", 0), ("c", 0)))
        let visible = groups.filter { !SimilarRules.isSuppressed(groupIds: $0.ids, handledSets: abc) }
        XCTAssertTrue(visible.isEmpty)
        let keptPair = groups.filter { !SimilarRules.isSuppressed(groupIds: $0.ids, handledSets: ab) }
        XCTAssertEqual(keptPair.map(\.ids), [["a", "b", "c"]])
    }

    func testDHashBitZeroIsTheFirstPair() {
        var luma = [Int](repeating: 1, count: SimilarRules.dHashLength)
        luma[0] = 2
        XCTAssertEqual(SimilarRules.dHash(luma: luma), 1)
        XCTAssertEqual(SimilarRules.laplacianVariance(luma: [Int](repeating: 40, count: 9), width: 3, height: 3), 0)
    }

    func testReadyListAlreadyVisibleDropsTheDarkCover() {
        XCTAssertFalse(SimilarListCover.staysUp(showList: true, listWasHidden: false))
    }

    func testFirstRevealKeepsTheCoverUntilTheFadeEnds() {
        XCTAssertTrue(SimilarListCover.staysUp(showList: true, listWasHidden: true))
    }

    func testEmptyOrScanningKeepsTheCover() {
        XCTAssertTrue(SimilarListCover.staysUp(showList: false, listWasHidden: true))
        XCTAssertTrue(SimilarListCover.staysUp(showList: false, listWasHidden: false))
    }

    func testUInt8LaplacianVarianceMatchesIntImplementation() {
        let cases: [(w: Int, h: Int, seed: UInt64)] = [
            (3, 3, 1),
            (16, 12, 42),
            (64, 48, 999),
            (128, 96, 7777),
        ]
        for c in cases {
            var state = c.seed
            var bytes = [UInt8](repeating: 0, count: c.w * c.h)
            for i in bytes.indices {
                state = state &* 6364136223846793005 &+ 1442695040888963407
                bytes[i] = UInt8((state >> 56) & 0xFF)
            }
            let ints = bytes.map(Int.init)
            let expected = SimilarRules.laplacianVariance(luma: ints, width: c.w, height: c.h)
            let actual = SimilarRules.laplacianVariance(luma: bytes, width: c.w, height: c.h)
            XCTAssertEqual(actual, expected, accuracy: 1e-9)
        }
        XCTAssertEqual(SimilarRules.laplacianVariance(luma: [UInt8](repeating: 77, count: 9), width: 3, height: 3), 0)
    }

    func testTieBreakerIdsOnlyFetchesBytesWhenSharpnessAndPixelsTie() {
        let g1 = SimilarGrouping(ids: ["a", "b"], recommendedId: "a", sharpness: ["a": 10, "b": 5], earliest: t0)
        let g2 = SimilarGrouping(ids: ["c", "d", "e"], recommendedId: "c", sharpness: ["c": 8, "d": 8, "e": 3], earliest: t0.addingTimeInterval(20))
        let g3 = SimilarGrouping(ids: ["f", "g", "h"], recommendedId: "f", sharpness: ["f": 9, "g": 9, "h": 9], earliest: t0.addingTimeInterval(40))
        let g4 = SimilarGrouping(ids: ["i", "j"], recommendedId: "i", sharpness: [:], earliest: t0.addingTimeInterval(60))

        let refs: [String: SimilarPhotoRef] = [
            "a": ref("a", 0, pixels: 100),
            "b": ref("b", 1, pixels: 100),
            // g2: c has higher pixels than d -> no byteSize needed
            "c": ref("c", 20, pixels: 200),
            "d": ref("d", 21, pixels: 100),
            "e": ref("e", 22, pixels: 300),
            // g3: f and g tie on sharpness=9 and pixels=200 (h has pixels=100) -> only f, g needed
            "f": ref("f", 40, pixels: 200),
            "g": ref("g", 41, pixels: 200),
            "h": ref("h", 42, pixels: 100),
            // g4: no sharpness, pixels tie -> both i, j needed
            "i": ref("i", 60, pixels: 500),
            "j": ref("j", 61, pixels: 500),
        ]
        let sharp: [String: Double] = [
            "a": 10, "b": 5,
            "c": 8, "d": 8, "e": 3,
            "f": 9, "g": 9, "h": 9,
        ]
        let needed = SimilarRules.tieBreakerIds(groups: [g1, g2, g3, g4], refsById: refs, sharpness: sharp)
        XCTAssertEqual(needed, ["f", "g", "i", "j"])
    }

    func testAspectMatchesAndWorkerCount() {
        XCTAssertTrue(SimilarRules.aspectMatches(imageWidth: 256, imageHeight: 192, assetWidth: 4032, assetHeight: 3024))
        XCTAssertTrue(SimilarRules.aspectMatches(imageWidth: 192, imageHeight: 256, assetWidth: 4032, assetHeight: 3024))
        XCTAssertFalse(SimilarRules.aspectMatches(imageWidth: 120, imageHeight: 120, assetWidth: 4032, assetHeight: 3024))
        XCTAssertFalse(SimilarRules.aspectMatches(imageWidth: 120, imageHeight: 120, assetWidth: 1170, assetHeight: 2532))
        XCTAssertTrue(SimilarRules.aspectMatches(imageWidth: 0, imageHeight: 120, assetWidth: 4032, assetHeight: 3024))
        XCTAssertTrue(SimilarRules.aspectMatches(imageWidth: 120, imageHeight: 120, assetWidth: 0, assetHeight: 0))

        XCTAssertEqual(SimilarRules.workerCount(processorCount: 6, taskCount: 0), 0)
        XCTAssertEqual(SimilarRules.workerCount(processorCount: 6, taskCount: 2), 2)
        XCTAssertEqual(SimilarRules.workerCount(processorCount: 2, taskCount: 50), 4)
        XCTAssertEqual(SimilarRules.workerCount(processorCount: 6, taskCount: 50), 6)
        XCTAssertEqual(SimilarRules.workerCount(processorCount: 16, taskCount: 50), 8)
    }

    func testParseHandledKeysAndPreParsedSuppression() {
        let keys = ["a,b", "solo", "c,d,e"]
        let parsed = SimilarRules.parseHandledKeys(keys)
        XCTAssertEqual(parsed.count, 2)
        XCTAssertTrue(SimilarRules.isSuppressed(groupIds: ["b", "a"], handledSets: parsed))
        XCTAssertTrue(SimilarRules.isSuppressed(groupIds: ["c", "e"], handledSets: parsed))
        XCTAssertFalse(SimilarRules.isSuppressed(groupIds: ["a", "b", "c"], handledSets: parsed))
        XCTAssertFalse(SimilarRules.isSuppressed(groupIds: ["solo"], handledSets: parsed))
    }

    func testImageOrientationTransformMatchesUIKitDrawForAllEightOrientations() throws {
        let pairs: [(ImageOrientationTransform.Orientation, UIImage.Orientation, Int, Int)] = [
            (.up, .up, 9, 8),
            (.down, .down, 9, 8),
            (.upMirrored, .upMirrored, 9, 8),
            (.downMirrored, .downMirrored, 9, 8),
            (.left, .left, 8, 9),
            (.right, .right, 8, 9),
            (.leftMirrored, .leftMirrored, 8, 9),
            (.rightMirrored, .rightMirrored, 8, 9),
        ]

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.noneSkipLast.rawValue

        for (orientation, uiOrientation, rawW, rawH) in pairs {
            // 构造每个像素唯一区分行列的非对称图像
            var srcBytes = [UInt8](repeating: 0, count: rawW * rawH * 4)
            for y in 0..<rawH {
                for x in 0..<rawW {
                    let i = (y * rawW + x) * 4
                    srcBytes[i] = UInt8(x * 24 + 10)
                    srcBytes[i + 1] = UInt8(y * 24 + 15)
                    srcBytes[i + 2] = UInt8(((x + y * 3) * 11 + 5) & 0xFF)
                    srcBytes[i + 3] = 255
                }
            }
            let srcCtx = try XCTUnwrap(srcBytes.withUnsafeMutableBytes { raw in
                CGContext(
                    data: raw.baseAddress,
                    width: rawW,
                    height: rawH,
                    bitsPerComponent: 8,
                    bytesPerRow: rawW * 4,
                    space: colorSpace,
                    bitmapInfo: bitmapInfo
                )
            })
            let rawCG = try XCTUnwrap(srcCtx.makeImage())
            let uiImage = UIImage(cgImage: rawCG, scale: 1, orientation: uiOrientation)

            let targetW = 9
            let targetH = 8

            // 参考实现：UIGraphicsImageRenderer + UIImage.draw(in:) 再写入 9x8 CGContext
            let fmt = UIGraphicsImageRendererFormat()
            fmt.scale = 1
            fmt.opaque = true
            let rendered = UIGraphicsImageRenderer(size: CGSize(width: targetW, height: targetH), format: fmt).image { _ in
                uiImage.draw(in: CGRect(x: 0, y: 0, width: targetW, height: targetH))
            }
            let renderedCG = try XCTUnwrap(rendered.cgImage)
            var expectedBuf = [UInt8](repeating: 0, count: targetW * targetH * 4)
            _ = expectedBuf.withUnsafeMutableBytes { raw in
                let ctx = CGContext(
                    data: raw.baseAddress,
                    width: targetW,
                    height: targetH,
                    bitsPerComponent: 8,
                    bytesPerRow: targetW * 4,
                    space: colorSpace,
                    bitmapInfo: bitmapInfo
                )!
                ctx.interpolationQuality = .none
                ctx.draw(renderedCG, in: CGRect(x: 0, y: 0, width: targetW, height: targetH))
            }

            // 直接绘制路径：单次 CGContext + ImageOrientationTransform
            var actualBuf = [UInt8](repeating: 0, count: targetW * targetH * 4)
            _ = actualBuf.withUnsafeMutableBytes { raw in
                let ctx = CGContext(
                    data: raw.baseAddress,
                    width: targetW,
                    height: targetH,
                    bitsPerComponent: 8,
                    bytesPerRow: targetW * 4,
                    space: colorSpace,
                    bitmapInfo: bitmapInfo
                )!
                ctx.interpolationQuality = .none
                let params = ImageOrientationTransform.drawParameters(
                    orientation: orientation,
                    targetWidth: CGFloat(targetW),
                    targetHeight: CGFloat(targetH)
                )
                ctx.concatenate(params.transform)
                ctx.draw(rawCG, in: params.drawRect)
            }

            for p in 0..<(targetW * targetH) {
                let off = p * 4
                XCTAssertEqual(Int(actualBuf[off]), Int(expectedBuf[off]), accuracy: 1, "R mismatch for \(orientation) at pixel \(p)")
                XCTAssertEqual(Int(actualBuf[off + 1]), Int(expectedBuf[off + 1]), accuracy: 1, "G mismatch for \(orientation) at pixel \(p)")
                XCTAssertEqual(Int(actualBuf[off + 2]), Int(expectedBuf[off + 2]), accuracy: 1, "B mismatch for \(orientation) at pixel \(p)")
            }
        }
    }

    private func ref(_ id: String, _ offset: TimeInterval, pixels: Int64 = 100, bytes: Int64 = 10) -> SimilarPhotoRef {
        SimilarPhotoRef(id: id, takenAt: t0.addingTimeInterval(offset), pixelCount: pixels, byteSize: bytes)
    }

    private func bits(_ n: Int) -> UInt64 {
        precondition(n > 0 && n < 64)
        return (UInt64(1) << UInt64(n)) - 1
    }

    private func hashes(_ pairs: (String, UInt64)...) -> [String: UInt64] {
        Dictionary(uniqueKeysWithValues: pairs)
    }
}
