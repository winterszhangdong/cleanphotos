# 架构设计

## 技术栈

项目使用：

- Kotlin
- Jetpack Compose
- MVVM
- UseCase
- Coroutines
- Flow
- Coil
- Media3 1.11.1：`media3-exoplayer` 只播清理页和垃圾桶预览；`media3-transformer` 与 `media3-effect` 用于视频压缩（SDR 优先 HEVC，HDR 按设备能力保留动态范围）并配合 `InAppMp4Muxer` 写容器时间戳与地理坐标。不升版本，不加 INTERNET 权限。
- MediaStore
- DataStore
- Hilt
- Navigation Compose
- Haze 1.7.0：玻璃模糊，见下文 core/design

---

## 分层结构

项目采用以下调用链：

```text
Compose
  ↓
ViewModel
  ↓
UseCase
  ↓
Repository
  ↓
MediaStore / DataStore
```

---

## 分层职责

### Compose

负责：

* 渲染界面。
* 展示状态。
* 接收用户操作。
* 调用 ViewModel 暴露的事件回调。
* 管理纯 UI 动画状态。

不负责：

* 不访问 Repository。
* 不访问 MediaStore。
* 不写业务逻辑。
* 不处理数据持久化。

---

### ViewModel

负责：

* 维护页面状态。
* 调用 UseCase。
* 处理页面事件。
* 控制清理流程。
* 控制清理页水平切换当前照片。
* 控制撤回逻辑。
* 控制教学显示状态。
* 控制垃圾桶页模式切换（Grid / Selection / Preview）。
* 根据 ReviewScope 决定清理页手势语义（上滑均为移入垃圾桶；下滑收入底片袋，AllPhotos 0 号位收藏，Favorites 0 号位取消收藏，后接智能排序相册）。
* 暴露系统媒体授权的一次性事件，并处理授权结果。
* 系统媒体授权仅用于永久删除（DeletePermanently），收藏、取消收藏、移动到 App 内垃圾桶和从 App 内垃圾桶恢复都不需要系统授权。
* 不负责图片请求身份或缩放渲染细节；清理页交给 `ReviewStage`，垃圾桶预览交给 `ui/photopager`。
* 清理页左右翻页先在 `ReviewStageState` 本地切到目标页，ViewModel 的序列异步跟上（见 review 一节）。
* 页面状态的计算（排序、分组、会话序列、小结、全库 combine）不在主线程：ViewModel 注入 `@DefaultDispatcher`（`core/coroutines/DispatchersModule.kt`），在 combine 后 `flowOn` 到它。数据流默认跑在收集方的 viewModelScope（主线程），一次滑动会连锁触发多轮全库计算（返回栈里的照片页、收藏页也会跟着重算），正好压在离场 / 翻页动画里。清理页上下滑仍由 `act()` 在主线程同步返回下一页 key，UI 不等界面状态。
* 界面状态里内容没变的集合沿用上一份实例（如清理页的 `pages` / `progress` / `summaries`），避免无关字段变化引起整台重组。

---

### UseCase

负责：

* 单一业务动作。
* 封装业务规则。
* 提供可测试的业务入口。

示例：

```text
切换当前清理照片
收藏照片
移动照片到垃圾桶
恢复照片
撤回上一次操作
读取教学状态
保存教学状态
```

---

### Repository

负责：

* 抽象数据来源。
* 对上层隐藏 MediaStore 和 DataStore 细节。
* 提供照片查询、收藏、移动到垃圾桶、恢复等能力。
* 将需要系统媒体授权的操作转换为明确的操作结果。
* MediaStore 查询 / 更新（ContentResolver，binder 调用）一律在 `Dispatchers.IO` 上执行，不依赖调用方所在线程：ViewModel 从 viewModelScope（主线程）调用，单次整库查询在真机上就要 11–17ms。
* 打开进程时系统图库可能还没就绪。主查询失败（例如 `Volume external_primary not found`、查询返回 null）会在加载态里短重试，仍失败才向上抛，并且不会把这次记成已经加载过。null 游标不是空图库，避免失效清理把收藏和垃圾桶记录删掉。
* 失效清理不用展示用的默认查询。展示列表只含当前挂载的卷，卸载的 SD 卡上的照片不能出现在可操作列表里。Android 12+ 另做带 `QUERY_ARG_INCLUDE_RECENTLY_UNMOUNTED_VOLUMES` 的 id 查询（未进系统垃圾桶和系统垃圾桶各一次），这组 id 才用来清理。Android 11 要最近出现过的卷都还挂着，才用默认查询的 id 加上系统垃圾桶 id。Android 10 及以下证明不了查询完整，不清理。存在性查询失败、只有部分照片权限、或还有卸载卷对不上时，整次跳过清理。离线记录留在 DataStore，卷重新挂上并出现在展示查询后才回到列表。

---

### DataSource

负责：

* 访问 MediaStore。
* 访问 DataStore。
* 执行平台相关逻辑。

包含：

```text
MediaStorePhotoDataSource
MediaStoreTrashDataSource
PhotoHashDataSource
AppTrashStateDataSource
AppFavoriteStateDataSource
AppSeenStateDataSource
MotionPhotoDataSource
```

说明：

* `AppTrashStateDataSource` 使用 DataStore 管理 App 内垃圾桶状态（写入/读取/删除软删除记录），垃圾桶操作不再直接操作 MediaStore IS_TRASHED 字段。
* `AppFavoriteStateDataSource` 使用 DataStore 管理 App 内收藏状态，收藏/取消收藏不再触发系统授权，仅写入本地 DataStore。
* `AppSeenStateDataSource` 使用 DataStore 管理"已看过"状态，用于未看光点、「仅未看过」过滤、当天进度与月份条「整理完的天」。

---

## 项目结构

```text
com.example.photocleaner
├── core
│   ├── design
│   ├── navigation
│   ├── permission
│   ├── datastore
│   ├── media
│   └── util
├── data
│   ├── datasource
│   ├── preferences
│   └── repository
├── domain
│   ├── model
│   ├── repository
│   └── usecase
├── ui
│   └── photopager
└── feature
    ├── allphotos
    ├── contactsheet
    ├── favorites
    ├── review
    ├── similar
    └── trash
```

---

## core 模块

### core/design

放置：

