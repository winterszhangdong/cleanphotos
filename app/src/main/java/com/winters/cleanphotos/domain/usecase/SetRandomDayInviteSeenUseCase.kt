package com.winters.cleanphotos.domain.usecase

import com.winters.cleanphotos.domain.repository.UserPreferencesRepository
import javax.inject.Inject

class SetRandomDayInviteSeenUseCase @Inject constructor(
    private val userPreferencesRepository: UserPreferencesRepository,
) {
    suspend operator fun invoke() {
        userPreferencesRepository.setHasSeenRandomDayInvite(true)
    }
}
