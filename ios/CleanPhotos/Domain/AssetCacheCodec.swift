import Foundation

/// 资产一致性校验标记：用于判断缓存的字节数、文件名、dHash 与清晰度是否仍有效。
struct AssetStamp: Equatable, Sendable {
    var modMillis: Int64
    var pixelWidth: Int32
    var pixelHeight: Int32
}

struct AssetFactRecord: Equatable, Sendable {
    var stamp: AssetStamp
    var bytes: Int64
    var originalFilename: String?
}

struct SimilarCacheRecord: Equatable, Sendable {
    var stamp: AssetStamp
    var dHash: UInt64?
    var sharpness: Double?
}

/// 纯 Swift 文件名处理（替代逐张调用 `(s as NSString).deletingPathExtension` 带来的桥接开销）。
enum AssetFilenameRule {
    static func displayStem(_ originalFilename: String?) -> String? {
        guard let originalFilename else { return nil }
        guard !originalFilename.isEmpty else { return originalFilename }
        let nameStart = originalFilename.lastIndex(of: "/").map { originalFilename.index(after: $0) } ?? originalFilename.startIndex
        let tail = originalFilename[nameStart...]
        guard tail != ".", tail != ".." else { return originalFilename }
        guard let dot = tail.lastIndex(of: "."), dot > nameStart, tail.index(after: dot) < tail.endIndex else {
            return originalFilename
        }
        return String(originalFilename[..<dot])
    }
}

private struct BinaryWriter {
    var data = Data()

    mutating func writeUInt8(_ value: UInt8) {
        data.append(value)
    }

    mutating func writeUInt16(_ value: UInt16) {
        var le = value.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }

    mutating func writeUInt32(_ value: UInt32) {
        var le = value.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }

    mutating func writeInt32(_ value: Int32) {
        var le = value.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }

    mutating func writeInt64(_ value: Int64) {
        var le = value.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }

    mutating func writeUInt64(_ value: UInt64) {
        var le = value.littleEndian
        withUnsafeBytes(of: &le) { data.append(contentsOf: $0) }
    }

    mutating func patchUInt32(_ value: UInt32, at offset: Int) {
        var le = value.littleEndian
        withUnsafeBytes(of: &le) { bytes in
            data.replaceSubrange(offset..<(offset + 4), with: bytes)
        }
    }

    /// Release `-O` 会把 `String.UTF8View` 内联进字典循环，触发 Swift 6.2 所有权断言并整包编译失败。
    /// 单独成函数后借用范围收在这一层，字节布局不变。
    @inline(never)
    mutating func writeString(_ value: String) -> Bool {
        guard let utf8 = value.data(using: .utf8), utf8.count < Int(UInt16.max) else { return false }
        writeUInt16(UInt16(utf8.count))
        data.append(utf8)
        return true
    }

    @inline(never)
    mutating func writeOptionalString(_ value: String?) {
        guard let value else {
            writeUInt16(UInt16.max)
            return
        }
        guard let utf8 = value.data(using: .utf8), utf8.count < Int(UInt16.max) else {
            writeUInt16(UInt16.max)
            return
        }
        writeUInt16(UInt16(utf8.count))
        data.append(utf8)
    }
}

private struct BinaryReader {
    private let data: Data
    private(set) var offset: Data.Index

    init(_ data: Data) {
        self.data = data
        self.offset = data.startIndex
    }

    var remainingBytes: Int {
        data.endIndex - offset
    }

    mutating func readUInt8() -> UInt8? {
        guard offset < data.endIndex else { return nil }
        let value = data[offset]
        offset = data.index(after: offset)
        return value
    }

    mutating func readUInt16() -> UInt16? {
        var le: UInt16 = 0
        guard readAligned(&le) else { return nil }
        return UInt16(littleEndian: le)
    }

    mutating func readUInt32() -> UInt32? {
        var le: UInt32 = 0
        guard readAligned(&le) else { return nil }
        return UInt32(littleEndian: le)
    }

    mutating func readInt32() -> Int32? {
        var le: Int32 = 0
        guard readAligned(&le) else { return nil }
        return Int32(littleEndian: le)
    }

    mutating func readInt64() -> Int64? {
        var le: Int64 = 0
        guard readAligned(&le) else { return nil }
        return Int64(littleEndian: le)
    }

    mutating func readUInt64() -> UInt64? {
        var le: UInt64 = 0
        guard readAligned(&le) else { return nil }
        return UInt64(littleEndian: le)
    }

    mutating func readString() -> String? {
        guard let len = readUInt16(), len != UInt16.max else { return nil }
        let count = Int(len)
        guard remainingBytes >= count else { return nil }
        let end = offset + count
        let slice = data[offset..<end]
        offset = end
        return String(data: slice, encoding: .utf8)
    }

    mutating func readOptionalString() -> (ok: Bool, value: String?) {
        guard let len = readUInt16() else { return (false, nil) }
        if len == UInt16.max { return (true, nil) }
        let count = Int(len)
        guard remainingBytes >= count else { return (false, nil) }
        let end = offset + count
        let slice = data[offset..<end]
        offset = end
        guard let str = String(data: slice, encoding: .utf8) else { return (false, nil) }
        return (true, str)
    }

    private mutating func readAligned<T>(_ out: inout T) -> Bool {
        let size = MemoryLayout<T>.size
        guard remainingBytes >= size else { return false }
        let end = offset + size
        _ = withUnsafeMutableBytes(of: &out) { dst in
            data.copyBytes(to: dst, from: offset..<end)
        }
        offset = end
        return true
    }
}