* 主题
* 颜色（`DarkroomColors` — 暗房色：room/tray/rim/paper/dim/faint/fade/fadeDeep/delete/amber/glass，数值与 docs/ui-design.md 一致）
* 字体（`DarkroomType`：Noto Sans SC 400/500/600/700、Schibsted Grotesk 500/600/700 tnum、IBM Plex Mono 400/500；图标仍用 Material Symbols 子集）
* 尺寸与圆角（`Dimens`）
* Motion（`Motion.kt`：时长档位、四条贝塞尔曲线、四档弹簧、显影参数、手势阈值；`AnimationScale` 读系统动画缩放）
* API 分级（`ApiTier.kt`，唯一的 SDK_INT 判断处；`Haptics.kt` 按分级选择触感常量）
* 玻璃背景模糊 `GlassBackdrop.kt`（Haze 1.7.0，按 `ApiTier.hasBlur` 分级）。`hazeSource` 每帧 `GraphicsLayer.record` 整棵子树，所以只包导航底下那条实色带，不包网格；预测性返回的上一页快照只在离开前那一帧录一次（`captureBackdropOnce`）
* 共享导航层（`core/navigation`）：`AppDock` / `AppDockBar` / `AppShellViewModel` 把底部导航提升到 NavHost 之外，各页用 `AppDockEffect` 声明显示、隐藏和遮罩；`SharedPhoto.kt` 共享元素；`PredictiveBack.kt` 预测性返回
* 启动时后台预载全部字重（`CleanPhotosApp`），避免首次用到某个中文字重时主线程同步加载
* 动画中的色调（清理页压暗 / 去色、显影）用 `graphicsLayer` 的 `colorFilter`，不用每帧 `saveLayer`：内容在离屏层里只画一次，之后每帧只改合成参数。会随动画每帧变化的绘制（如清理页的过阈值描边、导航下划线）放在色调层 / 玻璃模糊层之外的独立层里，否则会让整层每帧重画
* iOS 网格首屏显影（照片、收藏，以及相似列表第一次出组）不在 `UICollectionViewCell` 里嵌 SwiftUI，也不每帧跑 `CIFilter`。灰度用一次 `vImage`（Rec.709），之后每帧只改两层 `CALayer`（灰度叠层透明度、明暗反差幕的颜色）。全进程共用一个 `CADisplayLink`，播完即停；开始滚动或离开该页后本进程不再重播。系统「减弱动态效果」打开时直接显示终态。角标留在幕层上面
* 垃圾桶三列网格优先显示已缓存的照片页缩略图，后台补加载三列尺寸。iOS 有同尺寸原色图时直接在后台生成退影图，较小的图只作占位。Android 沿用 `GridThumbFetcher`，用照片页内存缓存占位，三列结果单独缓存；补图失败时保留已有小图。
* 动效是否流畅以 release 包为准（安卓 `make android-install-release`，R8 + 库自带基线配置；iOS `make ios-install-release`）；debug 包同样的动画会明显更卡
* Coil：内存缓存 30%，解码限 2 个并发；注册 coil-video 的 `VideoFrameDecoder`，网格、小结页、清理页和垃圾桶预览的静态层用视频 uri 画首帧；网格缩略图和 JPEG / HEIC 的清理页大图都用 `RGB_565`。网格缩略图走 `GridThumbFetcher`（系统 `loadThumbnail`）。JPEG、HEIC，以及长边不超过 4096 的 PNG，清理页和相似对比的一倍图按屏幕大小解原图。不知道边长或更长的 PNG 一倍请求 `StillPreview`（系统缩略图）。RAW 一倍请求 `RawEmbeddedPreview`（文件内预览），没有预览才退回系统缩略图，不解原图。环境光仍是 96px：PNG 和 RAW 用系统缩略图。RAW 预览的长边小于屏幕，或大 PNG 停在当前张时，只给这一张再解到屏幕大小；滑走取消，邻页不预取。放大超过 1 倍时，RAW、大 PNG，以及原图至少是一倍那张 1.2 倍的图片（`zoomAddsDetail`，含长截图和 JPEG / HEIC 照片；视频除外）只给当前这一张解码一张清楚图：按 3 倍屏幕边长的方框 Fit（仍是 `RGB_565`），也就是放大到上限时照片的屏幕像素，不超过原图；先跟着放大，解码成功并进内存缓存后才换上，失败就留在正在显示的那张上。放回 1 倍后已经解好的更清楚图继续显示。RAW 和 PNG 都不写进 Coil 磁盘缓存。Android 8–9 没有 `loadThumbnail`，系统缩略图退回按目标尺寸采样原图；RAW 有内嵌预览时不走这条。播放是另一层 TextureView，不改静态图请求。清理页环境光把 96px 小图按屏幕上的 36dp 折算半径做一次盒式模糊并缓存，当前页、左右邻页、离场页和撤回让位页直接画这张图。alpha 为 0 的垫底页不画。不再对整页做实时 RenderEffect
* 通用组件：玻璃按钮 `GlassIconButton`、底部导航胶囊 `AppBottomBar`、里程表数字 `OdometerText`、显影 `Modifier.develop`、范围刻度 `ScopeDial`
* 间距
* 通用组件
* 图标（`DraftIcons` 画返回、日期箭头和勾；其余仍可用 `MaterialSymbol`）
* `DarkroomMenu`（暗色玻璃菜单：192dp、圆角 16、内边距 4、菜单项 44dp/圆角 12；可分多段，段间细线；开关项画 36×20 轨道）
* 动效常量

### core/media

播放器是渲染器，和 Coil 一样留在 UI 层。不进 ViewModel，不进 data 层。

