# CleanPhotos iOS（理照）

SwiftUI 版「理照」。照片页范围、随机一天、相似、收藏整理、清理页、垃圾桶，以及视频、实况照片和嵌在 JPEG / HEIC 里的厂商动态照片，播放已与安卓版对齐（规格见仓库根目录 `docs/`）。厂商视频的解析在 `CleanPhotos/Domain/MotionPhotoLocator.swift`，只在清理页、垃圾桶预览和相似对比的当前张读文件。收藏整理写进系统相册，不是安卓那种搬文件。最低 iOS 17，仅暗色。

SwiftUI port of CleanPhotos. Photo scopes, random day, similar photos, filing, review, trash, and playback of videos, Live Photos, and vendor motion clips embedded in JPEG / HEIC match the Android app (specs in `docs/`). The embedded-clip parser is `CleanPhotos/Domain/MotionPhotoLocator.swift`; it reads a file only for the current review, trash-preview, or similar-compare photo. Filing adds photos to PhotoKit albums instead of moving files. iOS 17+, dark only.

## 构建 / Build

工程由 [XcodeGen](https://github.com/yonaskolb/XcodeGen) 从 `project.yml` 生成，`CleanPhotos.xcodeproj` 不入库。
The Xcode project is generated from `project.yml` and is not checked in.

```bash
cd ios
xcodegen generate
open CleanPhotos.xcodeproj
# 或命令行 / or:
xcodebuild -project CleanPhotos.xcodeproj -scheme CleanPhotos \
  -destination 'platform=iOS Simulator,name=iPhone 17' build
xcodebuild -project CleanPhotos.xcodeproj -scheme CleanPhotos \
  -destination 'platform=iOS Simulator,name=iPhone 17' -only-testing:CleanPhotosTests test
```

仓库根目录：

```bash
make ios-install                     # 编译 debug，装到当前连上的 iPhone 并打开（保留本机数据）
make ios-install-release             # 编译 release，装到当前连上的 iPhone 并打开（判断动效以它为准）
make ios-install IOS_DEVICE=<UDID>   # 连着多台时指定；release 同样加在命令后面
make ios-install-sim                 # 编译 debug，装到模拟器并打开（保留模拟器里的数据）
make ios-install-sim-release         # 编译 release，装到模拟器并打开
make ios-install-sim IOS_SIMULATOR=<名字或UDID>  # 多台时指定；release 同样加在命令后面
make ios-reset-purchase              # 清除 iPhone 上理照的本地买断测试交易，保留免费额度
make ios-reset-purchase IOS_SIMULATOR="iPhone 18 Pro"  # 在指定模拟器执行同一操作
```

真机签名用本机 `Secrets.xcconfig` 里的 Team（从 `Secrets.example.xcconfig` 复制）。模拟器构建不签名。动效流畅度以 Release 包、真机为准。Judge smoothness on a Release build on a real device.

StoreKit 本地测试配置见 `CleanPhotos.storekit`（商品 `com.winters.cleanphotos.full_unlock`，已挂在 `CleanPhotos` Scheme 的 Run 动作下）。

## 目录 / Layout

- `CleanPhotos/App`：入口、Tab 外壳、语言、照片打开转场
- `CleanPhotos/Design`：颜色、字体、间距、动效 token 与通用组件
- `CleanPhotos/Data`：PhotoKit 读取与删除，收藏 / 已看 / 垃圾桶本地存储，Keychain 额度与 StoreKit 2 买断协调（`QuotaKeychainStore`、`EntitlementStore`）
- `CleanPhotos/Domain`：与 UI 无关的规则（审阅账本、小结页、垃圾桶溶解时钟、免费额度规则 `CleanupQuotaRules`），有单元测试
- `CleanPhotos/Features`：Auth / Photos / Review / Favorites / ContactSheet / Similar / RandomDay / Trash / Playback / Unlock
- `scripts/`：模拟器截图、录屏、性能采集等开发脚本（`perf-device.sh` / `perf-exit.sh` 需设置 `DEV` 与 `TEAM`）

模拟器反复弹「PosterBoard 意外退出」是系统锁屏壁纸进程在崩，不是 App 的问题。开机后跑 `scripts/quiet-sim.sh [UDID]`：关掉崩溃对话框（日志仍在 `~/Library/Logs/DiagnosticReports`），并停用 PosterBoard，保持到下一次 `simctl erase`。`seed-audit-sim.sh` 抹掉重开后会自己再跑一遍。恢复弹窗：`defaults delete com.apple.CrashReporter DialogType`。
