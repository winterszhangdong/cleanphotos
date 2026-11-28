package com.winters.cleanphotos.domain.rules

import com.winters.cleanphotos.domain.model.PlaceName
import kotlin.math.abs
import kotlin.math.asin
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.round
import kotlin.math.sqrt

/**
 * 离线经纬度地名索引（读取 `places_v1.bin`）。
 *
 * 二进制格式（小端）：
 * - Header（16 字节）：`"CPPL"` (4B) + version `UInt16` (1) + flags `UInt16` (0) + recordCount `UInt32` + stringCount `UInt32`
 * - Records（`recordCount × 12` 字节，按 `latE5`、`lonE5` 升序排列）：`latE5: Int32`、`lonE5: Int32`、`zhIndex: UInt16`、`enIndex: UInt16`
 * - String pool（`stringCount` 条）：`utf8Len: UInt8` + `utf8Bytes[utf8Len]`
 */
class OfflinePlaceIndex private constructor(
    val records: List<Record>,
    val strings: List<String>,
) {
    data class Record(
        val latE5: Int,
        val lonE5: Int,
        val zhIndex: Int,
        val enIndex: Int,
    )

    /** 查距离 `(latitude, longitude)` 最近且不超过 `maxDistanceKm` 公里的城市/县区。 */
    fun lookup(latitude: Double, longitude: Double, maxDistanceKm: Double = DEFAULT_MAX_DISTANCE_KM): PlaceName? {
        if (records.isEmpty() ||
            !latitude.isFinite() || !longitude.isFinite() || maxDistanceKm <= 0.0 ||
            abs(latitude) > 90.0 || abs(longitude) > 180.0 ||
            (abs(latitude) < 0.0001 && abs(longitude) < 0.0001)
        ) {
            return null
        }

        val dLatE5 = ceil((maxDistanceKm / 110.574) * 100_000.0).toLong()
        val targetLatE5 = round(latitude * 100_000.0).toLong()
        val loLat = (targetLatE5 - dLatE5).coerceIn(Int.MIN_VALUE.toLong(), Int.MAX_VALUE.toLong()).toInt()
        val hiLat = (targetLatE5 + dLatE5).coerceIn(Int.MIN_VALUE.toLong(), Int.MAX_VALUE.toLong()).toInt()

        var lo = 0
        var hi = records.size
        while (lo < hi) {
            val mid = (lo + hi) ushr 1
            if (records[mid].latE5 < loLat) {
                lo = mid + 1
            } else {
                hi = mid
            }
        }

        val cosLat = max(0.05, cos(Math.toRadians(latitude)))
        val lat1 = Math.toRadians(latitude)
        val lon1 = Math.toRadians(longitude)
        val maxPlanarKm = maxDistanceKm * 1.15

        var bestDistance = maxDistanceKm
        var bestRecord: Record? = null

        var i = lo
        while (i < records.size) {
            val r = records[i]
            if (r.latE5 > hiLat) break
            val rLat = r.latE5 / 100_000.0
            val rLon = r.lonE5 / 100_000.0
            val dx = (rLon - longitude) * 111.32 * cosLat
            val dy = (rLat - latitude) * 110.574
            if (abs(dx) <= maxPlanarKm && abs(dy) <= maxPlanarKm) {
                val lat2 = Math.toRadians(rLat)
                val lon2 = Math.toRadians(rLon)
                val dPhi = lat2 - lat1
                val dLambda = lon2 - lon1
                val sinPhi = kotlin.math.sin(dPhi * 0.5)
                val sinLam = kotlin.math.sin(dLambda * 0.5)
                val a = sinPhi * sinPhi + cos(lat1) * cos(lat2) * sinLam * sinLam
                val km = 2.0 * EARTH_RADIUS_KM * asin(min(1.0, sqrt(max(0.0, a))))
                if (km <= bestDistance) {
                    bestDistance = km
                    bestRecord = r
                }
            }
            i++
        }

        val match = bestRecord ?: return null
        if (match.zhIndex !in strings.indices || match.enIndex !in strings.indices) return null
        return PlaceName(zh = strings[match.zhIndex], en = strings[match.enIndex])
    }

    /** 统计一天内所有带定位照片的主导城市（若超过 40 个坐标则均匀抽样；频次相同取最早出现）。 */
    fun dominantPlace(
        coordinates: List<Pair<Double, Double>>,
        maxDistanceKm: Double = DEFAULT_MAX_DISTANCE_KM,
    ): PlaceName? {
        if (coordinates.isEmpty()) return null
        val sampled = if (coordinates.size <= MAX_SAMPLES) {
            coordinates
        } else {
            val last = coordinates.size - 1
            List(MAX_SAMPLES) { k -> coordinates[(k * last) / (MAX_SAMPLES - 1)] }
        }

        val counts = HashMap<PlaceName, Int>()
        val firstOrder = HashMap<PlaceName, Int>()
        var order = 0
        for ((lat, lon) in sampled) {
            val place = lookup(lat, lon, maxDistanceKm) ?: continue
            counts[place] = (counts[place] ?: 0) + 1
            if (place !in firstOrder) {
                firstOrder[place] = order++
            }
        }
        var best: PlaceName? = null
        var bestCount = -1
        var bestOrder = Int.MAX_VALUE
        for ((place, count) in counts) {
            val first = firstOrder[place] ?: Int.MAX_VALUE
            if (count > bestCount || (count == bestCount && first < bestOrder)) {
                best = place
                bestCount = count
                bestOrder = first
            }
        }
        return best
    }

    companion object {
        const val DEFAULT_MAX_DISTANCE_KM = 100.0
        private const val MAX_SAMPLES = 40
        private const val EARTH_RADIUS_KM = 6371.0
        private const val MAGIC = 0x4C50_5043 // "CPPL" little-endian
        private const val VERSION = 1
        private const val HEADER_BYTES = 16
        private const val RECORD_BYTES = 12
        private val ISO_6709_REGEX = Regex("""^([+-]\d+(?:\.\d+)?)([+-]\d+(?:\.\d+)?)""")

        fun fromRecords(records: List<Record>, strings: List<String>): OfflinePlaceIndex =
            OfflinePlaceIndex(
                records = records.sortedWith(compareBy<Record> { it.latE5 }.thenBy { it.lonE5 }),
                strings = strings,
            )

        fun fromBytes(data: ByteArray): OfflinePlaceIndex? {
            if (data.size < HEADER_BYTES) return null
            if (readInt32LE(data, 0) != MAGIC || readUInt16LE(data, 4) != VERSION) return null
            val recCountLong = readUInt32LE(data, 8)
            val strCountLong = readUInt32LE(data, 12)
            if (recCountLong > Int.MAX_VALUE.toLong() || strCountLong > Int.MAX_VALUE.toLong()) return null

            val recCount = recCountLong.toInt()
            val strCount = strCountLong.toInt()
            val poolStartLong = HEADER_BYTES.toLong() + recCountLong * RECORD_BYTES
            if (poolStartLong > data.size.toLong()) return null

            val parsedStrings = ArrayList<String>(strCount)
            var cursor = poolStartLong.toInt()
            for (sIdx in 0 until strCount) {
                if (cursor >= data.size) return null
                val len = data[cursor].toInt() and 0xFF
                cursor++
                if (cursor + len > data.size) return null
                parsedStrings.add(String(data, cursor, len, Charsets.UTF_8))
                cursor += len
            }
            if (cursor != data.size) return null

            val parsedRecords = ArrayList<Record>(recCount)
            var recOffset = HEADER_BYTES
            for (rIdx in 0 until recCount) {
                val latE5 = readInt32LE(data, recOffset)
                val lonE5 = readInt32LE(data, recOffset + 4)
                val zi = readUInt16LE(data, recOffset + 8)
                val ei = readUInt16LE(data, recOffset + 10)
                if (zi >= parsedStrings.size || ei >= parsedStrings.size) return null
                parsedRecords.add(Record(latE5 = latE5, lonE5 = lonE5, zhIndex = zi, enIndex = ei))
                recOffset += RECORD_BYTES
            }
            return OfflinePlaceIndex(parsedRecords, parsedStrings)
        }

        /** 解析视频 METADATA_KEY_LOCATION（ISO-6709 格式，如 `+24.4798+118.0894/` 或 `+37.7749-122.4194+010.0/`）。 */
        fun parseIso6709Location(raw: String?): Pair<Double, Double>? {
            if (raw.isNullOrBlank()) return null
            val match = ISO_6709_REGEX.find(raw.trim()) ?: return null
            val lat = match.groupValues[1].toDoubleOrNull() ?: return null
            val lon = match.groupValues[2].toDoubleOrNull() ?: return null
            if (!lat.isFinite() || !lon.isFinite()) return null
            if (abs(lat) > 90.0 || abs(lon) > 180.0) return null
            if (abs(lat) < 0.0001 && abs(lon) < 0.0001) return null
            return lat to lon
        }

        private fun readUInt16LE(data: ByteArray, offset: Int): Int =
            (data[offset].toInt() and 0xFF) or ((data[offset + 1].toInt() and 0xFF) shl 8)

        private fun readUInt32LE(data: ByteArray, offset: Int): Long =
            (data[offset].toLong() and 0xFFL) or
                ((data[offset + 1].toLong() and 0xFFL) shl 8) or
                ((data[offset + 2].toLong() and 0xFFL) shl 16) or
                ((data[offset + 3].toLong() and 0xFFL) shl 24)

        private fun readInt32LE(data: ByteArray, offset: Int): Int =
            readUInt32LE(data, offset).toInt()
    }
}