* `PlaybackEngine`：清理页一个、垃圾桶预览一个。Composable `remember` 创建，`DisposableEffect` 释放。`Lifecycle.Event.ON_STOP` 暂停，`ON_START` 只把「已回到前台」标回来，不立刻 `play()`。
* 视频：`MediaItem.fromUri`。动态照片：`ProgressiveMediaSource` + `ResolvingDataSource`，把读取范围收成 `MotionPhotoVideo` 的 offset / length。各厂商同一条路，不用 Media3 自带的 JPEG/HEIC 动态照片 extractor。
* `PlaybackSurface`：`AndroidView(TextureView)`，`isOpaque = false`。监听 `onVideoSizeChanged`（宽高 × 像素比；Media3 1.11 已在解码端转正），在叠层里按视频自己的比例 Fit 居中；尺寸未到或 `onRenderedFirstFrame` 之前 `graphicsLayer` alpha 为 0。不用 SurfaceView，否则去色、圆角、离场飞行带不走画面。未引入 `media3-ui-compose`，避免和 Compose BOM 2026.02.01 冲突。控件图标是 `DarkroomIcons` 的 Play（实心三角）/ Pause（两根实心条）/ Motion / SoundOn / SoundOff。
* `PlaybackCenterButton` / `PlaybackProgressRow` / `MotionReplayPill` / `PlaybackAutoplay`：停稳后延迟 `PLAYBACK_START_DELAY` 再播。这段延迟里中心键不出现；系统关闭动画时不自动播，未开始直接显示。播放中单击只切换暂停键、进度行和返回的显隐，不改播放，日期和文件信息仍收着；点中心键才播放或暂停。拖动或点按进度，松手后从该位置直接开始播放，暂停和播完都一样，控件收回。底是实色 `DarkroomColors.Glass` 加 `GlassRim`，不走 `glassBlur`：TextureView 采不到背景。进度行在 chrome 层，自己的 pointerInput 里同时处理点按和拖动。进度行显示时，清理页文件信息行不再追加时长。静音是 `volume = 0f` 且不申请音频焦点；取消静音才 `handleAudioFocus = true`。动态照片 `ensureMuted` 恒为静音，不改 ViewModel 记住的开关。
* 是否自动播放只看系统动画开关，视频和动态照片同一条，都是 `REPEAT_MODE_OFF`。视频 `STATE_ENDED` 时先 `pause` 再 `seekTo(0)`，`ended` 保持到下一次真正开播或用户拖进度。`started` 用来区分「还没开始」和「手势暂停」。
* `VideoCodecCapabilities`：通过 `MediaCodecList` 和 Media3 的 HDR 编码条件区分硬件 HEVC、10-bit HLG、PQ 和杜比视界 8.4。
* `Media3VideoCompressor` 由 Repository 调用，Composable 不碰 Transformer。按计划缩放到偶数尺寸，旋转烤进画面；通过 `InAppMp4Muxer.Factory` 把原始 `Mp4TimestampData` 与 `Mp4LocationData` 写入 MP4 文件头。降级梯子：优先 HEVC + KeepHdr → 失败时依次回退 OpenGL SDR 色调映射 → MediaCodec 色调映射（API ≥ 31）→ H.264 编码 → AAC-LC 160kbps 音轨 → 固定帧率，成功即停。只有读到三星 SEF 慢动作元数据才展平，不内置软解。先写应用缓存，完成后再以 `IS_PENDING` 插入原来的文件夹；API 26–28 用 `DATA` 写到原目录。失败、取消或省不出 15% 空间删掉缓存和未完成的行。

### core/navigation

放置：

* 页面路由
* 导航参数
* 导航扩展方法

### core/permission

放置：

* 相册权限判断
* 权限请求状态
* Android 版本差异处理

### core/datastore

放置：

* DataStore 基础配置
* 偏好字段 key

### core/media

放置：

* MediaStore 通用工具
* Uri 构建工具
* 媒体权限辅助方法

### core/util

放置：

* 日期格式化
* 文件大小格式化
* 通用扩展函数

### ui/photopager

放置：

* 这一组只给垃圾桶预览（`TrashPreviewOverlay`）用。清理页不用它，自绘三页在 `feature/review/ReviewStage`。
* `PhotoPager`：三页横向预览容器。负责页面过渡 — 水平偏移、pageScale、pageAlpha、parallax、zIndex。全局背景只在根 Box 绘制一次。每页由 wrapper Box 处理过渡参数，内容为 `PhotoPagerPhoto`。本组件是纯渲染组件，不包含手势检测。
* `PhotoPagerPhoto`：纯图片内容组件，只负责 AsyncImage 渲染、zoom 平移与缩放、垂直手势偏移和加载失败 UI。默认 `ContentScale.Fit`。不再处理页面级水平偏移或单页背景。稳定 `ImageRequest` 身份，避免手势重组期间频繁重建请求。
* `PhotoPagerLayout`：纯布局数据模型，输出 `PhotoPagerPage` 列表，每页携带 pageScale、pageAlpha、pageParallaxOffsetPx、zIndex 等过渡参数。`calculatePhotoPagerTransitionProgress` 从水平偏移计算过渡进度（0..1）。已移除 `contentOffsetXPx`、`calculatePhotoPagerFitHorizontalGutter`、`calculatePhotoPagerRevealProgress`。
* `PhotoPagerZoom`：缩放参数与纯函数（`clampPhotoPagerZoom`、`adjustPinchZoomDelta`）。
* `PagerGestureDetector`：统一手势检测器（`detectPagerGestures`）和缩放状态（`PagerZoomState`），在单一 pointerInput 中处理 drag / pinch / zoomedPan / doubleTap，避免父子 pointerInput 冲突。
* `HorizontalSwipeState`：纯水平方向滑动状态，用于只需左右翻页的场景（如垃圾桶预览），支持边界阻力、阈值判定、弹性回弹和飞出动画。

---

## data 模块

```text
data
├── datasource
├── preferences
└── repository
```

### datasource

包含：

```text
MediaStorePhotoDataSource
MediaStoreTrashDataSource
PhotoHashDataSource
AppTrashStateDataSource
AppFavoriteStateDataSource
AppSeenStateDataSource
AppSimilarResolvedDataSource
PhotoSharpnessDataSource
MotionPhotoDataSource
AppFilingLogDataSource
AppPendingFilingDataSource
MediaStoreAlbumDataSource
```

职责：

* 查询系统照片和视频：图片表、视频表分别查询后按拍摄时间合并，没有视频权限时只查图片；填充 mediaType / durationMs / relativePath / bucketName（含 IS_FAVORITE，仅用于首次迁移系统收藏）。
* `PhotoHashDataSource`：取小图算 64 位 dHash，结果只缓存在进程内存，供相似照片分组。同一 id 的体积或宽高变了就重算。
* `PhotoSharpnessDataSource`：只给已经成组的照片取约 512px 长边，算拉普拉斯方差，同样只缓存在进程内存。同一 id 的体积或宽高变了就重算。
* `AppSimilarResolvedDataSource`：DataStore 字符串集合，一条记录是一组已处理照片的 id。格式非法直接抛错。
* 永久删除照片（移入 / 移出垃圾桶是 App 内语义，只写 DataStore）。
* `AppTrashStateDataSource`：使用 DataStore 管理 App 内垃圾桶的软删除记录（upsertEntry / observeEntries；删除走 removeIn，失效清理走 removeMissingIn）。
* `AppFavoriteStateDataSource`：使用 DataStore 管理 App 内收藏记录（upsertEntry / upsertEntries / removeEntries / observeEntries；失效清理走 removeMissingIn）。
* `AppSeenStateDataSource`：使用 DataStore 管理已看过状态（markSeen / observeSeenIds；删除走 removeIn，失效清理走 removeMissingIn）。
* `AppFilingLogDataSource`：DataStore 字符串集合 `app_filing_log`，印样表与清理页装袋记录，供收藏页「已冲洗」和底片袋智能排序。
* `AppPendingFilingDataSource`：DataStore 字符串集合 `app_pending_filing`，管理 Android 清理页下滑归入相册的暂存队列（0 弹窗），离开后在照片页汇总条一键批量授权写回。
* `MediaStoreAlbumDataSource`：印样表装袋的文件移动和系统授权请求（见下面「印样表装袋设计」）。
* `MotionPhotoDataSource`：只在当前页（可预取下一张图）按需识别动态照片。`ContentResolver.openFileDescriptor(uri, "r")` 整段在 `Dispatchers.IO`，用 `FileChannel` 随机读头部和尾部。解析是 `MotionPhotoLocator` 对随机读接口的纯函数。识别不到返回 null。IO 异常抛出，不在这里吞。整库查询不调用它。

