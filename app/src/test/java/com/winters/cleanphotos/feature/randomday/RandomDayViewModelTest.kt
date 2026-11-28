package com.winters.cleanphotos.feature.randomday

import android.net.Uri
import com.winters.cleanphotos.domain.model.DayKey
import com.winters.cleanphotos.domain.model.PhotoItem
import com.winters.cleanphotos.domain.model.PlaceName
import com.winters.cleanphotos.domain.repository.PlaceLookupRepository
import com.winters.cleanphotos.domain.usecase.PickRandomDayUseCase
import com.winters.cleanphotos.domain.usecase.ResolveDayPlaceUseCase
import com.winters.cleanphotos.fake.FakePhotoRepository
import com.winters.cleanphotos.fake.FakeSeenStateRepository
import io.mockk.every
import io.mockk.mockk
import io.mockk.mockkStatic
import io.mockk.unmockkStatic
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestDispatcher
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import java.time.LocalDate
import java.time.ZoneId
import kotlin.random.Random

class RandomDayViewModelTest {

    private val zone = ZoneId.of("Asia/Shanghai")
    private val today = LocalDate.of(2026, 11, 26)
    private val testDispatcher: TestDispatcher = StandardTestDispatcher()

    private lateinit var photoRepository: FakePhotoRepository
    private lateinit var seenRepository: FakeSeenStateRepository
    private var placeResult: PlaceName? = PlaceName("厦门", "Xiamen")
    private var placeLookupCount = 0

    @Before
    fun setUp() {
        photoRepository = FakePhotoRepository()
        seenRepository = FakeSeenStateRepository()
        placeResult = PlaceName("厦门", "Xiamen")
        placeLookupCount = 0
        Dispatchers.setMain(testDispatcher)
        mockkStatic(Uri::class)
        every { Uri.parse(any()) } answers { mockk<Uri>(relaxed = true) }
    }

    @After
    fun tearDown() {
        Dispatchers.resetMain()
        unmockkStatic(Uri::class)
    }

    private fun createViewModel(random: Random = Random(7L)): RandomDayViewModel {
        val pick = PickRandomDayUseCase(photoRepository, seenRepository)
        val placeRepo = object : PlaceLookupRepository {
            override suspend fun resolveDayPlace(photos: List<PhotoItem>): PlaceName? {
                placeLookupCount += 1
                return placeResult
            }
        }
        return RandomDayViewModel.createForTest(
            pickRandomDayUseCase = pick,
            resolveDayPlaceUseCase = ResolveDayPlaceUseCase(placeRepo),
            todayProvider = { today },
            random = random,
            zoneProvider = { zone },
        )
    }

    private fun photo(id: Long, date: LocalDate, hour: Int): PhotoItem = PhotoItem(
        id = id,
        uri = mockk<Uri>(relaxed = true),
        displayName = "IMG_$id.jpg",
        dateTaken = date.atTime(hour, 0).atZone(zone).toInstant().toEpochMilli(),
        dateGroup = DayKey.of(date),
        size = 1024L,
        width = 1200,
        height = 900,
    )

    @Test
    fun emptyLibraryTransitionsToEmptyPhase() = runTest(testDispatcher) {
        photoRepository.setPhotos(emptyList())
        val vm = createViewModel()
        vm.start()
        advanceUntilIdle()
        assertEquals(RandomDayPhase.Empty, vm.phase.value)
    }

    @Test
    fun seededInviteLoadsExactDayAndPlaceImmediately() = runTest(testDispatcher) {
        val day1 = LocalDate.of(2024, 5, 20)
        val day2 = LocalDate.of(2024, 6, 15)
        photoRepository.setPhotos(
            listOf(
                photo(1L, day1, 18),
                photo(2L, day1, 8),
                photo(3L, day2, 10),
            ),
        )
        placeResult = null
        val seedPlace = PlaceName("北京", "Beijing")

        val vm = createViewModel()
        vm.start(seedDayKey = DayKey.of(day1), seedPlace = seedPlace)
        advanceUntilIdle()

        val cover = vm.phase.value as RandomDayPhase.Cover
        assertEquals(DayKey.of(day1), cover.drawn.dayKey)
        assertEquals(seedPlace, cover.drawn.place)
        // 正序排列：早 8 点在晚 18 点前
        assertEquals(listOf(2L, 1L), cover.drawn.dayPhotos.map { it.id })
        assertFalse(cover.canGoBack)
        assertEquals(2, cover.totalCandidateCount)
    }

