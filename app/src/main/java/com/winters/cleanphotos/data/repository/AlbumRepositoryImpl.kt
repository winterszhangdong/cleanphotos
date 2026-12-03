package com.winters.cleanphotos.data.repository

import android.content.Context
import android.os.Build
import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.edit
import com.winters.cleanphotos.core.permission.PermissionChecker
import com.winters.cleanphotos.data.datasource.AppFavoriteStateDataSource
import com.winters.cleanphotos.data.datasource.AppFilingLogDataSource
import com.winters.cleanphotos.data.datasource.MediaStoreAlbumDataSource
import com.winters.cleanphotos.domain.model.FilingOutcome
import com.winters.cleanphotos.domain.model.FilingRecord
import com.winters.cleanphotos.domain.model.MovedPhoto
import com.winters.cleanphotos.domain.model.PhotoItem
import com.winters.cleanphotos.domain.model.PhotoOperationFailureReason
import com.winters.cleanphotos.domain.model.PhotoOperationResult
import com.winters.cleanphotos.domain.model.SystemMediaActionRequest
import com.winters.cleanphotos.domain.model.SystemMediaActionType
import com.winters.cleanphotos.domain.repository.AlbumRepository
import com.winters.cleanphotos.domain.repository.PhotoRepository
import dagger.hilt.android.qualifiers.ApplicationContext
import com.winters.cleanphotos.data.datasource.AppPendingFilingDataSource
import com.winters.cleanphotos.domain.model.AppPendingFilingEntry
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.withContext
import java.util.UUID
import javax.inject.Inject
import javax.inject.Singleton

