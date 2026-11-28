package com.winters.cleanphotos.domain.rules

import com.winters.cleanphotos.domain.model.PlaceName
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test
import java.io.ByteArrayOutputStream
import java.io.File
import kotlin.math.roundToInt

class OfflinePlaceIndexTest {

    @Test
    fun roundTripBinaryEncodingAndLookup() {
        val bytes = buildBinaryIndex(
            records = listOf(
                Triple(39.9042, 116.4074, "北京" to "Beijing"),
                Triple(24.4798, 118.0894, "厦门" to "Xiamen"),
            ),
        )
        val index = OfflinePlaceIndex.fromBytes(bytes)
        assertNotNull(index)
        index!!
        assertEquals(2, index.records.size)

        val beijing = index.lookup(39.91, 116.41)
        assertEquals(PlaceName("北京", "Beijing"), beijing)

        val xiamen = index.lookup(24.48, 118.09)
        assertEquals(PlaceName("厦门", "Xiamen"), xiamen)
    }

    @Test
    fun malformedOrTruncatedBytesAreRejected() {
        assertNull(OfflinePlaceIndex.fromBytes(byteArrayOf()))
        assertNull(OfflinePlaceIndex.fromBytes("NOPE\u0001\u0000\u0000\u0000\u0000\u0000\u0000\u0000\u0000\u0000\u0000\u0000".toByteArray()))

        val valid = buildBinaryIndex(listOf(Triple(39.9042, 116.4074, "北京" to "Beijing")))
        assertNull(OfflinePlaceIndex.fromBytes(valid.copyOf(valid.size - 1)))
        assertNull(OfflinePlaceIndex.fromBytes(valid + byteArrayOf(0x7F)))
    }

    @Test
    fun filtersNullIslandAndInvalidCoordinates() {
        val zeroCoord = OfflinePlaceIndex.fromRecords(
            records = listOf(OfflinePlaceIndex.Record(0, 0, 0, 1)),
            strings = listOf("零岛", "NullIsland"),
        )
        assertNull(zeroCoord.lookup(0.0, 0.0))
        assertNull(zeroCoord.lookup(0.00002, -0.00002))
        assertNull(zeroCoord.lookup(Double.NaN, 116.4))
        assertNull(zeroCoord.lookup(39.9, Double.POSITIVE_INFINITY))
        assertNull(zeroCoord.lookup(91.0, 0.0))
        assertNull(zeroCoord.lookup(0.0, 181.0))
    }

    @Test
    fun enforcesMaxDistanceBoundary() {
        // 北京 (39.9042, 116.4074)；约 111 km 以北（纬度 +1.0 度）超出 100 km 上限
        val index = OfflinePlaceIndex.fromRecords(
            records = listOf(
                OfflinePlaceIndex.Record(
                    latE5 = (39.9042 * 100_000).roundToInt(),
                    lonE5 = (116.4074 * 100_000).roundToInt(),
                    zhIndex = 0,
                    enIndex = 1,
                ),
            ),
            strings = listOf("北京", "Beijing"),
        )
        // ~60 km 以内命中
        assertEquals(PlaceName("北京", "Beijing"), index.lookup(40.40, 116.4074, maxDistanceKm = 100.0))
        // ~111 km 以外返回 null
        assertNull(index.lookup(40.91, 116.4074, maxDistanceKm = 100.0))
    }

    @Test
    fun dominantPlaceUsesModeAndEarliestTieBreakAndSamplesLargeInput() {
        val beijing = 39.9042 to 116.4074
        val shanghai = 31.2304 to 121.4737
        val index = OfflinePlaceIndex.fromBytes(
            buildBinaryIndex(
                listOf(
                    Triple(beijing.first, beijing.second, "北京" to "Beijing"),
                    Triple(shanghai.first, shanghai.second, "上海" to "Shanghai"),
                ),
            ),
        )!!

        // 众数胜出
        assertEquals(
            PlaceName("上海", "Shanghai"),
            index.dominantPlace(listOf(beijing, shanghai, shanghai)),
        )
        // 频次相同时取最早出现
        assertEquals(
            PlaceName("北京", "Beijing"),
            index.dominantPlace(listOf(beijing, shanghai)),
        )
        // 超过 40 个坐标均匀抽样仍取占多数的城市
        val large = List(20) { beijing } + List(60) { shanghai }
        assertEquals(PlaceName("上海", "Shanghai"), index.dominantPlace(large))
    }

    @Test
    fun parsesIso6709VideoLocationMetadata() {
        val xiamen = OfflinePlaceIndex.parseIso6709Location("+24.4798+118.0894/")
        assertEquals(24.4798 to 118.0894, xiamen)

        val sf = OfflinePlaceIndex.parseIso6709Location("+37.7749-122.4194+010.0CRSWGS_84/")
        assertEquals(37.7749 to -122.4194, sf)

        assertNull(OfflinePlaceIndex.parseIso6709Location("+00.0000+000.0000/"))
        assertNull(OfflinePlaceIndex.parseIso6709Location(null))
        assertNull(OfflinePlaceIndex.parseIso6709Location("invalid"))
    }

    @Test
    fun bundledPlacesAssetResolvesKnownCitiesAndReturnsNullInOpenOcean() {
        val asset = listOf(
            File("src/main/assets/places_v1.bin"),
            File("app/src/main/assets/places_v1.bin"),
        ).first { it.isFile }
        val index = OfflinePlaceIndex.fromBytes(asset.readBytes())
        assertNotNull(index)
        index!!

        assertEquals(PlaceName("北京", "Beijing"), index.lookup(39.9042, 116.4074))
        assertEquals(PlaceName("厦门", "Xiamen"), index.lookup(24.4798, 118.0894))
        assertEquals(PlaceName("东京", "Tokyo"), index.lookup(35.6762, 139.6503))
        assertNull(index.lookup(0.0, -30.0))
    }

    private fun buildBinaryIndex(
        records: List<Triple<Double, Double, Pair<String, String>>>,
    ): ByteArray {
        val pool = ArrayList<String>()
        val rawRecords = records.map { (lat, lon, names) ->
            val zi = pool.size.also { pool.add(names.first) }
            val ei = pool.size.also { pool.add(names.second) }
            OfflinePlaceIndex.Record(
                latE5 = (lat * 100_000.0).roundToInt(),
                lonE5 = (lon * 100_000.0).roundToInt(),
                zhIndex = zi,
                enIndex = ei,
            )
        }.sortedWith(compareBy<OfflinePlaceIndex.Record> { it.latE5 }.thenBy { it.lonE5 })

        val out = ByteArrayOutputStream()
        fun writeUInt16LE(v: Int) {
            out.write(v and 0xFF)
            out.write((v ushr 8) and 0xFF)
        }
        fun writeInt32LE(v: Int) {
            out.write(v and 0xFF)
            out.write((v ushr 8) and 0xFF)
            out.write((v ushr 16) and 0xFF)
            out.write((v ushr 24) and 0xFF)
        }

        out.write("CPPL".toByteArray(Charsets.US_ASCII))
        writeUInt16LE(1)
        writeUInt16LE(0)
        writeInt32LE(rawRecords.size)
        writeInt32LE(pool.size)
        for (r in rawRecords) {
            writeInt32LE(r.latE5)
            writeInt32LE(r.lonE5)
            writeUInt16LE(r.zhIndex)
            writeUInt16LE(r.enIndex)
        }
        for (s in pool) {
            val bytes = s.toByteArray(Charsets.UTF_8)
            out.write(bytes.size and 0xFF)
            out.write(bytes)
        }
        return out.toByteArray()
    }
}