/// 资产文件信息磁盘缓存编解码（魔数 `"CPFC"` + 版本 1，小端对齐安全格式）。
enum AssetFactsCacheCodec {
    private static let magic: UInt32 = 0x4350_4643
    private static let version: UInt32 = 1
    private static let minRecordBytes = 28

    static func encode(_ entries: [String: AssetFactRecord]) -> Data {
        var writer = BinaryWriter()
        writer.data.reserveCapacity(12 + entries.count * 64)
        writer.writeUInt32(magic)
        writer.writeUInt32(version)
        let countOffset = writer.data.count
        writer.writeUInt32(0)

        var written: UInt32 = 0
        for (id, record) in entries {
            let startCount = writer.data.count
            guard writer.writeString(id) else {
                writer.data.removeSubrange(startCount..<writer.data.count)
                continue
            }
            writer.writeInt64(record.stamp.modMillis)
            writer.writeInt32(record.stamp.pixelWidth)
            writer.writeInt32(record.stamp.pixelHeight)
            writer.writeInt64(record.bytes)
            writer.writeOptionalString(record.originalFilename)
            written &+= 1
        }
        writer.patchUInt32(written, at: countOffset)
        return writer.data
    }

    static func decode(_ data: Data) -> [String: AssetFactRecord] {
        var reader = BinaryReader(data)
        guard reader.readUInt32() == magic,
              reader.readUInt32() == version,
              let count = reader.readUInt32() else {
            return [:]
        }
        let n = Int(count)
        guard n >= 0, n <= reader.remainingBytes / minRecordBytes else { return [:] }
        var out: [String: AssetFactRecord] = [:]
        out.reserveCapacity(n)
        for _ in 0..<n {
            guard let id = reader.readString(),
                  let modMillis = reader.readInt64(),
                  let pixelWidth = reader.readInt32(),
                  let pixelHeight = reader.readInt32(),
                  let bytes = reader.readInt64() else {
                return [:]
            }
            let nameResult = reader.readOptionalString()
            guard nameResult.ok else { return [:] }
            out[id] = AssetFactRecord(
                stamp: AssetStamp(modMillis: modMillis, pixelWidth: pixelWidth, pixelHeight: pixelHeight),
                bytes: bytes,
                originalFilename: nameResult.value
            )
        }
        guard reader.remainingBytes == 0 else { return [:] }
        return out
    }
}

/// 相似照片 dHash / 清晰度磁盘缓存编解码（魔数 `"CPSC"` + 版本 1，小端对齐安全格式）。
enum SimilarCacheCodec {
    private static let magic: UInt32 = 0x4350_5343
    private static let version: UInt32 = 1
    private static let minRecordBytes = 35

    static func encode(_ entries: [String: SimilarCacheRecord]) -> Data {
        var writer = BinaryWriter()
        writer.data.reserveCapacity(12 + entries.count * 64)
        writer.writeUInt32(magic)
        writer.writeUInt32(version)
        let countOffset = writer.data.count
        writer.writeUInt32(0)

        var written: UInt32 = 0
        for (id, record) in entries {
            guard record.dHash != nil || record.sharpness != nil else { continue }
            let startCount = writer.data.count
            guard writer.writeString(id) else {
                writer.data.removeSubrange(startCount..<writer.data.count)
                continue
            }
            writer.writeInt64(record.stamp.modMillis)
            writer.writeInt32(record.stamp.pixelWidth)
            writer.writeInt32(record.stamp.pixelHeight)
            var flags: UInt8 = 0
            if record.dHash != nil { flags |= 0x01 }
            if record.sharpness != nil { flags |= 0x02 }
            writer.writeUInt8(flags)
            writer.writeUInt64(record.dHash ?? 0)
            writer.writeUInt64(record.sharpness?.bitPattern ?? 0)
            written &+= 1
        }
        writer.patchUInt32(written, at: countOffset)
        return writer.data
    }

    static func decode(_ data: Data) -> [String: SimilarCacheRecord] {
        var reader = BinaryReader(data)
        guard reader.readUInt32() == magic,
              reader.readUInt32() == version,
              let count = reader.readUInt32() else {
            return [:]
        }
        let n = Int(count)
        guard n >= 0, n <= reader.remainingBytes / minRecordBytes else { return [:] }
        var out: [String: SimilarCacheRecord] = [:]
        out.reserveCapacity(n)
        for _ in 0..<n {
            guard let id = reader.readString(),
                  let modMillis = reader.readInt64(),
                  let pixelWidth = reader.readInt32(),
                  let pixelHeight = reader.readInt32(),
                  let flags = reader.readUInt8(),
                  let hashVal = reader.readUInt64(),
                  let sharpBits = reader.readUInt64() else {
                return [:]
            }
            let dHash: UInt64? = (flags & 0x01) != 0 ? hashVal : nil
            let sharp: Double?
            if (flags & 0x02) != 0 {
                let decoded = Double(bitPattern: sharpBits)
                sharp = decoded.isNaN ? nil : decoded
            } else {
                sharp = nil
            }
            out[id] = SimilarCacheRecord(
                stamp: AssetStamp(modMillis: modMillis, pixelWidth: pixelWidth, pixelHeight: pixelHeight),
                dHash: dHash,
                sharpness: sharp
            )
        }
        guard reader.remainingBytes == 0 else { return [:] }
        return out
    }
}
