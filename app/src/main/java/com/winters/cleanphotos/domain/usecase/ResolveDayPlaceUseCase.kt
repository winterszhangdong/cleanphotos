package com.winters.cleanphotos.domain.usecase

import com.winters.cleanphotos.domain.model.PhotoItem
import com.winters.cleanphotos.domain.model.PlaceName
import com.winters.cleanphotos.domain.repository.PlaceLookupRepository
import javax.inject.Inject

class ResolveDayPlaceUseCase @Inject constructor(
    private val placeLookupRepository: PlaceLookupRepository,
) {
    suspend operator fun invoke(photos: List<PhotoItem>): PlaceName? =
        placeLookupRepository.resolveDayPlace(photos)
}