    @Test
    fun forwardBackStackAndOpenDayReviewFlow() = runTest(testDispatcher) {
        val day1 = today.minusYears(2)
        val day2 = today.minusMonths(6)
        photoRepository.setPhotos(
            listOf(
                photo(10L, day1, 9),
                photo(11L, day1, 14),
                photo(20L, day2, 10),
                photo(21L, day2, 20),
            ),
        )

        val vm = createViewModel()
        vm.start()
        advanceUntilIdle()

        val firstCover = vm.phase.value as RandomDayPhase.Cover
        assertEquals(PlaceName("厦门", "Xiamen"), firstCover.drawn.place)
        assertFalse(vm.onBack())

        vm.onForward()
        advanceUntilIdle()
        val secondCover = vm.phase.value as RandomDayPhase.Cover
        assertTrue(secondCover.canGoBack)
        assertTrue(secondCover.drawn.dayKey != firstCover.drawn.dayKey)

        // 右滑退回第一天，保留先前解析的地名
        assertTrue(vm.onBack())
        val backCover = vm.phase.value as RandomDayPhase.Cover
        assertEquals(firstCover.drawn.dayKey, backCover.drawn.dayKey)
        assertEquals(PlaceName("厦门", "Xiamen"), backCover.drawn.place)

        // 打开这一天进入单日正序清理
        vm.onOpenDay(chinese = true)
        val review = vm.phase.value as RandomDayPhase.Review
        assertEquals(backCover.drawn.dayKey, review.context.dayKey)
        assertEquals("厦门", review.context.placeName)
        assertEquals(1, review.context.remainingUnseenDays)
        assertEquals(backCover.drawn.dayPhotos.map { it.id }, review.photos.map { it.id })

        // 从清理页「再抽一天」退回封皮，避开刚整理的这一天并重置回退栈
        vm.onShuffleFromReview()
        advanceUntilIdle()
        val nextRound = vm.phase.value as RandomDayPhase.Cover
        assertEquals(secondCover.drawn.dayKey, nextRound.drawn.dayKey)
        assertFalse(nextRound.canGoBack)
    }

    @Test
    fun resolvePlaceFailureLeavesPlaceNullWithoutCrashing() = runTest(testDispatcher) {
        val day = today.minusDays(20)
        photoRepository.setPhotos(listOf(photo(1L, day, 11)))
        placeResult = null

        val vm = createViewModel()
        vm.start()
        advanceUntilIdle()

        val cover = vm.phase.value as RandomDayPhase.Cover
        assertNull(cover.drawn.place)
    }

    @Test
    fun grantingMediaLocationLaterRetriesPlaceLookupOnlyOnFalseToTrueTransition() = runTest(testDispatcher) {
        val day = today.minusDays(20)
        photoRepository.setPhotos(listOf(photo(1L, day, 11)))
        placeResult = null

        val vm = createViewModel()
        vm.start()
        advanceUntilIdle()
        assertNull((vm.phase.value as RandomDayPhase.Cover).drawn.place)
        val initialCalls = placeLookupCount

        vm.onMediaLocationAvailabilityChanged(false)
        advanceUntilIdle()
        assertEquals(initialCalls, placeLookupCount)

        placeResult = PlaceName("厦门", "Xiamen")
        vm.onMediaLocationAvailabilityChanged(true)
        advanceUntilIdle()
        assertEquals(PlaceName("厦门", "Xiamen"), (vm.phase.value as RandomDayPhase.Cover).drawn.place)
        assertEquals(initialCalls + 1, placeLookupCount)

        vm.onMediaLocationAvailabilityChanged(true)
        advanceUntilIdle()
        assertEquals(initialCalls + 1, placeLookupCount)
    }
}
