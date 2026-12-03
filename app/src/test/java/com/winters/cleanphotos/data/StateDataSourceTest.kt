package com.winters.cleanphotos.data

import io.mockk.verify
import io.mockk.every
import com.winters.cleanphotos.fake.FakePhotoRepository
import com.winters.cleanphotos.data.repository.AlbumRepositoryImpl
import com.winters.cleanphotos.data.datasource.MediaStoreAlbumDataSource
import com.winters.cleanphotos.data.datasource.AppFilingLogDataSource
import com.winters.cleanphotos.domain.model.AppPendingFilingEntry
import com.winters.cleanphotos.domain.model.PhotoAlbum
import androidx.datastore.preferences.core.edit
import com.winters.cleanphotos.data.datasource.AppPendingFilingDataSource
import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.PreferenceDataStoreFactory
import androidx.datastore.preferences.core.Preferences
import com.winters.cleanphotos.domain.model.SwipeSideEffects
import com.winters.cleanphotos.TestPhotoData.createTestPhoto
import com.winters.cleanphotos.data.datasource.AppFavoriteStateDataSource
import com.winters.cleanphotos.data.datasource.AppSeenStateDataSource
import com.winters.cleanphotos.data.datasource.AppTrashStateDataSource
import com.winters.cleanphotos.data.repository.ReviewRepositoryImpl
import com.winters.cleanphotos.data.preferences.UserPreferencesDataSource
import io.mockk.mockk
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.nio.file.Files

/** 单张操作合成一次写入后语义不变；其它键的写入不让垃圾桶 / 收藏流重复发射。 */
class StateDataSourceTest {
    private val dir: File = Files.createTempDirectory("state-ds").toFile()
    private val scope = CoroutineScope(Dispatchers.IO + SupervisorJob())
    private val realStore = PreferenceDataStoreFactory.create(scope = scope) { File(dir, "t.preferences_pb") }
    /** 数一下真正写文件的次数（edit 走 updateData）。 */
    private var writes = 0
    private val dataStore = object : DataStore<Preferences> by realStore {
        override suspend fun updateData(transform: suspend (t: Preferences) -> Preferences): Preferences {
            writes++
            return realStore.updateData(transform)
        }
    }
    private val favorites = AppFavoriteStateDataSource(dataStore)
    private val trash = AppTrashStateDataSource(dataStore)
    private val seen = AppSeenStateDataSource(dataStore)
    private val repo = ReviewRepositoryImpl(mockk(relaxed = true), trash, favorites, seen, UserPreferencesDataSource(dataStore), AppPendingFilingDataSource(dataStore))

    @After
    fun tearDown() {
        scope.cancel()
        dir.deleteRecursively()
    }

    @Test
    fun `单张移入垃圾桶_快照收藏_移除收藏_标记看过_恢复后收藏回来`() = runBlocking {
        val p = createTestPhoto(1)
        repo.favoritePhoto(p)
        val favoritedAt = favorites.observeEntries().first().single().favoritedAt
        assertEquals(setOf(1L), seen.observeSeenIds().first())

        repo.movePhotoToTrash(p)
        val entry = trash.observeEntries().first().single()
        assertTrue(entry.wasFavorited)
        assertEquals(favoritedAt, entry.favoritedAt)
        assertTrue(favorites.observeEntries().first().isEmpty())

        repo.restorePhotoFromTrash(p)
        assertTrue(trash.observeEntries().first().isEmpty())
        assertEquals(favoritedAt, favorites.observeEntries().first().single().favoritedAt)
    }

    @Test
    fun `取消收藏与未收藏照片移入垃圾桶`() = runBlocking {
        val p = createTestPhoto(2)
        repo.favoritePhoto(p)
        repo.removeFavorite(p)
        assertTrue(favorites.observeEntries().first().isEmpty())
        repo.movePhotoToTrash(p)
        assertEquals(false, trash.observeEntries().first().single().wasFavorited)
    }

    @Test
    fun `写看过不让垃圾桶流重复发射`() = runBlocking {
        trash.upsertEntry(1L, 10L)
        val emissions = mutableListOf<Int>()
        val job = launch(Dispatchers.IO) { trash.observeEntries().collect { emissions += it.size } }
        delay(200)
        seen.markSeen(5L)
        seen.markSeen(6L)
        delay(200)
        job.cancel()
        assertEquals(listOf(1), emissions)
    }

    @Test
    fun `重复标记看过不改变集合`() = runBlocking {
        seen.markSeen(3L)
        seen.markSeen(3L)
        assertEquals(setOf(3L), seen.observeSeenIds().first())
    }

    @Test
    fun `一次滑动_操作加下一张看过加滑动计数只写一次文件`() = runBlocking {
        val prefs = UserPreferencesDataSource(dataStore)
        writes = 0
        repo.favoritePhoto(createTestPhoto(1), SwipeSideEffects(markSeenId = 2L, countSwipe = true))
        assertEquals(1, writes)
        assertEquals(setOf(1L, 2L), seen.observeSeenIds().first())
        assertEquals(1, prefs.observeSwipeActionCount().first())
        assertEquals(1, favorites.observeEntries().first().size)

        writes = 0
        repo.movePhotoToTrash(createTestPhoto(2), SwipeSideEffects(markSeenId = 3L, countSwipe = true))
        assertEquals(1, writes)
        assertEquals(setOf(1L, 2L, 3L), seen.observeSeenIds().first())
        assertEquals(2, prefs.observeSwipeActionCount().first())
    }

