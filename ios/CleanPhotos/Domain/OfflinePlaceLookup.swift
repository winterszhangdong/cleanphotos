import Foundation

/// 双语地名（纯值类型，不依赖 CoreLocation / UIKit）。
struct PlaceName: Equatable, Hashable, Sendable {
    let zh: String
    let en: String

    func localized(zh isZh: Bool) -> String {
        isZh ? zh : en
    }
}

/// 离线经纬度地名索引（读取 `places_v1.bin`）。
///
/// 二进制格式（小端）：
/// - Header（16 字节）：`"CPPL"` (4B) + version `UInt16` (1) + flags `UInt16` (0) + recordCount `UInt32` + stringCount `UInt32`
/// - Records（`recordCount × 12` 字节，按 `latE5`、`lonE5` 升序排列）：`latE5: Int32`、`lonE5: Int32`、`zhIndex: UInt16`、`enIndex: UInt16`
/// - String pool（`stringCount` 条）：`utf8Len: UInt8` + `utf8Bytes[utf8Len]`
struct OfflinePlaceIndex: Sendable {
    struct Record: Equatable, Sendable {
        let latE5: Int32
        let lonE5: Int32
        let zhIndex: UInt16
        let enIndex: UInt16
    }

    let records: [Record]
    let strings: [String]

    private static let magic: UInt32 = 0x4C50_5043 // "CPPL" little-endian
    private static let version: UInt16 = 1
    private static let headerBytes = 16
    private static let recordBytes = 12

    init?(data: Data) {
        guard data.count >= Self.headerBytes else { return nil }
        let base = data.startIndex
        guard Self.readUInt32LE(data, at: base) == Self.magic,
              Self.readUInt16LE(data, at: base + 4) == Self.version else {
            return nil
        }
        let recCount = Int(Self.readUInt32LE(data, at: base + 8))
        let strCount = Int(Self.readUInt32LE(data, at: base + 12))
        guard recCount >= 0, strCount >= 0 else { return nil }
        let recordsByteLen = recCount * Self.recordBytes
        let poolStart = base + Self.headerBytes + recordsByteLen
        guard poolStart <= data.endIndex else { return nil }

        var parsedStrings: [String] = []
        parsedStrings.reserveCapacity(strCount)
        var cursor = poolStart
        for _ in 0..<strCount {
            guard cursor < data.endIndex else { return nil }
            let len = Int(data[cursor])
            cursor = data.index(after: cursor)
            guard cursor + len <= data.endIndex else { return nil }
            let slice = data[cursor..<(cursor + len)]
            parsedStrings.append(String(decoding: slice, as: UTF8.self))
            cursor += len
        }
        guard cursor == data.endIndex else { return nil }

        var parsedRecords: [Record] = []
        parsedRecords.reserveCapacity(recCount)
        var recOffset = base + Self.headerBytes
        for _ in 0..<recCount {
            let latE5 = Self.readInt32LE(data, at: recOffset)
            let lonE5 = Self.readInt32LE(data, at: recOffset + 4)
            let zi = Self.readUInt16LE(data, at: recOffset + 8)
            let ei = Self.readUInt16LE(data, at: recOffset + 10)
            guard Int(zi) < parsedStrings.count, Int(ei) < parsedStrings.count else { return nil }
            parsedRecords.append(Record(latE5: latE5, lonE5: lonE5, zhIndex: zi, enIndex: ei))
            recOffset += Self.recordBytes
        }

        self.records = parsedRecords
        self.strings = parsedStrings
    }

    init(records: [Record], strings: [String]) {
        self.records = records.sorted {
            if $0.latE5 != $1.latE5 { return $0.latE5 < $1.latE5 }
            return $0.lonE5 < $1.lonE5
        }
        self.strings = strings
    }

