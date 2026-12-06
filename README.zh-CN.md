# 理照 CleanPhotos

[English](README.md) | 简体中文

上滑移走，下滑收藏或入相册，一次只看一张。开源的安卓相册清理 App。不联网、无广告、无账号。

[![理照 CleanPhotos](site/static/media/poster.jpg)](https://cleanphotos.winters.click/)

<p align="center">
  <img src="docs/screenshots/1-grid.jpg" width="15%" alt="照片网格">
  <img src="docs/screenshots/2-review.jpg" width="15%" alt="逐张整理">
  <img src="docs/screenshots/3-swipe-favorite.jpg" width="15%" alt="上滑收藏">
  <img src="docs/screenshots/4-day-summary.jpg" width="15%" alt="当天小结">
  <img src="docs/screenshots/5-favorites.jpg" width="15%" alt="收藏">
  <img src="docs/screenshots/6-trash.jpg" width="15%" alt="垃圾桶">
</p>

## 功能

- 照片按天分组，可按最新 / 最早排序，可「只看没看过」，也可切到不分组的沉浸视图
- 照片页的范围：全部、相似、大文件、截图、聊天、那年今天
- **相似照片**：10 秒内拍下的相近照片自动成组，推荐最清晰的一张，全屏对比后把其余的移进垃圾桶
- **随机一天**（35mm 胶片封皮、离线城市/县区反查、单日正序清理与一次性引导卡）
- 全屏清理：左右滑动浏览（可跨天），上滑移入 App 内垃圾桶，下滑收藏（按住横拨可直接放进相册）
- 每次操作后都可以撤回
- 一天至少 6 张、全部看完后，两天之间插一页当天小结
- 清理页和垃圾桶预览播放视频与动态照片；视频可以压成 1080p（原片进 App 内垃圾桶）
- 收藏页和印样表：把某一天的收藏装进系统相册文件夹
- 双指和双击缩放，Android 14+ 支持预测性返回
- App 内垃圾桶：可以恢复；清空垃圾桶才会永久删除系统里的照片，并且要再确认一次，还有系统的删除确认
- 用 Jetpack Compose 做的深色「暗房」界面
- 界面支持简体中文和英文，默认跟随系统语言（中文系统含繁体显示中文，其他语言显示英文），也可在照片页「⋯」菜单里切换；欢迎贡献其他语言的翻译（新增 `res/values-<语言>/strings.xml` 即可）

## 安装

需要 Android 8.0 或更高版本。从 [GitHub Releases](https://github.com/winterszhangdong/cleanphotos/releases/latest) 下载最新 APK。

[![下载 APK](https://img.shields.io/github/v/release/winterszhangdong/cleanphotos?label=%E4%B8%8B%E8%BD%BD%20APK)](https://github.com/winterszhangdong/cleanphotos/releases/latest)

## 权限

应用只申请读取照片和视频（Android 13+ 为 `READ_MEDIA_IMAGES` 和 `READ_MEDIA_VIDEO`，Android 14+ 另有部分访问的 `READ_MEDIA_VISUAL_USER_SELECTED`，Android 12L 及以下为 `READ_EXTERNAL_STORAGE`）。Android 10+ 会附带可选的 `ACCESS_MEDIA_LOCATION`，仅用于在离线内置地名表（`places_v1.bin`）中为「随机一天」查找城市/县区名，拒绝后静默不显示地名。Android 8–10 上第一次清空垃圾桶时会额外申请 `WRITE_EXTERNAL_STORAGE`，这些版本删除照片需要它；Android 11+ 改用系统删除确认弹窗。Android 13 及以上，确认压缩后若还没允许也还没拒绝过，会再问一次系统通知权限，用来在离开清理页后于通知栏显示进度和取消。拒绝也照常开始：人还在这一页时百分比和取消都在，离开后通知栏里没有这条。已经允许或已经拒绝，以后不再问。划掉询问不算拒绝，下次确认还会问。Android 12 及以下不询问。清单未声明 `INTERNET`，也没有任何统计。收藏、垃圾桶和整理记录写在本机 DataStore，照片文件留在系统相册里，直到清空垃圾桶。详见 [隐私说明](PRIVACY.md)。

## 从源码构建

环境要求：

- JDK 17 或更高（CI 用 Temurin 21）
- Android SDK 36
- Gradle 9.4.1（通过 `./gradlew` 自动下载）

```bash
make android-debug           # 构建 debug APK（./gradlew assembleDebug）
make android-release         # 构建 release APK
make android-install         # 安装 debug APK 到连接的设备
make android-install-release # 安装 release APK；连着多台时在终端里选
make test                    # 单元测试（./gradlew testDebugUnitTest）
make lint                    # Android Lint（./gradlew lint）
make android-test            # instrumentation 测试（需要连接设备或模拟器）
make help                    # 列出全部命令
```

技术栈：Kotlin、Jetpack Compose、MVVM + UseCase、Coroutines/Flow、Hilt、Navigation Compose、Coil、MediaStore、DataStore、Haze。架构是 `Compose → ViewModel → UseCase → Repository → MediaStore / DataStore`（见 `docs/architecture.md`）。设计和交互规格在 `docs/`。

仓库里还有 iOS 的 SwiftUI 版，在 `ios/`，见 [ios/README.md](ios/README.md)。商店版可以一次性买断完整整理额度，只在购买或恢复时与 Apple 通信，不上传照片。

## 参与贡献

见 [CONTRIBUTING.md](CONTRIBUTING.md) 和[行为准则](CODE_OF_CONDUCT.md)。安全问题按 [SECURITY.md](SECURITY.md) 报告。版本变化见 [CHANGELOG.md](CHANGELOG.md)。

## 校验 APK

发布版 APK 由 GitHub Actions 在打 `v*` 标签时构建并签名。证书 SHA-256：

```text
78:A6:BD:4F:43:2A:F2:7A:D7:57:3B:95:1F:89:8D:7D:33:BC:7D:74:7C:2A:42:BF:EE:B2:93:04:D5:8F:49:80
```

可以用 `apksigner verify --print-certs cleanphotos.apk` 核对。

## 许可证

GNU General Public License v3.0（GPLv3），见 [LICENSE](LICENSE)。第三方字体、照片和依赖见 [NOTICE](NOTICE)。版权归项目作者 Winters Zhang 所有，官方应用商店发行版由版权方按对应商店条款发布。

## 社区

感谢 [LINUX DO](https://linux.do) 社区。
