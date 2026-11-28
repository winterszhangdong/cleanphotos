package com.winters.cleanphotos.fake

import com.winters.cleanphotos.domain.repository.UserPreferencesRepository
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow

/**
 * Fake UserPreferencesRepository 用于测试。
 */
class FakeUserPreferencesRepository(
    initialSeen: Boolean = false,
    initialInviteSeen: Boolean = false,
) : UserPreferencesRepository {

    private val hasSeenTutorialFlow = MutableStateFlow(initialSeen)
    private val hasSeenRandomDayInviteFlow = MutableStateFlow(initialInviteSeen)

    override fun observeHasSeenReviewTutorial(): Flow<Boolean> = hasSeenTutorialFlow

    override suspend fun setHasSeenReviewTutorial(seen: Boolean) {
        hasSeenTutorialFlow.value = seen
    }

    override fun observeHasSeenRandomDayInvite(): Flow<Boolean> = hasSeenRandomDayInviteFlow

    override suspend fun setHasSeenRandomDayInvite(seen: Boolean) {
        hasSeenRandomDayInviteFlow.value = seen
    }

    val totalFreedBytesFlow = MutableStateFlow(0L)

    override fun observeTotalFreedBytes(): Flow<Long> = totalFreedBytesFlow

    override suspend fun addFreedBytes(bytes: Long) {
        require(bytes > 0L) { "bytes 必须 > 0：$bytes" }
        totalFreedBytesFlow.value += bytes
    }
}