### preferences

包含：

```text
UserPreferencesDataSource
```

职责：

* 保存是否看过教学。
* 读取用户偏好。
* `total_freed_bytes`（Long，默认 0）：累计已确认永久删除的字节，只增不减。

### repository

包含：

```text
PhotoRepositoryImpl
ReviewRepositoryImpl
SimilarPhotoRepositoryImpl
UserPreferencesRepositoryImpl
MotionPhotoRepositoryImpl
```

职责：

* 实现 domain 层 Repository 接口。
* 聚合 DataSource。
* 对上层隐藏平台细节。
* `MotionPhotoRepositoryImpl`：非图片直接返回 null，不进缓存。命中按 `photo.id:size`（size 为空用 -1）记在访问序 `LinkedHashMap` 里，上限 256，同步访问。缓存 null。抛出的 IO 失败不缓存。不再自己切 `Dispatchers.IO`，文件读取整段在 `MotionPhotoDataSource`。

---

## domain 模块

```text
domain
├── model
├── repository
└── usecase
```

### model

放置业务模型：

```text
PhotoItem（含 mediaType / durationMs / relativePath / bucketName）
MediaType（枚举：Image / Video）
PhotoFilterMode（枚举：AllPhotos / Screenshots / LargeFiles / ChatApps / OnThisDay）。「只看没看过」是布尔 unseenOnly，不是枚举项
SmartFilterRules（截图 / 大文件 / 聊天软件存图判定）
OnThisDayRules（那年今天：本地月日相同且年份更早；今天由调用方传入）
PhotoFilterRules（范围判定入口：AllPhotos 一律命中，其余分给 SmartFilterRules / OnThisDayRules）
ScopeLayout（枚举：Day / Month / Flat。照片页各范围的分组方式）
SimilarGroup（recommendedId + sharpness）、SimilarMark、SimilarRules、DHash、Sharpness（相似照片分组和清晰度）
PhotoDateGroup
PhotoAction
PhotoActionType（枚举：Favorite / Unfavorite / MoveToTrash）
ReviewSession
ReviewScope（枚举：AllPhotos / Favorites）
AppTrashEntry（App 内垃圾桶条目：photoId + movedToTrashAt + wasFavorited + favoritedAt）
TrashReminderRules（只留 AGE_THRESHOLD_MS = 30 天，给垃圾桶页用）
MotionPhotoVideo（offset、length）
PlaybackTarget（Video(uri) / MotionPhoto(uri, MotionPhotoVideo)）
自动播放（只看系统动画开关；视频和动态照片同一条，不循环。iOS 为 PlaybackRules）
AppFavoriteEntry（App 内收藏条目：photoId + favoritedAt）
TrashScreenMode（枚举：Grid / Selection / Preview）
```

### repository

定义接口：

```text
PhotoRepository（observeAllPhotos 排除 App 垃圾桶和 App 收藏中的照片；observeFavoritedPhotos 返回 App 收藏中且不在垃圾桶的照片；observeTrashedPhotos 返回 App 内垃圾桶照片；refreshPhotos 含一次性迁移和失效条目清理；只有部分照片访问权时两者都跳过，否则会把未选中照片的状态当成失效删掉）
ReviewRepository（favoritePhoto / removeFavorite / moveToTrash / restoreFromTrash 直接写 DataStore 后返回 Success，不触发系统授权；照片页多选另有 favoritePhotos / removeFavorites / movePhotosToTrash 批量接口，每个 Store 一次写入；deletePhotosPermanently 仍通过 MediaStore）
SimilarPhotoRepository（hashPhotos / measureSharpness：进度流；单张失败跳过）
SimilarResolvedRepository（observeResolved / addResolved / removeResolved）
UserPreferencesRepository（教学、滑动次数、累计释放。不再读写 trash_reminder_shown_at）
MotionPhotoRepository（locate(photo): MotionPhotoVideo?）
```

### usecase

定义单一业务动作。一个文件里可能放同一类的几个 UseCase（如 `SeenStateUseCases.kt`、`AlbumUseCases.kt`）。

