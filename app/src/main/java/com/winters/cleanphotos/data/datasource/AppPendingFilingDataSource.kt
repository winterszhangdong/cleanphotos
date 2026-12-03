package com.winters.cleanphotos.data.datasource

import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.MutablePreferences
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.stringSetPreferencesKey
import com.winters.cleanphotos.domain.model.AppPendingFilingEntry
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.sync.Mutex
import javax.inject.Inject
import javax.inject.Singleton

@Singleton
class AppPendingFilingDataSource @Inject constructor(private val dataStore: DataStore<Preferences>) {
    // 提交移动和记账期间锁住暂存快照，否则撤回或重新归档可能覆盖这次提交。
    internal val writeMutex = Mutex()

    fun observeEntries(): Flow<List<AppPendingFilingEntry>> = dataStore.safeData()
        .map { it[KEY].orEmpty() }
        .distinctUntilChanged()
        .map { raw -> raw.map(::parse).sortedBy { it.queuedAt } }

    internal fun entriesIn(p: Preferences): List<AppPendingFilingEntry> =
        p[KEY].orEmpty().map(::parse)

    internal fun upsertIn(p: MutablePreferences, entry: AppPendingFilingEntry) {
        removeIn(p, setOf(entry.photoId))
        p[KEY] = p[KEY].orEmpty() + encode(entry)
    }

    internal fun removeIn(p: MutablePreferences, ids: Set<Long>) = retainIn(p) { it.photoId !in ids }

    internal fun removeMissingIn(p: MutablePreferences, existingIds: Set<Long>) =
        retainIn(p) { it.photoId in existingIds }

    private fun retainIn(p: MutablePreferences, keep: (AppPendingFilingEntry) -> Boolean) {
        val current = p[KEY] ?: return
        val remaining = current.filterTo(HashSet()) { keep(parse(it)) }
        if (remaining.size != current.size) p[KEY] = remaining
    }

    private fun encode(entry: AppPendingFilingEntry): String {
        require('|' !in entry.targetRelativePath && '|' !in entry.targetAlbumName)
        return listOf(
            entry.photoId, entry.targetRelativePath, entry.targetAlbumName, entry.queuedAt,
            entry.wasFavorited, entry.favoritedAt ?: "-",
        ).joinToString("|")
    }

    private fun parse(raw: String): AppPendingFilingEntry {
        val fields = raw.split('|')
        require(fields.size == 6) { "待写入相册条目格式非法：'$raw'" }
        return AppPendingFilingEntry(
            fields[0].toLong(), fields[1], fields[2], fields[3].toLong(),
            fields[4].toBooleanStrict(), fields[5].takeUnless { it == "-" }?.toLong(),
        )
    }

    private companion object {
        val KEY = stringSetPreferencesKey("app_pending_filing")
    }
}
