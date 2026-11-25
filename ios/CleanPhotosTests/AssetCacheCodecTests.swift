import Foundation
import XCTest

final class AssetCacheCodecTests: XCTestCase {
    func testAssetFactsCacheCodecRoundTrip() {
        let empty = AssetFactsCacheCodec.encode([:])
        XCTAssertEqual(AssetFactsCacheCodec.decode(empty), [:])

        let entries: [String: AssetFactRecord] = [
            "asset-1/L0/001": AssetFactRecord(
                stamp: AssetStamp(modMillis: 1_700_123_456_789, pixelWidth: 4032, pixelHeight: 3024),
                bytes: 12_345_678,
                originalFilename: "IMG_1234.HEIC"
            ),
            "asset-2/L0/001": AssetFactRecord(
                stamp: AssetStamp(modMillis: 0, pixelWidth: 1170, pixelHeight: 2532),
                bytes: 0,
                originalFilename: nil
            ),
            "asset-3/L0/001": AssetFactRecord(
                stamp: AssetStamp(modMillis: -1000, pixelWidth: 6000, pixelHeight: 4000),
                bytes: 58_901_234,
                originalFilename: "相机照片_2026.dng"
            ),
        ]

        let encoded = AssetFactsCacheCodec.encode(entries)
        let decoded = AssetFactsCacheCodec.decode(encoded)
        XCTAssertEqual(decoded, entries)
    }

    func testAssetFactsCacheCodecRejectsCorruptedData() {
        let valid = AssetFactsCacheCodec.encode([
            "a": AssetFactRecord(
                stamp: AssetStamp(modMillis: 100, pixelWidth: 10, pixelHeight: 20),
                bytes: 42,
                originalFilename: "a.jpg"
            ),
        ])

        var badMagic = valid
        badMagic[0] ^= 0xFF
        XCTAssertEqual(AssetFactsCacheCodec.decode(badMagic), [:])

        var badVersion = valid
        badVersion[4] = 99
        XCTAssertEqual(AssetFactsCacheCodec.decode(badVersion), [:])

        let truncated = valid.prefix(valid.count - 1)
        XCTAssertEqual(AssetFactsCacheCodec.decode(truncated), [:])

        var trailing = valid
        trailing.append(0x01)
        XCTAssertEqual(AssetFactsCacheCodec.decode(trailing), [:])

        var hugeCount = valid
        hugeCount[8] = 0xFF
        hugeCount[9] = 0xFF
        hugeCount[10] = 0xFF
        hugeCount[11] = 0x7F
        XCTAssertEqual(AssetFactsCacheCodec.decode(hugeCount), [:])
    }

    func testSimilarCacheCodecRoundTrip() {
        let empty = SimilarCacheCodec.encode([:])
        XCTAssertEqual(SimilarCacheCodec.decode(empty), [:])

        let entries: [String: SimilarCacheRecord] = [
            "id-hash-only": SimilarCacheRecord(
                stamp: AssetStamp(modMillis: 1_700_000_000_000, pixelWidth: 4032, pixelHeight: 3024),
                dHash: 0xDEAD_BEEF_CAFE_1234,
                sharpness: nil
            ),
            "id-sharp-only": SimilarCacheRecord(
                stamp: AssetStamp(modMillis: 1_700_000_005_000, pixelWidth: 3024, pixelHeight: 4032),
                dHash: nil,
                sharpness: 1234.567890123456
            ),
            "id-both": SimilarCacheRecord(
                stamp: AssetStamp(modMillis: 123, pixelWidth: 100, pixelHeight: 200),
                dHash: 0,
                sharpness: 0.0
            ),
            "id-empty-skipped": SimilarCacheRecord(
                stamp: AssetStamp(modMillis: 1, pixelWidth: 1, pixelHeight: 1),
                dHash: nil,
                sharpness: nil
            ),
        ]

        let encoded = SimilarCacheCodec.encode(entries)
        let decoded = SimilarCacheCodec.decode(encoded)
        XCTAssertEqual(decoded.count, 3)
        XCTAssertEqual(decoded["id-hash-only"], entries["id-hash-only"])
        XCTAssertEqual(decoded["id-sharp-only"], entries["id-sharp-only"])
        XCTAssertEqual(decoded["id-both"], entries["id-both"])
        XCTAssertNil(decoded["id-empty-skipped"])
    }

    func testSimilarCacheCodecRejectsCorruptedData() {
        let valid = SimilarCacheCodec.encode([
            "s1": SimilarCacheRecord(
                stamp: AssetStamp(modMillis: 500, pixelWidth: 100, pixelHeight: 100),
                dHash: 42,
                sharpness: 99.5
            ),
        ])

        var badMagic = valid
        badMagic[0] = 0
        XCTAssertEqual(SimilarCacheCodec.decode(badMagic), [:])

        var badVersion = valid
        badVersion[4] = 2
        XCTAssertEqual(SimilarCacheCodec.decode(badVersion), [:])

        XCTAssertEqual(SimilarCacheCodec.decode(valid.prefix(valid.count - 3)), [:])

        var trailing = valid
        trailing.append(0xAA)
        XCTAssertEqual(SimilarCacheCodec.decode(trailing), [:])

        var hugeCount = valid
        hugeCount[8] = 0xFF
        hugeCount[9] = 0xFF
        hugeCount[10] = 0xFF
        hugeCount[11] = 0x7F
        XCTAssertEqual(SimilarCacheCodec.decode(hugeCount), [:])
    }

    func testAssetFilenameRuleMatchesNSStringDeletingPathExtension() {
        XCTAssertNil(AssetFilenameRule.displayStem(nil))
        let samples = [
            "",
            "IMG_001.HEIC",
            "photo.live.jpg",
            "noext",
            "trailing.",
            ".hidden",
            ".hidden.png",
            ".",
            "..",
            "dir/file.dng",
            "dir.v2/file",
            "dir/.ds",
            "中文照片.RAW",
        ]
        for sample in samples {
            let expected = (sample as NSString).deletingPathExtension
            XCTAssertEqual(AssetFilenameRule.displayStem(sample), expected, "Mismatch for \(sample)")
        }
    }
}
