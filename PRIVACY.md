# Privacy Policy / 隐私说明

English | [简体中文](#简体中文)

## English

Last updated: 2026-11-29

CleanPhotos works entirely on your device.

- **No network access on Android; StoreKit only on iOS when purchasing.** The Android app does not declare the `INTERNET` permission, so it cannot send or receive data over the network. The iOS App Store edition never uploads your photos or cleanup history; it communicates with Apple StoreKit / the App Store strictly when you choose to purchase or restore the one-time full unlock (`com.winters.cleanphotos.full_unlock`).
- **No analytics, ads, crash reporting or accounts.** The app includes no third-party SDKs for these purposes.
- **Permissions requested:**
  - `READ_MEDIA_IMAGES` and `READ_MEDIA_VIDEO` (Android 13+) or `READ_EXTERNAL_STORAGE` (Android 12L and below) to show your photos and videos.
  - `READ_MEDIA_VISUAL_USER_SELECTED` (Android 14+) so you can grant access to selected photos only.
  - `ACCESS_MEDIA_LOCATION` (optional, Android 10+) to read embedded photo/video coordinates strictly on-device and look up city/county names in the bundled offline index (`places_v1.bin`) for the "Random day" feature. If denied, "Random day" simply omits place names; locations never leave the device.
  - `WRITE_EXTERNAL_STORAGE` (Android 8–10 only), requested when you first empty the trash, so the app can delete the photos you confirmed. Android 11+ shows the system delete confirmation instead.
  - `POST_NOTIFICATIONS` (Android 13+), requested the first time you confirm a video compress, so progress and cancel can appear in the notification shade after you leave the page. Denying it does not stop the compress; the app simply does not post that notification. Later compresses do not ask again. Android 12 and below has no such prompt.
- **What is stored, on the device only** (Jetpack DataStore, `cleanphotos_preferences`):
  - IDs of photos you favorited, moved to the in-app trash (with the time moved), or have seen;
  - whether the first-use tutorial was shown, whether the one-time Random Day invite card was dismissed (`has_seen_random_day_invite`), and a count of successful up and down swipes (the screen no longer uses it to draw hints);
  - the total size freed by emptying the trash, and when the trash reminder was last shown.
  These records are excluded from Android cloud backup and device transfer.
- **Your photos are never copied or uploaded.** Moving a photo to the trash only records it in the app. Photos are permanently deleted only when you empty the trash and confirm, and on Android 11+ the system shows its own delete prompt.
- Uninstalling the app or clearing its data removes all stored records (on iOS, your free-tier counter and cached unlock flag stay in the local device Keychain so reinstalling does not lose or reset them, and never leave your device).

Questions: open an issue at <https://github.com/winterszhangdong/cleanphotos/issues>.

## 简体中文

最后更新：2026-11-29

理照的所有处理都在你的设备上完成。

- **Android 不联网；iOS 仅在主动买断或恢复购买时访问 Apple 商店**：Android 清单没有声明 `INTERNET` 权限，无法通过网络收发任何数据；iOS 商店版同样不上传任何照片、整理记录或行为数据，仅在你主动点击「一次性买断」或「恢复购买」时与 Apple StoreKit / App Store 通信。
- **没有统计、广告、崩溃上报或账号**：不包含这类第三方 SDK。
- **申请的权限**：
  - `READ_MEDIA_IMAGES` 和 `READ_MEDIA_VIDEO`（Android 13+）或 `READ_EXTERNAL_STORAGE`（Android 12L 及以下），用于显示你的照片和视频；
  - `READ_MEDIA_VISUAL_USER_SELECTED`（Android 14+），可以只授权部分照片；
  - `ACCESS_MEDIA_LOCATION`（可选，Android 10+），仅在本地读取照片和视频内置经纬度，并通过离线安装包内的地名表（`places_v1.bin`）在「随机一天」展示城市/县区名；拒绝该权限仅隐藏地名、不阻塞使用，App 没有联网权限，不会上传或共享任何位置；
  - `WRITE_EXTERNAL_STORAGE`（仅 Android 8–10），第一次清空垃圾桶时申请，用于删除你确认过的照片。Android 11+ 改用系统删除确认。
  - `POST_NOTIFICATIONS`（Android 13+），第一次确认压缩视频时申请，用来在离开清理页后于通知栏显示进度和取消。拒绝不停止压缩，只是不发这条通知。已经允许或已经拒绝，以后不再问。Android 12 及以下没有这次询问。
- **只存在本机的数据**（Jetpack DataStore，`cleanphotos_preferences`）：
  - 你收藏、移入 App 内垃圾桶（含移入时间）和看过的照片 ID；
  - 是否看过首次教学、是否已关闭「随机一天」一次性首页引导卡（`has_seen_random_day_invite`），以及累计成功上下滑的次数（界面不再用它画提示）；
  - 清空垃圾桶累计释放的空间大小，以及上次显示垃圾桶提醒的时间。
  这些记录不参与 Android 云备份和换机迁移。
- **照片不会被复制或上传**：移入垃圾桶只是在 App 里做记录；只有清空垃圾桶并确认后才会永久删除，Android 11+ 还会弹出系统删除授权，Android 8–10 需要先授予存储写入权限。
- 卸载 App 或清除应用数据会删除以上所有记录（iOS 版的免费体验计数与本地买断缓存保存在本机钥匙串中，仅留存设备本地，重装不会重置或丢失）。

有疑问请在 <https://github.com/winterszhangdong/cleanphotos/issues> 提 issue。