@Singleton
class AlbumRepositoryImpl @Inject constructor(
    @ApplicationContext private val context: Context,
    private val albumDataSource: MediaStoreAlbumDataSource,
    private val favoriteDataSource: AppFavoriteStateDataSource,
    private val filingLogDataSource: AppFilingLogDataSource,
    private val photoRepository: PhotoRepository,
    private val dataStore: DataStore<Preferences>,
    private val pendingFilingDataSource: AppPendingFilingDataSource,
) : AlbumRepository {

    override fun observeFilingLog(): Flow<List<FilingRecord>> = filingLogDataSource.observeEntries()

    override fun observePendingFilings(): Flow<List<AppPendingFilingEntry>> = pendingFilingDataSource.observeEntries()

    override suspend fun commitPendingFilings(entries: List<AppPendingFilingEntry>): Int =
        pendingFilingDataSource.writeMutex.withLock {
            val current = observePendingFilings().first().toHashSet()
            val photos = (photoRepository.observeAllPhotos().first() + photoRepository.observeFavoritedPhotos().first())
                .associateBy { it.id }
            var failedCount = 0
            var movedCount = 0
            // 文件已经移走时必须完成队列和日志写入，即使首页离开。
            withContext(Dispatchers.IO + NonCancellable) {
                for ((path, group) in entries.filter { it in current }.groupBy { it.targetRelativePath }) {
                    val now = System.currentTimeMillis()
                    val records = group.mapNotNull { entry ->
                        val photo = photos[entry.photoId] ?: return@mapNotNull null
                        if (albumDataSource.move(photo, path)) FilingRecord(photo.id, path, photo.dateGroup, now) else null
                    }
                    failedCount += group.size - records.size
                    if (records.isNotEmpty()) {
                        dataStore.edit { p ->
                            pendingFilingDataSource.removeIn(p, records.mapTo(HashSet()) { it.photoId })
                            filingLogDataSource.upsertIn(p, records)
                        }
                        movedCount += records.size
                    }
                }
                if (movedCount > 0) photoRepository.refreshPhotos()
            }
            failedCount
        }

    override suspend fun discardPendingFilings() {
        pendingFilingDataSource.writeMutex.withLock {
            dataStore.edit { p ->
                val entries = pendingFilingDataSource.entriesIn(p)
                if (entries.isEmpty()) return@edit
                // 与撤回单张（ReviewRepositoryImpl.undoPendingFiling）同一规则：暂存时移出的收藏按原收藏时间写回。
                favoriteDataSource.upsertIn(
                    p,
                    entries.filter { it.wasFavorited }.associate { it.photoId to requireNotNull(it.favoritedAt) },
                )
                pendingFilingDataSource.removeIn(p, entries.mapTo(HashSet()) { it.photoId })
            }
        }
    }

    override suspend fun prepareMove(photos: List<PhotoItem>): PhotoOperationResult {
        if (!PermissionChecker.hasLegacyWritePermission(context)) {
            return PhotoOperationResult.Failure(PhotoOperationFailureReason.WritePermissionRequired)
        }
        // checkUriPermission / createWriteRequest 都是 binder 调用
        val batch = withContext(Dispatchers.IO) { albumDataSource.writeRequest(photos) }
            ?: return PhotoOperationResult.Success
        return PhotoOperationResult.NeedSystemApproval(
            SystemMediaActionRequest(
                photos = batch.current,
                actionType = SystemMediaActionType.MoveToAlbum,
                requestToken = UUID.randomUUID().toString(),
                intentSender = batch.intentSender,
                remaining = batch.remaining,
            ),
        )
    }

    override suspend fun fileToAlbum(photos: List<PhotoItem>, relativePath: String): FilingOutcome {
        val moved = mutableListOf<MovedPhoto>()
        val failed = mutableListOf<PhotoItem>()
        withContext(Dispatchers.IO) {
            for (photo in photos) {
                // 放在存储根目录、没有文件夹的照片撤回时回不去，不动它
                val from = photo.relativePath
                if (from != null && albumDataSource.move(photo, relativePath)) moved += MovedPhoto(photo, from) else failed += photo
            }
        }
        var favoritedAt = emptyMap<Long, Long>()
        if (moved.isNotEmpty()) {
            val ids = moved.mapTo(HashSet()) { it.photo.id }
            val now = System.currentTimeMillis()
            dataStore.edit { p ->
                favoritedAt = favoriteDataSource.entriesIn(p).filter { it.photoId in ids }.associate { it.photoId to it.favoritedAt }
                favoriteDataSource.removeIn(p, ids)
                filingLogDataSource.upsertIn(p, moved.map { FilingRecord(it.photo.id, relativePath, it.photo.dateGroup, now) })
            }
            // 文件夹变了：重读一次，袋子张数、露角和照片的 relativePath 跟上
            photoRepository.refreshPhotos()
        }
        return FilingOutcome(relativePath, moved, failed, favoritedAt)
    }

    override suspend fun undoFiling(outcome: FilingOutcome): List<PhotoItem> {
        val failed = withContext(Dispatchers.IO) {
            outcome.moved
                .filterNot { albumDataSource.move(it.photo.copy(relativePath = outcome.relativePath), it.fromPath) }
                .map { it.photo }
        }
        val failedIds = failed.mapTo(HashSet()) { it.id }
        val back = outcome.moved.map { it.photo.id }.filterNot { it in failedIds }.toSet()
        if (back.isNotEmpty()) {
            dataStore.edit { p ->
                favoriteDataSource.upsertIn(p, outcome.favoritedAt.filterKeys { it in back })
                filingLogDataSource.removeIn(p, back)
            }
            photoRepository.refreshPhotos()
        }
        return failed
    }

    override suspend fun systemFavoriteRequest(photos: List<PhotoItem>): PhotoOperationResult? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R || photos.isEmpty()) return null
        val batch = withContext(Dispatchers.IO) { albumDataSource.favoriteRequest(photos) }
        return PhotoOperationResult.NeedSystemApproval(
            SystemMediaActionRequest(
                photos = batch.current,
                actionType = SystemMediaActionType.SystemFavorite,
                requestToken = UUID.randomUUID().toString(),
                intentSender = batch.intentSender,
                remaining = batch.remaining,
            ),
        )
    }
}
