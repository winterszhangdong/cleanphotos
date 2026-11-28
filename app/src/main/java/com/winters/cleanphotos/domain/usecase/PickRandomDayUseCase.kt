package com.winters.cleanphotos.domain.usecase

import com.winters.cleanphotos.domain.model.PhotoItem
import com.winters.cleanphotos.domain.model.RandomDayCandidate
import com.winters.cleanphotos.domain.repository.PhotoRepository
import com.winters.cleanphotos.domain.repository.SeenStateRepository
import com.winters.cleanphotos.domain.rules.RandomDayRules
import kotlinx.coroutines.flow.first
import java.time.LocalDate
import java.time.ZoneId
import javax.inject.Inject
import kotlin.random.Random

data class RandomDaySnapshot(
    val photosById: Map<Long, PhotoItem>,
    val candidates: List<RandomDayCandidate>,
    val totalPhotoCount: Int,
)

class PickRandomDayUseCase @Inject constructor(
    private val photoRepository: PhotoRepository,
    private val seenStateRepository: SeenStateRepository,
) {
    suspend fun loadSnapshot(zone: ZoneId = ZoneId.systemDefault()): RandomDaySnapshot {
        photoRepository.ensurePhotosLoaded()
        val allPhotos = photoRepository.observeAllPhotos().first()
        val seenIds = seenStateRepository.observeSeenIds().first()
        val candidates = RandomDayRules.buildCandidates(allPhotos, seenIds, zone)
        return RandomDaySnapshot(
            photosById = allPhotos.associateBy { it.id },
            candidates = candidates,
            totalPhotoCount = allPhotos.size,
        )
    }

    fun pickNext(
        candidates: List<RandomDayCandidate>,
        excluding: Set<String>,
        lastDayKey: String?,
        today: LocalDate = LocalDate.now(),
        random: Random = Random.Default,
    ): RandomDayCandidate? = RandomDayRules.pickNext(candidates, excluding, lastDayKey, today, random)
}