```text
照片与分组
  ObserveAllPhotosUseCase / EnsurePhotosLoadedUseCase（本进程还没加载照片表时先加载）
  SortPhotosUseCase / FilterPhotosUseCase
  BuildPhotoSectionsUseCase（按天、按月或平铺；capVisible 决定按天时是否只露前 8 张）
  ObserveSeenIdsUseCase / MarkPhotoSeenUseCase / ObserveUnseenCountUseCase / ObserveAllSeenStatsUseCase
  ObserveLibraryDayStateUseCase

清理会话
  StartReviewSessionUseCase（接受 sortOrder、filterMode、scope、unseenOnly）
  BuildReviewPagesUseCase（会话序列，含预判插入的小结页）
  BuildSessionDayProgressUseCase / ShouldInsertDaySummaryUseCase / BuildDaySummaryUseCase / BuildMonthProgressUseCase
  FavoritePhotoUseCase / RemoveFavoritePhotoUseCase / MovePhotoToTrashUseCase / UndoPhotoActionUseCase
  BatchFavoritePhotosUseCase / BatchMovePhotosToTrashUseCase / ResolveBatchFavoriteUseCase / UndoBatchActionUseCase
  ObserveTutorialStateUseCase / SetTutorialSeenUseCase

随机一天
  PickRandomDayUseCase / ResolveDayPlaceUseCase（离线地名）
  ObserveRandomDayInviteSeenUseCase / SetRandomDayInviteSeenUseCase

相似
  ObserveSimilarGroupsUseCase（先哈希分组，再只给组内照片算清晰度，一次性出组）
  GroupSimilarPhotosUseCase

收藏整理（印样表 · 底片袋）
  BuildAlbumsUseCase / PrepareAlbumMoveUseCase / FilePhotosToAlbumUseCase / UndoFilingUseCase
  RequestSystemFavoriteUseCase / ObserveFilingLogUseCase / BuildFiledDaysUseCase

垃圾桶
  ObserveTrashedPhotosUseCase / ObserveTrashMovedAtUseCase / ObserveTrashSummaryUseCase / SumPhotoBytesUseCase
  RestorePhotoFromTrashUseCase / RestorePhotosFromTrashUseCase / DeletePhotosPermanentlyUseCase
  ObserveTotalFreedBytesUseCase（读 total_freed_bytes）/ AddFreedBytesUseCase（累加已确认删除的字节，bytes 必须 > 0）

媒体与语言
  LocateMotionPhotoVideoUseCase（图片走 Repository；视频直接变成 PlaybackTarget.Video，不读文件）
  CompressVideoUseCase（一条普通视频按指定预设转码、校验时长与 ≥15% 省空间底线、收藏和看过迁到新文件、原片移入垃圾桶。失败、取消、时长或体积不达标时原片不动）
  GetAppLanguageUseCase / SetAppLanguageUseCase
```

iOS 不走 Media3。计划在 `VideoCompressPlan`，编排在 `VideoCompressJob`，导出在 `VideoCompressor`（`AVAssetReader` + `AVAssetWriter`：优先 10-bit HEVC 保留 HLG/PQ HDR，必要时回落 8-bit HEVC SDR，同时在文件头写入 `creationDate` 和 ISO-6709 `location`）。新资产用 `PHAssetCreationRequest` 写入并在同一次 `performChanges` 事务中加回原片所属的用户自定义相册，原片走现有 `moveToTrash`。全局串行队列与浮层由 `Features/Compress/VideoCompressQueue`（`RootView` 注入，`MainTabView` 承载全局浮层）管理；运行期间保活屏幕，切后台申请一段后台时间，中断后保留已完成项并支持回到前台继续剩余队列。

---

## feature 模块

### allphotos

负责全部照片页。

包含：

```text
AllPhotosRoute（照片页导航项里同时持有 SimilarViewModel；停稳到相似才 start，且只启动一次。对比页用同一个返回栈条目上的 ViewModel）
AllPhotosScreen（顶栏 + 范围刻度 quick return；内容区 HorizontalPager 左右滑换范围；相似列表嵌在这一页）
SimilarCompareRoute（全屏对比；手势在 feature/similar，复用清理页的判定函数，不改清理页。当前张用 LocateMotionPhotoVideoUseCase 认动态照片，只为左下角那一行字，不播放）
AllPhotosViewModel（范围 LibraryScope + unseenOnly，都不持久化。`_scope` 是停稳的范围。除当前页外只预算左右相邻页（相似邻页不算，它画分组卡片）。大文件内部用 LargestFirst，菜单排序另存。全部的 viewMode 只在内存里，离开照片页回到日期分组）
AllPhotosUiState
PhotoDateSection（日期分组的吸顶、沉浸不画标题。切换这两种视图前先 requestScrollToItem 到当前照片，清掉按行号记的预取窗。离开照片页时在组合卸掉之前记下锚点，回来再滚到日期分组或收起后的下标）
DateScrubber（全部范围的日期滑块。拖动时 requestScrollToItem，同一帧只量最后一天；按住期间预取窗为 0，格子不挂共享元素，松手再挂上）
PhotoChromeCollapse
```

### review

负责清理页。

包含：

```text
ReviewRoute
ReviewScreen          展示与系统交互（返回、横屏、压缩确认），不放业务
ReviewViewModel       会话序列、记账、撤回、播放目标
ReviewUiState
ReviewOperationQueue  已接纳的写入按入队顺序落盘，挂在进程作用域
ReviewStage           自绘三页（上一张 / 当前 / 下一张）+ 离场层
ReviewStageState      舞台即时状态：位移、缩放、离场与撤回飞行
ReviewGestures        detectReviewGestures：上下滑、左右滑、缩放、双击同一个 pointerInput
ReviewGestureMath     阈值、方向锁定、松手判定、阻尼等纯计算
ReviewChrome          进度条、顶栏、撤回胶囊等详情层
ReviewAmbient         环境光取样与模糊
ReviewSummaryPage     小结插页
ReviewTutorial        首次教学
```

说明：

* 清理页不用 `HorizontalPager`，也不用 `ui/photopager`。三页放在同一个 Box 里，每页用 `key(page.key)` 保持同一个组合节点，角色变化（下一张 → 当前 → 离场）不重建图片请求。
* 左右翻页松手决定翻页后，`ReviewStageState` 先在本地切到目标页，再用 `onPageSettled` 通知 ViewModel；ViewModel 的序列异步重建，本地用单调序号判断是否要采用 ViewModel 的页（见 `docs/interaction.md`「快速连续滑动」）。
* `ReviewViewModel` 在当前页变化时算出 `PlaybackTarget?` 和本次进入的静音状态，放进 `ReviewUiState`。视频立刻给出地址；图片先清空再异步识别，识别完若已不是当前页则丢弃。读失败打日志并当成静态图。ExoPlayer 留在 `ReviewScreen`。离场飞行和左右翻页都用 `playbackPinnedKey` 把播放器留在离开的那一页（左右滑时这一页会变成 Previous / Next，弹簧落定前继续画定格帧）。离场主体结束或横向弹簧落定后再交给新的当前页。没钉住时，只有 `engine.media` 和 `uiState.playback` 是同一个目标、并且地址就是这一页，才把 TextureView 挂上去。
* 全局视频压缩队列与前台服务在 `feature/compress/`（`ForegroundVideoCompressController` + `VideoCompressService` + `CompressSheets`），脱离具体页面生命周期。`AppShellViewModel` 与 `NavGraph` 在公共层渲染顶部悬浮队列胶囊、队列抽屉与批量/切页完成后的「去清空」闭环胶囊。API 35+ 的前台服务类型是 `mediaProcessing`，API 34 是 `dataSync`，更低版本是普通前台服务。清单声明 `FOREGROUND_SERVICE` 以及 34/35 的类型权限，另有 `POST_NOTIFICATIONS`（13+ 在压缩确认后申请，见权限设计）。轨道信息在打开确认托盘与开压时用提取器读，不进网格的 `PhotoItem` 查询。压缩期间不锁清理页左右翻页与缩放，仅禁止当前压缩项的上下滑；成功后单条在清理页内原位无感替换成新视频。
* iOS 清理页左右位移在 `ReviewDragModel`，不写在 `ReviewView` 的 `@State` 上。手指移动和落定弹簧只让 `HorizontalFollow` 改已经画好的图层（`visualEffect` 平移 + 邻页亮度），进度条和顶栏不跟着重算。翻页先换下标，再用 `ReviewPageShift` 把位移接上，弹簧收回 0。返回钮的模糊在进入清理页时建好并 `isHidden`，点开详情只改透明度；文件名和大小在翻到这张时预取。单击抬手后再等 120ms 才切换详情或播放控件。这 120ms 里若认成双击或开始拖动就取消。已经出现之后，双击仍把这一下无动画撤回去。安卓仍等系统双击超时。
* iOS 图库还在分批读取时，照片页和收藏页先不进入清理，避免会话停在首屏那一批。

