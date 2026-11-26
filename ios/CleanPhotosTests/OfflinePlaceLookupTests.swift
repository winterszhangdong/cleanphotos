import Foundation
import XCTest

final class OfflinePlaceLookupTests: XCTestCase {
    private func makeBinary(records: [(lat: Double, lon: Double, zh: String, en: String)]) -> Data {
        var strings: [String] = []
        var idxMap: [String: UInt16] = [:]
        func intern(_ s: String) -> UInt16 {
            if let existing = idxMap[s] { return existing }
            let idx = UInt16(strings.count)
            strings.append(s)
            idxMap[s] = idx
            return idx
        }

        let sorted = records.map { r -> (Int32, Int32, UInt16, UInt16) in
            let latE5 = Int32((r.lat * 100_000.0).rounded())
            let lonE5 = Int32((r.lon * 100_000.0).rounded())
            return (latE5, lonE5, intern(r.zh), intern(r.en))
        }.sorted { lhs, rhs in
            if lhs.0 != rhs.0 { return lhs.0 < rhs.0 }
            return lhs.1 < rhs.1
        }

        var data = Data()
        func appendLE<T: FixedWidthInteger>(_ v: T) {
            var le = v.littleEndian
            withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
        }
        // "CPPL"
        data.append(contentsOf: [0x43, 0x50, 0x50, 0x4C])
        appendLE(UInt16(1))
        appendLE(UInt16(0))
        appendLE(UInt32(sorted.count))
        appendLE(UInt32(strings.count))
        for rec in sorted {
            appendLE(rec.0)
            appendLE(rec.1)
            appendLE(rec.2)
            appendLE(rec.3)
        }
        for s in strings {
            let utf8 = s.data(using: .utf8)!
            data.append(UInt8(utf8.count))
            data.append(utf8)
        }
        return data
    }

    func testRoundTripAndEdgeCases() {
        let data = makeBinary(records: [
            (39.9042, 116.4074, "北京", "Beijing"),
            (24.4798, 118.0894, "厦门", "Xiamen"),
        ])
        let index = OfflinePlaceIndex(data: data)
        XCTAssertNotNil(index)
        XCTAssertEqual(index?.lookup(latitude: 24.45, longitude: 118.08), PlaceName(zh: "厦门", en: "Xiamen"))
        XCTAssertEqual(index?.lookup(latitude: 39.92, longitude: 116.44)?.localized(zh: false), "Beijing")
        // Null island & invalid coords rejected
        XCTAssertNil(index?.lookup(latitude: 0, longitude: 0))
        XCTAssertNil(index?.lookup(latitude: .nan, longitude: 116))
        XCTAssertNil(index?.lookup(latitude: 95, longitude: 116))
        // > 100 km away returns nil
        XCTAssertNil(index?.lookup(latitude: 31.23, longitude: 121.47))
    }

    func testMalformedBinaryReturnsNil() {
        XCTAssertNil(OfflinePlaceIndex(data: Data()))
        XCTAssertNil(OfflinePlaceIndex(data: Data("BAD!".utf8)))
        var truncated = makeBinary(records: [(24.48, 118.09, "厦门", "Xiamen")])
        truncated.removeLast()
        XCTAssertNil(OfflinePlaceIndex(data: truncated))
    }

    func testDominantPlaceCountsAndTieBreaksByEarliest() {
        let index = OfflinePlaceIndex(
            records: [
                .init(latE5: 2_447_980, lonE5: 11_808_940, zhIndex: 0, enIndex: 1),
                .init(latE5: 2_560_650, lonE5: 10_026_760, zhIndex: 2, enIndex: 3),
            ],
            strings: ["厦门", "Xiamen", "大理", "Dali"]
        )

        let dominant = index.dominantPlace(coordinates: [
            (25.60, 100.26),
            (24.48, 118.09),
            (24.47, 118.08),
        ])
        XCTAssertEqual(dominant, PlaceName(zh: "厦门", en: "Xiamen"))

        // Tie: 1 Xiamen, 1 Dali -> earliest wins (Dali)
        let tied = index.dominantPlace(coordinates: [
            (25.60, 100.26),
            (24.48, 118.09),
        ])
        XCTAssertEqual(tied, PlaceName(zh: "大理", en: "Dali"))
    }

    func testBundledPlacesDatabaseCoverage() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("CleanPhotos/Resources/places_v1.bin")
        let data = try Data(contentsOf: url)
        let index = try XCTUnwrap(OfflinePlaceIndex(data: data))
        XCTAssertGreaterThan(index.records.count, 8_000)

        let cases: [(Double, Double, String, String)] = [
            (39.9219, 116.4435, "北京", "Beijing"),
            (31.2215, 121.5444, "上海", "Shanghai"),
            (24.4455, 118.0825, "厦门", "Xiamen"),
            (30.2592, 120.1303, "杭州", "Hangzhou"),
            (24.7753, 110.4969, "阳朔", "Yangshuo"),
            (25.6961, 100.1636, "大理", "Dali"),
            (27.8269, 99.7064, "香格里拉", "Shangri-La"),
            (30.6586, 104.0648, "成都", "Chengdu"),
            (18.2528, 109.5119, "三亚", "Sanya"),
            (25.0330, 121.5654, "台北", "Taipei"),
            (22.3193, 114.1694, "香港", "Hong Kong"),
            (35.6762, 139.6503, "东京", "Tokyo"),
            (35.0116, 135.7681, "京都", "Kyoto"),
            (37.5665, 126.9780, "首尔", "Seoul"),
            (13.7563, 100.5018, "曼谷", "Bangkok"),
            (1.3521, 103.8198, "新加坡", "Singapore"),
            (48.8566, 2.3522, "巴黎", "Paris"),
            (51.5074, -0.1278, "伦敦", "London"),
            (40.7128, -74.0060, "纽约", "New York"),
            (37.7749, -122.4194, "旧金山", "San Francisco"),
            (-33.8688, 151.2093, "悉尼", "Sydney"),
        ]
        for (lat, lon, wantZh, wantEn) in cases {
            let hit = index.lookup(latitude: lat, longitude: lon)
            XCTAssertEqual(hit?.zh, wantZh, "Mismatch zh at (\(lat), \(lon))")
            XCTAssertEqual(hit?.en, wantEn, "Mismatch en at (\(lat), \(lon))")
        }
        XCTAssertNil(index.lookup(latitude: 20.0, longitude: -150.0))
    }
}
