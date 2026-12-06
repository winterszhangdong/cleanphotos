# CleanPhotos (理照)

English | [简体中文](README.zh-CN.md)

[![License](https://img.shields.io/github/license/winterszhangdong/cleanphotos)](LICENSE)
[![test](https://github.com/winterszhangdong/cleanphotos/actions/workflows/test.yml/badge.svg)](https://github.com/winterszhangdong/cleanphotos/actions/workflows/test.yml)
[![GitHub release](https://img.shields.io/github/v/release/winterszhangdong/cleanphotos)](https://github.com/winterszhangdong/cleanphotos/releases)
![Min SDK](https://img.shields.io/badge/minSdk-26-brightgreen)

Swipe up to trash, swipe down to favorite or file into an album, one photo at a time. CleanPhotos is an open-source Android app for cleaning up your photo library. It has no network access, no ads and no accounts.

> **The UI is available in Simplified Chinese and English and follows your system language (Chinese systems, including Traditional Chinese, show Chinese; all others show English). You can also switch it from the ⋯ menu on the Photos tab. Translations for other languages are welcome — add a `res/values-<lang>/strings.xml`.**

[![CleanPhotos](site/static/media/poster.jpg)](https://cleanphotos.winters.click/en/)

<p align="center">
  <img src="docs/screenshots/1-grid.jpg" width="15%" alt="Photo grid">
  <img src="docs/screenshots/2-review.jpg" width="15%" alt="Review">
  <img src="docs/screenshots/3-swipe-favorite.jpg" width="15%" alt="Swipe up to favorite">
  <img src="docs/screenshots/4-day-summary.jpg" width="15%" alt="Day summary">
  <img src="docs/screenshots/5-favorites.jpg" width="15%" alt="Favorites">
  <img src="docs/screenshots/6-trash.jpg" width="15%" alt="Trash">
</p>

## Features

- Photos grouped by day, with sorting (newest / oldest first), an "unseen only" filter and an immersive grid view
- Scopes on the Photos tab: All, Similar, Large files, Screenshots, Chats and On this day
- **Similar photos**: near-identical shots taken within 10 seconds of each other are grouped, the sharpest one is suggested, and you compare them full screen before sending the rest to the trash
- **Random day** (35mm film-strip cover, offline city/county lookup, chronological single-day review, and one-time invite card)
- Full-screen review: swipe left/right to browse (across days), swipe up to move to the in-app trash, swipe down to favorite (or slide sideways while holding to pick an album)
- Undo after every action
- A day summary page between days once a day of 6+ photos has been fully reviewed
- Videos and motion photos play in review and trash preview; a video can be compressed to 1080p (the original goes to the in-app trash)
- Favorites tab with a contact sheet: file a day's favorites into gallery albums
- Pinch and double-tap zoom, predictive back on Android 14+
- In-app trash: restore photos, or empty it to permanently delete them from the system gallery (with a confirmation and the system's delete prompt)
- Dark "darkroom" UI built with Jetpack Compose
- Simplified Chinese and English UI, following the system language, switchable in the app

## Download

Requires Android 8.0 or later. Download the latest APK from [GitHub Releases](https://github.com/winterszhangdong/cleanphotos/releases/latest).

[![Download APK](https://img.shields.io/github/v/release/winterszhangdong/cleanphotos?label=Download%20APK)](https://github.com/winterszhangdong/cleanphotos/releases/latest)

## Permissions and privacy

The app only asks to read photos and videos (`READ_MEDIA_IMAGES` and `READ_MEDIA_VIDEO` on Android 13+, plus `READ_MEDIA_VISUAL_USER_SELECTED` for partial access on Android 14+, and `READ_EXTERNAL_STORAGE` on Android 12L and below). On Android 10+ it optionally requests `ACCESS_MEDIA_LOCATION` strictly to look up offline city/county names in the bundled index (`places_v1.bin`) for "Random day" (denying it omits place names without blocking anything). On Android 8–10 it also asks for `WRITE_EXTERNAL_STORAGE` when you first empty the trash, because those versions need it to delete photos; Android 11+ uses the system delete confirmation instead. On Android 13 and later, confirming a video compress asks once for notification permission so progress and cancel can stay in the notification shade after you leave the page. Denying it still starts the compress: the percentage and cancel stay on the page, and the shade has no entry after you leave. Later compresses do not ask again. Dismissing the dialog without choosing does not count as a denial, so the next confirm asks again. Android 12 and below does not ask. The manifest declares no `INTERNET` permission and the app contains no analytics. Favorites, trash and seen state are stored on the device in DataStore; photo files stay in the system gallery until you empty the trash. See [PRIVACY.md](PRIVACY.md).

## Build from source

Requirements:

- JDK 17 or later (CI uses Temurin 21)
- Android SDK with platform 36
- Gradle 9.4.1 is downloaded by the wrapper (`./gradlew`)

```bash
make android-debug           # assemble debug APK (./gradlew assembleDebug)
make android-release         # assemble release APK
make android-install         # install debug APK on a connected device
make android-install-release # install release APK; choose in the terminal when several devices are connected
make test                    # unit tests (./gradlew testDebugUnitTest)
make lint                    # Android Lint (./gradlew lint)
make android-test            # instrumentation tests (device or emulator required)
make help                    # list all targets
```

Tech stack: Kotlin, Jetpack Compose, MVVM + UseCase, Coroutines/Flow, Hilt, Navigation Compose, Coil, MediaStore, DataStore, Haze. Architecture: `Compose → ViewModel → UseCase → Repository → MediaStore / DataStore` (see `docs/architecture.md`). Design and interaction specs live in `docs/` (in Chinese).

The repository also contains a SwiftUI port for iOS in `ios/`; see [ios/README.md](ios/README.md). The App Store edition can offer a one-time full unlock through StoreKit. It talks to Apple only when you purchase or restore, and it does not upload photos.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) and the [Code of Conduct](CODE_OF_CONDUCT.md). Report security issues as described in [SECURITY.md](SECURITY.md). Changes are listed in [CHANGELOG.md](CHANGELOG.md).

## Verify the APK

Release APKs are built and signed by GitHub Actions from `v*` tags. Signing certificate SHA-256:

```text
78:A6:BD:4F:43:2A:F2:7A:D7:57:3B:95:1F:89:8D:7D:33:BC:7D:74:7C:2A:42:BF:EE:B2:93:04:D5:8F:49:80
```

Check it with `apksigner verify --print-certs cleanphotos.apk`.

## License

GNU General Public License v3.0 (GPL-3.0), see [LICENSE](LICENSE). Third-party fonts, images and dependencies are listed in [NOTICE](NOTICE). Official app store builds are distributed by the copyright holder (Winters Zhang) under the respective store terms.

## Community

Thanks to the [LINUX DO](https://linux.do) community.