### favorites

负责收藏页。

包含：

```text
FavoritesRoute
FavoritesScreen
FavoritesViewModel
FavoritesUiState
FiledSection
```

* `FiledSection`：列表底部「已冲洗」，展开状态 `rememberSaveable`，只读。

### contactsheet

负责印样表（收藏 → 某一天 → 整理）。

包含：

```text
ContactSheetRoute       // 收 effect：启动系统授权 / 请求写权限 / 飞入 / 弹回
ContactSheetScreen      // 顶栏、胶片、托盘、拖动和飞行浮层、新袋子、小结
ContactSheetViewModel
ContactSheetUiState
FilmSheet               // 胶片网格 + 唯一的 pointerInput（点按 / 横划连圈 / 长按看大图或拿起）
Envelope                // 托盘和底片袋（3D 状态只在 graphicsLayer 读取）
FilingFlight            // 拖动、悬停、偷看、飞入的状态机和浮层
NewAlbumSheet
SheetSummaryPage
```

* ViewModel 的 `Pending`（File / Undo）在授权回来之前保存要做的事；`busy` 期间不接受新的装袋，Screen 另外用 `launch` 挡住第二次点击。
* 照片从收藏里出去后由仓库 Flow 驱动：飞入效果先到，格子 `animateItem` 补位。
* iOS 同一页在 `ios/CleanPhotos/Features/ContactSheet/`。底片袋是系统用户相册（`PHAssetCollection`），由 `AlbumLibrary` 读写，不走 MediaStore 路径。几何、贴边滚动、名签位置、露角选取和拿起进度在 `Domain/ContactSheetRules.swift`（纯 Foundation，单元测试可编）。胶片是 `UICollectionView`（`ContactSheetGridView` + `FilmStripCell`）。拖动、名签和飞入是 `FilingStageView`，`CADisplayLink` 每帧写 layer，跟随 120Hz；袋子的倾斜、扇形和封口留在 SwiftUI，只吃离散的悬停 / 打开状态。PhotoKit 写入成功后发 `FilingFlightEvent`，飞完才 `finishFlight`（插队、重排、小结）。

### trash

负责垃圾桶页。

包含：

```text
TrashRoute
TrashScreen
TrashViewModel
TrashUiState
TrashPhotoGrid
TrashPhotoItem
TrashPreviewOverlay
TrashSelectionTopBar
TrashEffect
TrashScreenMode
```

说明：

* `TrashPreviewOverlay` 用本地切页缓冲：`displayPhotoId`、`displayIndex`、`pendingPhotoId`、`isHorizontalFlinging`、`settledOffsetXOverride`，实现无缝 fling 切页。用 `ui/photopager` 的 `PhotoPager` 渲染全屏预览。横向飞出开始时若当前张正在播，用 `videoPinnedId` 把 TextureView 留在飞出的那张（侧页也画），飞出结束、索引换掉之后才 `ensureLoaded` 下一张。只在 `engine.media == playback` 且地址就是当前照片时才挂到新页。`MotionPhotoRepositoryImpl` 不再包一层 `Dispatchers.IO`，识别的 IO 只在 `MotionPhotoDataSource`。
* iOS 垃圾桶预览在列表被系统相册缩短后，仍用夹紧后的下标画邻页。
* `TrashViewModel` 用同一个 `LocateMotionPhotoVideoUseCase` 给当前预览算出 `PlaybackTarget?`。静音跟着这个 ViewModel，退出预览不重置。播放器复用 `core/media`，叠在 `PhotoPager` 当前页上。单击走 `detectPagerGestures` 的 `onSingleTap`（双击超时后）：视频播放中只显隐暂停键和进度行，点中心键才播放或暂停；动态照片不做事。中心键对准照片方框，进度行在 meta 上方、跟中心键一起出现，胶囊在顶栏右侧。

---

## 导航设计

路由：

```text
all_photos
favorites
contact_sheet/{dayKey}
review/{photoId}/{sortOrder}/{filterMode}/{scope}?unseenOnly={unseenOnly}
similar/{groupKey}/{photoId}
trash
```

说明：

* `all_photos` 是首页。相似分组列表画在这一页里，没有自己的顶栏。
* `similar/{groupKey}/{photoId}` 是相似对比页。groupKey 含逗号，跳转前 `Uri.encode`。ViewModel 取自 `all_photos` 的返回栈条目，标记和撤回与列表是同一份。返回不提交。
* `favorites` 是收藏页。
* `contact_sheet/{dayKey}` 是印样表（`dayKey` 传 `"__all__"` 时进入跨天「整理全部」模式，连续排布全部待整理收藏）。dayKey 含空格和逗号，跳转前 `Uri.encode`（`NavRoutes.contactSheetRoute`）。
* `review/{photoId}/{sortOrder}/{filterMode}/{scope}?unseenOnly={unseenOnly}&unfiledOnly={unfiledOnly}` 是清理页。查询参数默认 false，收藏页仍用四个路径参数调用。scope 决定下滑 0 号位语义（AllPhotos 收藏，Favorites 取消收藏），上滑统一为移入垃圾桶。AllPhotos 会话再按 filterMode、unseenOnly 和 unfiledOnly 过滤。
* `random_day?dayKey={dayKey}&placeZh={placeZh}&placeEn={placeEn}` 是「随机一天（暗房抽片）」单宿主双阶段路由（`RandomDayRoute` / `RandomDayViewModel`），内部在 `Cover`（`RandomDayCover` 35mm 底片灯箱）与 `Review`（复用 `ReviewScreen` + `ReviewViewModel.initializeRandomDay`）及 `Empty` 之间切换，避免双层预测性返回手势冲突。可选城市/县区反查由领域层 `OfflinePlaceIndex`（读取随包打包的 `app/src/main/assets/places_v1.bin`，无任何网络请求）与数据层 `OfflinePlaceDataSource` / `ExifLocationDataSource` / `PlaceLookupRepositoryImpl` 提供。
* `trash` 是垃圾桶页。