    /// 查距离 `(latitude, longitude)` 最近且不超过 `maxDistanceKm` 公里的城市/县区。
    func lookup(latitude: Double, longitude: Double, maxDistanceKm: Double = 100.0) -> PlaceName? {
        guard !records.isEmpty,
              latitude.isFinite, longitude.isFinite, maxDistanceKm > 0,
              abs(latitude) <= 90, abs(longitude) <= 180,
              !(abs(latitude) < 0.0001 && abs(longitude) < 0.0001) else {
            return nil
        }

        let dLatE5 = Int32(ceil((maxDistanceKm / 110.574) * 100_000.0))
        let targetLatE5 = Int32((latitude * 100_000.0).rounded())
        let loLat = targetLatE5.subtractingReportingOverflow(dLatE5).overflow ? Int32.min : targetLatE5 - dLatE5
        let hiLat = targetLatE5.addingReportingOverflow(dLatE5).overflow ? Int32.max : targetLatE5 + dLatE5

        var lo = 0
        var hi = records.count
        while lo < hi {
            let mid = (lo + hi) >> 1
            if records[mid].latE5 < loLat {
                lo = mid + 1
            } else {
                hi = mid
            }
        }

        let cosLat = max(0.05, cos(latitude * .pi / 180.0))
        let lat1 = latitude * .pi / 180.0
        let lon1 = longitude * .pi / 180.0
        let earthRadiusKm = 6371.0
        let maxPlanarKm = maxDistanceKm * 1.15

        var bestDistance = maxDistanceKm
        var bestRecord: Record?

        var i = lo
        while i < records.count {
            let r = records[i]
            if r.latE5 > hiLat { break }
            let rLat = Double(r.latE5) / 100_000.0
            let rLon = Double(r.lonE5) / 100_000.0
            let dx = (rLon - longitude) * 111.32 * cosLat
            let dy = (rLat - latitude) * 110.574
            if abs(dx) <= maxPlanarKm && abs(dy) <= maxPlanarKm {
                let lat2 = rLat * .pi / 180.0
                let lon2 = rLon * .pi / 180.0
                let dPhi = lat2 - lat1
                let dLambda = lon2 - lon1
                let sinPhi = sin(dPhi * 0.5)
                let sinLam = sin(dLambda * 0.5)
                let a = sinPhi * sinPhi + cos(lat1) * cos(lat2) * sinLam * sinLam
                let km = 2.0 * earthRadiusKm * asin(min(1.0, sqrt(max(0.0, a))))
                if km <= bestDistance {
                    bestDistance = km
                    bestRecord = r
                }
            }
            i += 1
        }

        guard let bestRecord else { return nil }
        let zi = Int(bestRecord.zhIndex)
        let ei = Int(bestRecord.enIndex)
        guard zi < strings.count, ei < strings.count else { return nil }
        return PlaceName(zh: strings[zi], en: strings[ei])
    }

    /// 统计一天内所有带定位照片的主导城市（若超过 40 个坐标则均匀抽样；频次相同取最早出现）。
    func dominantPlace(coordinates: [(lat: Double, lon: Double)], maxDistanceKm: Double = 100.0) -> PlaceName? {
        guard !coordinates.isEmpty else { return nil }
        let sampled: [(lat: Double, lon: Double)]
        if coordinates.count <= 40 {
            sampled = coordinates
        } else {
            var picks: [(lat: Double, lon: Double)] = []
            picks.reserveCapacity(40)
            let last = coordinates.count - 1
            for k in 0..<40 {
                let idx = (k * last) / 39
                picks.append(coordinates[idx])
            }
            sampled = picks
        }

        var counts: [PlaceName: Int] = [:]
        var firstOrder: [PlaceName: Int] = [:]
        var order = 0
        for coord in sampled {
            guard let place = lookup(latitude: coord.lat, longitude: coord.lon, maxDistanceKm: maxDistanceKm) else {
                continue
            }
            counts[place, default: 0] += 1
            if firstOrder[place] == nil {
                firstOrder[place] = order
                order += 1
            }
        }
        return counts.max { a, b in
            if a.value != b.value { return a.value < b.value }
            return (firstOrder[a.key] ?? Int.max) > (firstOrder[b.key] ?? Int.max)
        }?.key
    }

    private static func readUInt16LE(_ data: Data, at offset: Int) -> UInt16 {
        UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private static func readUInt32LE(_ data: Data, at offset: Int) -> UInt32 {
        UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }

    private static func readInt32LE(_ data: Data, at offset: Int) -> Int32 {
        Int32(bitPattern: readUInt32LE(data, at: offset))
    }
}