    @Test
    fun `暂存归档原子移出收藏并标为看过_撤回恢复原收藏时间`() = runBlocking {
        val photo = createTestPhoto(1)
        val album = PhotoAlbum("Pictures/猫, 狗/", "猫, 狗", 0, emptyList())
        favorites.upsertEntries(mapOf(1L to 765L))
        val before = writes
        repo.queueFiling(photo, album, removeFavorite = true, SwipeSideEffects(markSeenId = 2L))
        val pending = AppPendingFilingDataSource(dataStore)
        val entry = pending.observeEntries().first().single()
        assertEquals(before + 1, writes)
        assertEquals(album.relativePath, entry.targetRelativePath)
        assertEquals(album.name, entry.targetAlbumName)
        assertTrue(entry.wasFavorited)
        assertEquals(765L, entry.favoritedAt)
        assertTrue(favorites.observeEntries().first().isEmpty())
        assertEquals(setOf(1L, 2L), seen.observeSeenIds().first())

        repo.undoPendingFiling(photo)
        assertTrue(pending.observeEntries().first().isEmpty())
        assertEquals(765L, favorites.observeEntries().first().single().favoritedAt)
    }

    @Test
    fun `暂存覆盖同一照片_失效清理仅删除不存在的条目`() = runBlocking {
        val pending = AppPendingFilingDataSource(dataStore)
        val first = AppPendingFilingEntry(1, "Pictures/A/", "A", 10)
        val replacement = first.copy(targetRelativePath = "Pictures/B/", targetAlbumName = "B")
        dataStore.edit {
            pending.upsertIn(it, first)
            pending.upsertIn(it, replacement)
            pending.upsertIn(it, first.copy(photoId = 2))
            pending.removeMissingIn(it, setOf(1))
        }
        assertEquals(listOf(replacement), pending.observeEntries().first())
    }

    @Test
    fun `提交按相册分组_成功记日志并移出队列_失败保留`() = runBlocking {
        val pending = AppPendingFilingDataSource(dataStore)
        val log = AppFilingLogDataSource(dataStore)
        val media = mockk<MediaStoreAlbumDataSource>()
        val photos = FakePhotoRepository()
        val one = createTestPhoto(1).copy(relativePath = null)
        val two = createTestPhoto(2)
        val three = createTestPhoto(3)
        photos.setPhotos(listOf(one, two, three))
        val a = AppPendingFilingEntry(1, "Pictures/A/", "A", 1)
        val b = AppPendingFilingEntry(2, "Pictures/B/", "B", 2)
        val c = a.copy(photoId = 3, queuedAt = 3)
        dataStore.edit { p -> listOf(a, b, c).forEach { pending.upsertIn(p, it) } }
        every { media.move(one, a.targetRelativePath) } returns true
        every { media.move(two, b.targetRelativePath) } returns true
        every { media.move(three, a.targetRelativePath) } returns false
        val albumRepo = AlbumRepositoryImpl(mockk(), media, favorites, log, photos, dataStore, pending)
        assertEquals(1, albumRepo.commitPendingFilings(listOf(a, b, c)))
        verify(ordering = io.mockk.Ordering.ORDERED) {
            media.move(one, a.targetRelativePath)
            media.move(three, a.targetRelativePath)
            media.move(two, b.targetRelativePath)
        }
        assertEquals(listOf(c), pending.observeEntries().first())
        assertEquals(mapOf(1L to a.targetRelativePath, 2L to b.targetRelativePath),
            log.observeEntries().first().associate { it.photoId to it.relativePath })
    }

    @Test
    fun `放弃全部待写入_清空队列_暂存时移出的收藏按原时间放回_不移动文件`() = runBlocking {
        val pending = AppPendingFilingDataSource(dataStore)
        val log = AppFilingLogDataSource(dataStore)
        val media = mockk<MediaStoreAlbumDataSource>()
        val album = PhotoAlbum("Pictures/A/", "A", 0, emptyList())
        favorites.upsertEntries(mapOf(1L to 765L, 3L to 900L))
        repo.queueFiling(createTestPhoto(1), album, removeFavorite = true, SwipeSideEffects())
        repo.queueFiling(createTestPhoto(2), album, removeFavorite = true, SwipeSideEffects())
        assertEquals(listOf(3L), favorites.observeEntries().first().map { it.photoId })

        val albumRepo = AlbumRepositoryImpl(mockk(), media, favorites, log, FakePhotoRepository(), dataStore, pending)
        albumRepo.discardPendingFilings()
        assertTrue(pending.observeEntries().first().isEmpty())
        assertEquals(mapOf(1L to 765L, 3L to 900L), favorites.observeEntries().first().associate { it.photoId to it.favoritedAt })
        assertTrue(log.observeEntries().first().isEmpty())
        verify(exactly = 0) { media.move(any(), any()) }
    }
}