---

## 权限设计

Android 13 及以上：

```xml
<uses-permission android:name="android.permission.READ_MEDIA_IMAGES" />
<uses-permission android:name="android.permission.READ_MEDIA_VIDEO" />
<uses-permission android:name="android.permission.ACCESS_MEDIA_LOCATION" />
```

图片和视频在同一次请求里申请（系统只弹一次「照片和视频」）。Android 10+ 同时请求可选的 `ACCESS_MEDIA_LOCATION`（与常规媒体权限合并发起），用于「随机一天」在本地读取 EXIF/ISO-6709 经纬度查内置地名表；用户拒绝定位权限时静默省略地名，不阻塞功能、不二次弹框，且清单**绝不声明 `INTERNET`**。若用户从系统设置补开权限后切回 App，会在恢复前台时自动重检并刷新状态。「完整访问」= 图片和视频都已授权，否则跳过失效清理。

Android 12 及以下：

```xml
<uses-permission android:name="android.permission.READ_EXTERNAL_STORAGE" />
```

Android 8–10 永久删除（maxSdkVersion 29，配合 `requestLegacyExternalStorage`）：

```xml
<uses-permission android:name="android.permission.WRITE_EXTERNAL_STORAGE" android:maxSdkVersion="29" />
```

清空垃圾桶时 `MediaStoreTrashDataSource` 若缺这项权限，返回 `Failure(WritePermissionRequired)`；`TrashViewModel` 发出 `RequestWritePermission`，同意后重试一次，拒绝则提示错误。Android 11+ 走 `createDeleteRequest`。targetSdk 36 下 `createDeleteRequest`、`createWriteRequest`、`createFavoriteRequest` 每次最多 2000 个 URI，多出来的下一次系统确认再交，不能丢掉。用户拒绝当前这批删除后，后面的不再请求，已经删掉的前批保留，未确认的仍在垃圾桶；释放空间只累计刷新后确实消失的照片。直接 `ContentResolver.delete`（Android 8–10）没有这道 2000 上限。

Android 13 及以上，压缩确认后若还没允许也还没拒绝过，清理页弹出系统 `POST_NOTIFICATIONS` 询问。允许或拒绝都开始压缩。允许后进度通知走 `NotificationManager.notify`；拒绝后不再 `notify`，前台服务仍 `startForeground`，页内百分比和取消还在，离开清理页后通知栏没有这条。已经允许或已经拒绝不再问。12 及以下没有这项运行时权限。

权限状态必须在首页处理。

无权限时：

* 不查询照片。
* 显示权限引导。
* 用户授权后刷新照片列表。

---

## 删除设计

产品层删除含义：

```text
移动到 App 内垃圾桶（软删除，DataStore 记录）
永久删除（清空垃圾桶时才真正删除文件）
```

代码层必须使用：

```text
movePhotoToTrash（写入 DataStore，返回 Success，不触发系统授权）
restorePhotoFromTrash（从 DataStore 移除记录，返回 Success，不触发系统授权）
restorePhotosFromTrash（批量恢复，通过 MediaStore 恢复，可能返回 NeedSystemApproval）
deletePhotosPermanently（永久删除，通过 MediaStore 删除，可能返回 NeedSystemApproval）
```

App 内垃圾桶概念：

```text
moveToTrash 和 restoreFromTrash 操作的是 App 自己维护的 DataStore 软删除记录，不直接操作 MediaStore。
照片文件不会被真正删除，只是从 App 首页/清理流中隐藏。
只有"清空垃圾桶"（restorePhotosFromTrash / deletePhotosPermanently）才真正发起 MediaStore 操作。
```

垃圾桶页操作：

* 从垃圾桶恢复：调用 `restorePhotosFromTrash`（从 App 内垃圾桶移除记录）。
* 永久删除：调用 `deletePhotosPermanently`，需用户确认，通过 MediaStore 真正删除文件。

禁止：

```text
deletePhoto
removeForever
```

除非未来明确支持永久删除。

---

## 首页排序/过滤/分组设计

首页照片加载后，通过以下 UseCase 链完成排序、过滤和分组：

```text
Compose
  ↓ 事件回调（范围、排序方式、只看没看过、视图）
ViewModel
  ↓
SortPhotosUseCase      排序后的照片列表
  ↓
FilterPhotosUseCase    过滤后的照片列表
  ↓
BuildPhotoSectionsUseCase  年份分隔 + 按天 / 按月 / 平铺
  ↓
ViewModel 更新 UiState
  ↓
Compose
```

说明：

* `SortPhotosUseCase`：按日期、大小等维度排序照片列表。
* `FilterPhotosUseCase`：先按范围过滤，再按 unseenOnly 去掉已看过的。suspend 版本读 seenIds；纯函数版本由调用方传入 seenIds。
* `BuildPhotoSectionsUseCase`：按 `layout`（按天、按月或不分组平铺）生成分组。`dayPool` 是统计每组总数 / 未看数的照片池（照片页传当前范围、未叠「只看没看过」的照片）。`capVisible` 决定按天时是否只露前 8 张：照片页「全部」传 false，收藏和那年今天用默认值。

---

## 系统媒体授权请求设计

`SystemMediaActionRequest` 用于将需要系统媒体授权的操作传递到 UI 层。

结构：

```text
SystemMediaActionRequest(
    photos: List<PhotoItem>,          // 这一批，最多 2000
    actionType: DeletePermanently / MoveToAlbum / SystemFavorite / MoveToTrash,
    requestToken: String,
    intentSender: IntentSender,
    remaining: List<PhotoItem> = emptyList()  // 这一批之后还没交给系统的
)
```

说明：

* `photos` 是这一次系统确认的照片。`remaining` 是还没交出去的，不能丢掉，也不能在用户拒绝本批时记成已经完成。
* 系统媒体授权用于永久删除（DeletePermanently）和印样表：装袋前的写授权（MoveToAlbum，createWriteRequest）、装袋后顺带的系统收藏（SystemFavorite，createFavoriteRequest），都只在 Android 11+。收藏和取消收藏使用 App DataStore，不触发系统授权。`MoveToTrash` 不触发 `NeedSystemApproval`。从垃圾桶恢复只写 DataStore，没有对应的系统授权类型。
* 永久删除：每批系统确认后就已经删掉。拒绝则停止后续，前批保留，只把刷新后不在的 id 计入释放空间。
* 写授权只是拿权限。需要多批时依次确认，全部同意后才执行本次整批移动；任一批拒绝则整次取消，不移动文件，圈选保留。
* 系统收藏在装袋完成之后按批确认。拒绝只停止后续系统收藏，不撤销已经完成的移动或前批系统收藏。
* ViewModel 将请求包装为一次性 UI effect，Compose 启动系统授权页。
* 授权结果返回后 ViewModel 继续处理对应操作。

---

## 印样表装袋设计

装袋 = 真的移动照片文件到另一个相册文件夹，同一 MediaStore 行，_ID 不变，所以收藏 / 看过 / 垃圾桶记录不受影响。iOS 不移动文件：底片袋是系统用户相册，`AlbumLibrary` 用 PhotoKit 把 `PHAsset` 加进 `PHAssetCollection`，同时移出 App 内收藏。

```text
Android 11+（30+）：createWriteRequest 按最多 2000 张依次确认（只含还没写授权的 uri）；全部同意后才 update RELATIVE_PATH → 读回确认。任一批拒绝则整次取消，不移动文件
Android 10（29）：清单 requestLegacyExternalStorage + WRITE_EXTERNAL_STORAGE(maxSdk 29) → update RELATIVE_PATH，不逐张确认
Android 8–9（26–28）：WRITE_EXTERNAL_STORAGE → File.renameTo → update DATA + DISPLAY_NAME；失败把文件改回原处
```

* 写授权在本次进程里保留：撤回、同一批照片再次装袋都不再弹。
* 已经在目标文件夹的照片不移动、不申请授权。
* 同名文件不覆盖：10+ 由媒体库另起「名字 (1).jpg」，8–9 用 `freeFileName` 同样起名。
* 撤回移回原文件夹。原文件夹在 Android 10 上不允许放图片时（例如不在标准目录下）移回会失败：提示「没能移回原处」，文件留在新文件夹，不丢。
* 移出收藏和写装袋记录在同一次 DataStore edit 里完成，只记移动成功的。

---

## 收藏设计

产品层收藏含义：

```text
写入 App 内 DataStore 收藏状态，不触发系统授权
```

实现要求：

* 收藏/取消收藏使用 `AppFavoriteStateDataSource` 管理，仅写入 DataStore，直接返回 Success，不触发系统授权。
* 照片页隐藏已收藏照片（`observeAllPhotos` 排除 App 收藏中的照片）。
* 收藏页专门展示已收藏照片（`observeFavoritedPhotos`）。
* 首次启动时将系统 `IS_FAVORITE` 一次性迁移到 `AppFavoriteStore`（含当时在系统垃圾桶里的收藏），后续不再读取系统收藏状态。
* 移入垃圾桶时快照当前收藏状态（`wasFavorited`、`favoritedAt`），恢复时自动还原。
* `PhotoItem.isFavorite` 来源改为 `AppFavoriteStore`，不再来自 MediaStore IS_FAVORITE。
* Favorites scope 的清理页下滑落在 0 号位 = 取消收藏（移除 AppFavoriteStore 条目）。
* AllPhotos scope 的清理页下滑落在 0 号位 = 收藏（写入 AppFavoriteStore 条目）。
* 两种 scope 的上滑都是移入 App 内垃圾桶。

---

## 清理页手势设计

清理页手势由 UI 层（`ReviewStageState`）管理即时动画状态，由 ViewModel 管理会话序列和业务动作。手势语义由 `ReviewScope` 决定。

```text
Compose（ReviewStage + detectReviewGestures）
  ↓ 左右翻页落定：onPageSettled(key)
  ↓ 上下滑过阈值：onSwipeUp / onSwipeDown，同步返回下一页 key
ReviewViewModel
  ↓ 写入排进 ReviewOperationQueue
Favorite / RemoveFavorite / MoveToTrash / Undo UseCase（由 scope 决定）
```

规则：

* 左右翻页只改会话里的当前页，不访问 Repository。
* 上下滑在调用的瞬间更新会话（照片移出序列、记账、切到下一页），写入按入队顺序在后台落盘；没有全局处理锁，UI 不等结果，立刻可以接着滑。
* AllPhotos scope：向上 = 收藏，向下 = 移入垃圾桶。
* Favorites scope：向上 = 取消收藏，向下 = 移入垃圾桶。
* 方向判定、跟手偏移、回弹、飞出动画属于 Compose 的即时状态，阈值和阻尼的纯计算在 `ReviewGestureMath`。
* 放大超过 1.01 倍时单指改为平移，不翻页，也不触发上下滑动作。
* 写入失败时照片按会话顺序插回原位并提示，只认这次操作的单调序号（见 `docs/interaction.md`「操作失败处理」）。

---

## iOS 额度与买断分层

仅 iOS 端存在，与 Android 解耦：

*   `Domain/CleanupQuotaRules.swift`：纯 `Foundation` 规则，不引入 UI / StoreKit / Security，直接编入 `CleanPhotosTests` 跑单元测试。
*   `Data/QuotaKeychainStore.swift`：封装 Security Keychain 读写（仅在本机保留，卸载重装不重置）。
*   `Data/EntitlementStore.swift`：`@MainActor ObservableObject`，协调 StoreKit 2 商品查询、购买、`AppStore.sync()` 恢复与 `Transaction.updates` 监听，以及额度扣减/退还与当前弹窗宿主 scope。
*   `Features/Unlock/`（`UnlockCopy.swift`、`UnlockSheetView.swift`）：暗房底部弹窗与全局 `darkroomUnlockOverlay(scope:)` 修饰器，分别挂载在 `MainTabView`（`.main`）、清理页 cover（`.review`）、随机一天 cover（`.randomDay`）与相似对比 cover（`.similarCompare`），由 `CleanPhotosApp` 统一注入 `EntitlementStore` 与共享的 `FreedBytesStore`。
*   `RootView` 在启动和回到前台（`.active`）时衔接 `library.onQuotaRefund`、`SimilarSession.shared.entitlement` 并同步 StoreKit 交易状态。
