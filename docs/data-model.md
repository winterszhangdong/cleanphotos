# 数据模型

视觉规格见 `docs/ui-design.md`；本文件只描述数据。2026-10-11 暗房重构引入的数据需求见文末「暗房重构新增」。

## PhotoItem

照片基础模型。

```kotlin
data class PhotoItem(
    val id: Long,
    val uri: Uri,
    val displayName: String?,
    val dateTaken: Long?,
    val dateGroup: String,
    val size: Long?,
    val width: Int?,
    val height: Int?,
    val isFavorite: Boolean = false,
    val isTrashed: Boolean = false,
    val mediaType: MediaType = MediaType.Image,
    val durationMs: Long? = null,
    val relativePath: String? = null,
    val bucketName: String? = null,
)
```

字段说明：

```text
id：MediaStore Files 表 _ID。图片和视频共用这一列，两张表不会撞号；收藏 / 看过 / 垃圾桶记录继续按 id 存
uri：图片用 Images.Media.EXTERNAL_CONTENT_URI + id；视频用 Video.Media.EXTERNAL_CONTENT_URI + id
displayName：文件名
dateTaken：有效拍摄时间（DATE_TAKEN，为空则 DATE_ADDED × 1000）
dateGroup：日期分组文本
size：文件大小（字节），来自 SIZE；≤0 时为 null。用于垃圾桶「可释放」、单张大小、小结卡「释放」、「全部看过了」的待释放
width：宽度（已按 ORIENTATION 校正：旋转 90° / 270° 时与 HEIGHT 对调，即显示时的宽）。视频只在该列存在时对调（Android 10+）
height：高度（同上，显示时的高）
isFavorite：是否已被系统相册标记为收藏。Android 11 / API 30 及以上应来自 MediaStore 的 IS_FAVORITE；低版本不支持系统收藏时不能用本地值伪装为系统收藏成功
isTrashed：是否在 App 内垃圾桶中。由 AppTrashEntry 记录计算而来，不来自 MediaStore IS_TRASHED
mediaType：Image 或 Video。视频和照片走同一套列表、清理、收藏、垃圾桶、看过
durationMs：视频时长（毫秒，MediaStore DURATION）；图片为 null。界面格式为 m:ss，满 1 小时为 h:mm:ss
relativePath：相对外部存储根目录的文件夹，与 RELATIVE_PATH 相同格式、以 / 结尾，例如 Pictures/Screenshots/。Android 10+ 直接读 RELATIVE_PATH；Android 8–9 由 DATA 相对外部存储根目录推出。推不出时为 null
bucketName：所在文件夹名（BUCKET_DISPLAY_NAME）
```

`PhotoItem` 没有动态照片字段。识别结果不进整库查询，只在播放时按需计算。相似对比页停在当前张时再读一次，用来显示「动态」；换张先清掉上一张的结果，读失败当成不是动态照片。

`PhotoItem` 也不加编码、HDR、帧率或旋转字段。压缩开始时才用提取器读轨道。

## 压缩计划与队列

`CompressVideoPlan` 是不依赖 Android 的纯函数。两档预设 `CompressPreset`：`Clear`（高清压缩：短边 ≤ 1080、长边 ≤ 1920、帧率上限 60、后缀 `_1080p`）与 `Compact`（极致压缩：短边 ≤ 720、长边 ≤ 1280、帧率上限 30、后缀 `_720p`）。安卓的 `HdrFormat` 区分 SDR、HLG、PQ、杜比视界 8.4 和未支持的 HDR。SDR 优先 HEVC，可回退 H.264。杜比视界 8.4 优先同格式，其次 10-bit HEVC HLG。HLG 和 PQ 保留原传递函数。无法保留 HDR 时返回 `HdrNotPreserved`。

输入是已套用旋转前的宽高、旋转角度（90/270 先对调宽高）、播放帧率（未知或非正数按 30）、文件大小、时长、源 HDR 格式、预设、硬件能力（`supportsHevcEncode` / `supportedHdrFormats`）。

画面在旋转之后等比缩小，不放大，宽高向下取偶数且至少为 2。输出帧率是 `min(播放帧率, 预设帧率上限)`。基准码率（30fps）：`Clear` HEVC 4.8 Mbps（H.264 退回 7.5 Mbps）、`Compact` HEVC 2.2 Mbps（H.264 退回 3.5 Mbps）；按像素比和 `sqrt(输出帧率 / 30)` 缩放，HDR 码率乘 1.15；若再加上 160kbps 音频会超过原文件总码率的 80%，视频码率封顶降到 `max(500kbps, 原总码率 × 0.65 − 160kbps)`。若原视频已在目标框内且按预估字节空不出至少 15% 空间，返回 `AlreadySmall`。安卓在入库前核验 HDR 成品的格式、色彩和传递函数，并检查杜比视界成品带有动态元数据。

两条硬验收底线（任一不通过即作废删除半成品，原片不动）：

- 时长：`abs(outputMs - originalMs) <= max(500ms, originalMs * 3%)`；
- 省空间：`sizeAcceptable(originalBytes, outputBytes)` 要求 `outputBytes <= originalBytes * 85%`（至少空出 15%），否则返回 `CompressFailure.NotWorthwhile`。

开始前剩余空间须不少于估算成品字节再加 `HEADROOM_BYTES = 64 MB`。`previewSummary(...)` 供确认托盘实时计算两档预估字节与省出比例。显示名在最后一个扩展名前加 `_1080p` 或 `_720p`，容器永远是 `.mp4`。

全局串行队列状态（`VideoCompressQueueState` / iOS `VideoCompressQueue`）：维护队列条目（`Pending` / `Running(percent)` / `Succeeded(created, originalBytes, outputBytes)` / `Failed` / `Cancelled`）、单条无感采纳事件、整批完成横幅（`succeededCount`、`totalOriginalBytes`、`totalOutputBytes`、`sampleId/uri`）与错误短句。iOS 在队列中按需识别轨道 `isHDR` 与 HLG/PQ 传递函数，写入时携带原始 `creationDate`、`location` 与所属用户自定义相册标识符集合。

RAW 也不单列字段。界面用 `displayName` 的扩展名判断（`RawFile.isRawFileName`：dng、cr2、cr3、nef、nrw、arw、srf、sr2、orf、raf、pef、rw2、srw、gpr），不读 MIME。只显示「RAW」。

清理页加载同样不单列字段。`glanceKind`：JPEG / HEIC，以及长边不超过 4096 的 PNG，一倍按屏幕解原图；不知道边长或更长的 PNG 一倍用系统缩略图；RAW 一倍读文件内预览。`isHeavyStill` 只包括 RAW 和这种大 PNG，放大当前张一定另解清楚图；其余图片由 `zoomAddsDetail` 判断（原图至少是一倍那张的 1.2 倍，`SHARP_MIN_GAIN`；视频不另解）。RAW 预览比屏幕小，或大 PNG 停在当前张，会先解到屏幕大小。`sharpStillSize` 把屏幕边长乘 3，按 Fit 解，所以清楚图就是放大 3 倍时照片的屏幕像素。iOS 对应 `ZoomDecode.target`。

***

## MotionPhotoVideo

内嵌视频在原文件里的字节范围。识别不到就是没有这个值，不另造一种「未知」状态。

```kotlin
data class MotionPhotoVideo(
    val offset: Long,
    val length: Long,
)
```

```text
offset：内嵌 MP4 的起点，该处起 4 字节之后必须是 ftyp
length：从 offset 走到最后一个完整合法 box 的结尾。vivo 的 uuid 尾盒、OPPO 的 jxrs 尾标不计入
```

## PlaybackTarget

当前页要播什么。只存在于清理页和垃圾桶预览的 UiState，不持久化。

```kotlin
sealed interface PlaybackTarget {
    val uri: Uri
    data class Video(override val uri: Uri) : PlaybackTarget
    data class MotionPhoto(override val uri: Uri, val video: MotionPhotoVideo) : PlaybackTarget
}
```

```text
Video：MediaStore 视频，播整个 uri
MotionPhoto：图片文件里的一段 MP4，按 offset / length 截取
普通图片：UiState.playback 为 null
playbackMuted：这次进入该页的静音，默认 true。不进 DataStore，不进 SavedStateHandle
```

## 自动播放

```text
视频和动态照片同一条：系统动画开着就自动播一次，关着就不自动播。都不循环。
系统关闭动画只关掉自动播放。
视频播完由播放器 seekTo(0) 并暂停，不靠循环策略。
iOS 仍用 PlaybackRules.policy 表达这条，两种 kind 的结果相同。
```

## 动态照片识别

`MotionPhotoLocator` 对随机读接口做纯解析。JPEG 在 SOS 之前读段（上限约 512KB，Latin-1），同时认属性 `ns:Key="v"` 和元素 `<ns:Key>v</ns:Key>`。顺序：

```text
1. Google Motion Photo v1：Camera:MotionPhoto="1" 或 GCamera:MotionPhoto="1"。每一份 Container:Directory 单独算：Semantic=MotionPhoto 的 Length，加上该项之后、这份目录里其余项的 Length，起点 = 文件大小 − 这个和。Item:Padding 不参与。同一份 XMP 同时出现在 Exif 0x02BC 和 APP1 时不把两份 Length 加在一起。校验通过的第一份就用。带 Semantic 的 Item / li 才是目录项。Semantic 和 Length 只看该元素，属性和子元素谁先谁后都行；该项没有 Length 时这份目录失败，不能借用相邻项的 Length。没有这种目录项时（vivo 把属性写在 Description 上；dc:subject 里无关的 rdf:li 不算目录项）每个 Length 只就近配一次。
2. 旧 MicroVideo：GCamera:MicroVideo="1" + GCamera:MicroVideoOffset。起点 = 文件大小 − offset。
3. OPPO / 一加 / realme：命名空间 ns.oplus.com/photo/1.0/camera/ 或 ns.oppo.com/photo/1.0/camera/，OpCamera:OLivePhotoVersion + OpCamera:VideoLength。起点 = 文件大小 − VideoLength。校验失败再扫。
4. 尾标。三星 SEF：末 8 字节是 u32LE(backOffset) + SEFT，SEFH 在 size − 8 − backOffset，type 0x0A30 的记录前 64 字节里找 `ftyp`，起点 = 命中处 − 4（有 mpv2 / mpv3 头时 ftyp 在头后面，同样命中）。荣耀 / 华为：末 20 字节 ASCII LIVE_<n>（右侧填充），先试起点 size − 20 − n；校验不过（华为样本视频与尾标之间多一段 20 字节记录，起点会晚 20 字节）就从该点前 64 字节起往后扫 ftyp。
5. 兜底扫描只在两种情况做：XMP 里有 OPPO 标记但校验失败，或 Exif Make 去掉空白再转大写后恰好是 HUAWEI 或 HONOR。从 JPEG EOI（FF D9）之后找 ftyp。
HEIC：走顶层 box，找到 mpvd，视频是该 box 的载荷。品牌含 heic / heix / hevc / hevx / mif1 / msf1 / heim / heis / avif / avis。
```

统一校验：`offset + 8 ≤ size`，`[offset+4, offset+8)` 为 `ftyp`。从 offset 按 MP4 顶层 box 走（32 位 size；size 为 1 时用 64 位 largesize；size 为 0 表示直到文件尾）。必须看到一个完整的 `moov`。类型不是 4 个可打印 ASCII，或 box 自身越出文件，就停在这个 box 之前。`moov` 从未完整落在文件内则返回 null。最后一段完整 box 的结尾是真实 length。

***

## AppTrashEntry

App 内垃圾桶条目。

```kotlin
data class AppTrashEntry(
    val photoId: Long,
    val movedToTrashAt: Long,
    val wasFavorited: Boolean = false,
    val favoritedAt: Long? = null
)
```

字段说明：

```text
photoId：照片在 MediaStore 中的 ID
movedToTrashAt：移入 App 内垃圾桶的时间戳（毫秒）
wasFavorited：移入垃圾桶时该照片是否在 App 内收藏中
favoritedAt：原收藏时间戳，未收藏时为 null
```

规则：

```text
App 内垃圾桶是 App 自己维护的软删除记录，与系统 MediaStore 垃圾桶不同
照片文件不会被删除，只是从 App 首页/清理流中隐藏
只有清空垃圾桶时才真正发起系统永久删除
wasFavorited 和 favoritedAt 用于恢复时还原收藏快照
```

***

## PhotoDaySection

照片页 / 收藏页的一组。代码是 `PhotoDaySection`（早先文档里的 PhotoDateGroup）。收藏页仍按天、每天最多 8 张。

```kotlin
enum class ScopeLayout { Day, Month, Flat }
enum class SectionHeader { Day, Month, None }

data class PhotoDaySection(
    val dayKey: String,
    val date: LocalDate?,
    val yearHeader: Int?,
    val photos: List<PhotoItem>,
    val totalCount: Int,
    val unseenCount: Int,
    val header: SectionHeader = SectionHeader.Day,
    val selectableIds: List<Long> = photos.map { it.id },
    val overflow: List<PhotoItem> = emptyList(),
)
```

字段说明：

```text
dayKey：按天是 PhotoItem.dateGroup；按月是 yyyy-MM（未知日期仍是 "Unknown date"）；平铺固定 "flat"
date：按天是这一天；按月是该月 1 日；未知日期和平铺为 null
yearHeader：这一组上方要画的年份，与上一组同年时为 null。平铺为 null
photos：默认露出的缩略图。按天最多 8 张；照片页「全部」不截断；按月和平铺不截断
overflow：按天、当前过滤后从第 9 张起的照片，顺序接在 photos 后面。不截断、按月、平铺为空。收藏页有这个字段，网格不画。照片页「全部」为空
totalCount：统计池里这一组的张数（照片页是当前范围、未叠「只看没看过」）
unseenCount：统计池里还没看过的张数。seenCount = totalCount - unseenCount
header：Day / Month / None。平铺不画标题
selectableIds：这一组可以选中的全部 id（当前范围叠上「只看没看过」之后，含没露出的），按显示顺序
```

规则：

```text
全部：ScopeLayout.Day，不截断，overflow 为空。视图（日期分组 / 沉浸）只决定怎么画，不重算分组。沉浸仍靠这些分组知道每一天从哪张开始
那年今天：ScopeLayout.Day，每天默认露出 8 张，其余在 overflow。照片页同时只展开一天；收藏页不展开
截图、聊天：ScopeLayout.Month，不截断，overflow 为空。月份标题中文大号数字加「月」，英文用月份短名
大文件：ScopeLayout.Flat，一整列，不画年份和标题，overflow 为空
「全选」用 selectableIds，不是 photos。拖选用当时画在网格上的格子（那年今天展开后含 overflow；全部本来就全在格子上）
「还有 N 张」的 N 是 overflow 的张数，不是 totalCount 减 8
```

***

## PhotoSortOrder

首页照片排序方式。

```kotlin
enum class PhotoSortOrder {
    NewestFirst,
    OldestFirst,
    LargestFirst
}
```

说明：

```text
NewestFirst：最新照片排在前面（默认）。菜单里可选
OldestFirst：最早的照片排在前面。菜单文案是「最早优先」
LargestFirst：文件从大到小。不出现在菜单里，只在大文件范围和从那里进入的清理会话使用。size 相同按 dateTaken 新到旧。size 为 null 直接出错（这个范围不会放进这种照片）
```

***

## PhotoFilterMode

首页照片过滤模式。

```kotlin
enum class PhotoFilterMode {
    AllPhotos,
    Screenshots,
    LargeFiles,
    ChatApps,
    OnThisDay
}
```

说明：

```text
AllPhotos：展示全部照片（默认）。相似范围在界面上单独存在，映射到这个模式，不进清理页
Screenshots / LargeFiles / ChatApps：规则见 SmartFilterRules
OnThisDay：规则见 OnThisDayRules
「只看没看过」不是这个枚举里的一项，是单独的布尔 unseenOnly：先按范围筛，再去掉 seenIds 里的照片。不持久化。相似范围忽略它
```

判定入口是 `domain/model/PhotoFilterRules.matches(photo, mode, today)`：AllPhotos 一律命中，其余分给下面两个纯函数。`FilterPhotosUseCase` 只调这个入口。

`SmartFilterRules`（大小写不敏感）：

```text
截图：relativePath 或 bucketName 含 "screenshot"、"截屏"、"截图"；字段为 null 不命中
大文件：size ≥ 10 * 1024 * 1024 字节，图片和视频同一阈值；size 为 null 不算
聊天软件存图：relativePath 含 "weixin"、"whatsapp"、"telegram"，或以 "Pictures/QQ/" 开头。iOS 没有 relativePath，`ScopeRules.chatNeedles` 为 weixin / wechat / 微信 / whatsapp / telegram / qq，只匹配用户相册标题，不扫描单张文件名
```

「那年今天」在 `domain/model/OnThisDayRules.kt`（纯函数，今天和时区由调用方传入；生产路径用 `LocalDate.now()` 和 `ZoneId.systemDefault()`）：

```text
dateTaken（毫秒）≤ 0 或没有：不命中
按系统时区换成当地日期：月、日都等于今天，且年份早于今年 → 命中
2 月 29 日的照片只在今天也是 2 月 29 日时命中
图片和视频都算
今天只在照片列表或看过状态变化时重算，跨过午夜不会自动刷新
```

***

## TrashScreenMode

垃圾桶页屏幕模式。

```kotlin
enum class TrashScreenMode {
    Grid,
    Selection,
    Preview
}
```

说明：

```text
Grid：网格浏览模式，展示所有垃圾桶照片缩略图
Selection：多选模式，用户可选中多张照片批量操作
Preview：预览模式，查看单张照片大图
```

***

## AppFavoriteEntry

App 内收藏条目。

```kotlin
data class AppFavoriteEntry(
    val photoId: Long,
    val favoritedAt: Long
)
```

字段说明：

```text
photoId：照片在 MediaStore 中的 ID
favoritedAt：收藏时间戳（毫秒）
```

规则：

```text
与系统 MediaStore IS_FAVORITE 不同，这是 App 自己维护的收藏登记
收藏/取消收藏不再触发系统授权，仅写入本地 DataStore
照片页隐藏已收藏照片，收藏页专门展示已收藏照片
```

***

## ReviewScope

清理会话来源枚举，区分清理页的入口来源，决定候选队列和手势语义。

```kotlin
enum class ReviewScope {
    AllPhotos,
    Favorites
}
```

说明：

```text
AllPhotos：从全部照片页进入，上滑 = 移入垃圾桶，下滑 = 收入底片袋（0 号位「收藏」，横移切相册）
Favorites：从收藏页进入，上滑 = 移入垃圾桶，下滑 = 收入底片袋（0 号位「取消收藏」，横移切相册）
```

***

## PhotoActionType

照片操作类型。

```kotlin
enum class PhotoActionType {
    Favorite,
    Unfavorite,
    FileToAlbum,
    MoveToTrash
}
```

说明：

```text
Favorite：收藏照片（AllPhotos scope 下滑 0 号位）
Unfavorite：取消收藏（Favorites scope 下滑 0 号位）
FileToAlbum：归入相册（下滑横移或记忆默认相册；iOS PhotoKit 即时写入，Android 写入 AppPendingFilingEntry 暂存队列）
MoveToTrash：移动到垃圾桶（上滑）
```

## AppPendingFilingEntry（仅 Android）

Android 清理页一笔流归档的暂存记录（DataStore `app_pending_filing`），避免单张反复弹系统写授权：

```kotlin
data class AppPendingFilingEntry(
    val photoId: Long,
    val targetRelativePath: String,
    val targetAlbumName: String,
    val queuedAt: Long,
    val wasFavorited: Boolean = false,
    val favoritedAt: Long? = null,
)
```

规则：

```text
下滑落袋立即写入 DataStore（0 弹窗）并记为已看过；照片保留在全部照片页（收藏进入则从收藏页移出）。
2.5 秒撤回时直接从暂存队列移除（若原为收藏则还原收藏快照）。
用户在首页点「放弃」时（AlbumRepository.discardPendingFilings）在同一次 DataStore 写入里清空整个队列，wasFavorited 的条目按 favoritedAt 写回收藏；不移动文件、不写 AppFilingLog。写入进行中不能放弃。
用户在首页点「写入」时按目标相册分组、合并走 MoveToAlbum（每批 ≤2000）一次系统写授权后批量移动，成功移出暂存队列并记入 AppFilingLog。
```

## 清理页底片袋智能排序与「未归档」判定

- 清理页下滑托盘顺序：`0 号位（收藏 / 取消收藏）` → `刚用过（本次会话或最近装袋记录）` → `同一天已有（当前照片所在日期在 FilingLog 或图库中归入过的相册）` → `常用（张数/装袋频次）` → `更多`。最多展示 3 只相册袋 + 1 张「更多」卡片。
- `unfiledOnly`（与 `unseenOnly` 同为不持久化的布尔过滤，在 `⋯` 菜单中切换）：
  - iOS：不属于任何用户自定义 `PHAssetCollection` 的资产视为未归档。
  - Android：位于系统默认归集目录（`DCIM/Camera/`、截图目录、`Download/`、聊天软件存图目录，或 `relativePath` 为空）且不在 `AppPendingFilingEntry` 队列中的照片视为未归档。

***

## PhotoOperationResult

照片业务操作结果。

收藏、取消收藏、移动到 App 内垃圾桶、从 App 内垃圾桶恢复、永久删除的结果封装。其中只有收藏、取消收藏和永久删除可能因系统媒体权限而需要额外授权；移动到 App 内垃圾桶和从 App 内垃圾桶恢复仅写 DataStore，直接返回 Success。

```kotlin
sealed interface PhotoOperationResult {
    data object Success : PhotoOperationResult
    data class NeedSystemApproval(
        val request: SystemMediaActionRequest
    ) : PhotoOperationResult
    data class Failure(
        val reason: PhotoOperationFailureReason
    ) : PhotoOperationResult
}
```

字段说明：

```text
Success：系统操作已经完成，可以更新清理队列
NeedSystemApproval：系统要求用户授权媒体修改，页面需要启动系统授权流程
Failure：操作失败，不能切换照片
```

### SystemMediaActionRequest

```kotlin
enum class SystemMediaActionType {
    MoveToTrash,
    DeletePermanently,
    MoveToAlbum,
    SystemFavorite,
}
```

说明：

```text
DeletePermanently：永久删除。Android 11+ 每批最多 2000 张，确认后系统已经删掉；拒绝则停止后续，前批保留
MoveToAlbum：装袋前的写授权。每批最多 2000 张。写授权只是拿权限，全部批次同意后才移动原来那一整批；任一批拒绝则整次取消，不移动文件
SystemFavorite：装袋后的系统收藏。每批最多 2000 张。拒绝只停止后续，不撤销已经完成的移动或前批系统收藏
MoveToTrash：App 内垃圾桶只写 DataStore，不触发 NeedSystemApproval。从垃圾桶恢复同样只写 DataStore，没有单独的系统授权类型
```

```kotlin
data class SystemMediaActionRequest(
    val photos: List<PhotoItem>,
    val actionType: SystemMediaActionType,
    val requestToken: String,
    val intentSender: IntentSender,
    val remaining: List<PhotoItem> = emptyList(),
)
```

字段说明：

```text
photos：这一次交给系统确认的照片，最多 2000 张
actionType：本次系统媒体操作类型
requestToken：ViewModel 用于关联系统授权回调和待继续操作的标识
intentSender：data 层通过 MediaStore 创建的系统授权入口，ViewModel 只转发给 UI 层启动
remaining：这一批之后还没交给系统的照片。用户拒绝本批时不再请求，也不能记成已经删除、装袋或系统收藏
```

实现说明：

```text
data 层负责通过 MediaStore 生成 PendingIntent 或 IntentSender
ViewModel 将 IntentSender 包装成一次性 ReviewEffect
Compose 只负责启动 ViewModel 暴露的一次性系统授权事件，不直接访问 MediaStore
```

### PhotoOperationFailureReason

```kotlin
enum class PhotoOperationFailureReason {
    SystemFavoriteUnsupported,
    PermissionDenied,
    UserCancelled,
    MediaStoreFailed,
    WritePermissionRequired
}
```

说明：

```text
SystemFavoriteUnsupported：当前系统版本或媒体提供方不支持系统收藏
PermissionDenied：没有足够权限
UserCancelled：用户取消系统授权
MediaStoreFailed：MediaStore 操作失败
WritePermissionRequired：Android 8–10 永久删除缺少 WRITE_EXTERNAL_STORAGE，由界面申请后重试
```

***

## PhotoAction

照片操作记录，用于撤回。

```kotlin
data class PhotoAction(
    val photo: PhotoItem,
    val actionType: PhotoActionType,
    val previousIndex: Int,
    val timestamp: Long
)
```

字段说明：

```text
photo：被操作的照片
actionType：操作类型
previousIndex：操作前照片在清理队列中的位置
timestamp：操作时间
```

***

## ReviewSession

清理会话模型。

```kotlin
data class ReviewSession(
    val photos: List<PhotoItem>,
    val currentIndex: Int,
    val totalCount: Int,
    val lastAction: PhotoAction?
)
```

字段说明：

```text
photos：当前待清理照片队列
currentIndex：当前照片索引
totalCount：清理会话总照片数
lastAction：最近一次操作，用于撤回
```

***

## 页面状态模型

### AllPhotosUiState

```kotlin
data class AllPhotosUiState(
    val totalCount: Int = 0,
    val sections: List<PhotoDaySection> = emptyList(),
    val visibleCount: Int = 0,
    val seenIds: Set<Long> = emptySet(),
    val isLoading: Boolean = false,
    val hasPermission: Boolean = false,
    val errorMessage: String? = null,
    val sortOrder: PhotoSortOrder = PhotoSortOrder.NewestFirst,
    val scope: LibraryScope = LibraryScope.All,
    val unseenOnly: Boolean = false,
    val scopeCount: Int = 0,
    val visibleBytes: Long = 0L,
    val onThisDayCount: Int = 0,
    val pages: Map<LibraryScope, ScopePage> = emptyMap()
)
```

说明：

```text
totalCount：全部照片数量
sections：当前范围的分组（PhotoDaySection）。按天、按月或平铺，见 PhotoDaySection
reviewSortOrder：进清理页用的排序。大文件固定 LargestFirst，其它范围等于 sortOrder
content：中间区域画什么（Loading / Error / Similar / AllSeen / ScopeEmpty / ScopeSeen / LibraryEmpty / Grid）。界面只按这个值分支
scopeCount：当前范围、还没叠「只看没看过」的张数
visibleCount：叠上「只看没看过」之后的张数。相似范围不吃开关，等于全部照片张数
visibleBytes：visibleCount 这些照片的 size 之和，null 记 0。顶栏只在大文件 / 截图 / 聊天显示
seenIds：已看过的照片 ID 集合。日期行用它算「已看 / 总数」，不再画缩略图光点
isLoading：是否加载中
hasPermission：是否有相册权限
errorMessage：错误信息
sortOrder：菜单里的排序（最新优先 / 最早优先）。大文件范围不改它，网格另按 LargestFirst 排
scope：停稳的范围。LibraryScope = All / Similar / LargeFiles / Screenshots / ChatApps / OnThisDay。相似映射到 PhotoFilterMode.AllPhotos。多选、gridPhotos、进清理页只用这个范围
unseenOnly：「只看没看过」。不持久化
onThisDayCount：全部照片里命中「那年今天」的张数，不受「看过」影响
showOnThisDay：onThisDayCount > 0，或当前范围已经是 OnThisDay；否则范围刻度不显示「那年今天」
pages：停稳范围和左右相邻范围的 ScopePage（sections / scopeCount / visibleCount / visibleBytes）。相似只在停稳时有，作邻页时不算。其它范围还没算，界面先画骨架。顶栏数字读当前页（过半就换）对应的 ScopePage
```

在 iOS，范围与筛选属于照片页会话状态。清理页侧滑返回时复用入口列表及其滚动状态。顶部刻度的拖动进度在手势过程中以小数页表示，松手后对应最靠近中央的范围。

***

### ReviewUiState

定义在 `feature/review/ReviewUiState.kt`。

```kotlin
data class ReviewUiState(
    val isLoading: Boolean = true,
    val scope: ReviewScope = ReviewScope.AllPhotos,
    val pages: List<ReviewPage> = emptyList(),
    val currentKey: String? = null,
    val progress: Map<String, SessionDayProgress> = emptyMap(),
    val summaries: Map<String, DaySummary> = emptyMap(),
    val showTutorial: Boolean = false,
    val undo: UndoInfo? = null,
    val errorMessage: UiText? = null,
    val loadFailed: Boolean = false,
    val isCompleted: Boolean = false,
    val restoreEpoch: Long = 0,
    val playback: PlaybackTarget? = null,
    val playbackMuted: Boolean = true,
    val compress: ReviewCompressUi = ReviewCompressUi(),
    val randomDay: RandomDayContext? = null,
)

data class UndoInfo(
    val seq: Long,
    val photo: PhotoItem,
    val type: PhotoActionType,
    val title: UiText,
    val subtitle: UiText,
    val version: Long,
    val deadlineUptimeMillis: Long,
    val keepPage: Boolean = false,
)
```

说明：

```text
scope：清理会话来源，决定下滑 0 号位（AllPhotos「收藏」，Favorites「取消收藏」）；两者上滑都是移入垃圾桶
pages：翻页序列，还没移走的照片 + 小结插页，按会话顺序
currentKey：当前页的 key（ReviewPage.keyOf）
progress：当前页及左右相邻页各自作为「当前」时的当天进度，UI 本地先切页时不必等下一帧
summaries：序列里小结插页的内容，按 dayKey
undo：撤回胶囊（清理页位于顶部进度条下方）。version 是这次操作的单调序号，失败回滚只认它；deadlineUptimeMillis 是单调时钟上的 2.5 秒到期时刻；keepPage 为压缩成功后的撤回，只恢复原片，不把页面拉回原片
loadFailed：会话没能建立，提示后返回入口页
isCompleted：照片全部处理完且没有小结，换成会话结束页，撤回条到期后回到入口页
restoreEpoch：失败把照片还回有效页时递增；没变就不是恢复，不能拿旧 key 把刚滑走的末张拉回来
playback：当前页可播放的视频或动态照片，静态图为 null
playbackMuted：这次进入清理页的静音，默认静音，不写 DataStore
compress：当前队列中是否有压缩任务及当前页视频是否正在压缩（不再保存单页独立进度，进度更新不重建会话序列）
randomDay：「随机一天」单日清理上下文，普通会话为 null
```

***

### ReviewEffect

清理页一次性事件。

```kotlin
sealed interface ReviewEffect {
    data class LaunchSystemMediaAction(
        val request: SystemMediaActionRequest
    ) : ReviewEffect
}
```

说明：

```text
LaunchSystemMediaAction：某次写入返回 NeedSystemApproval 时启动系统媒体授权页，ViewModel 等用户结果再继续这条队列。收藏、取消收藏写 App 内 DataStore，不走这里
移动到 App 内垃圾桶和从 App 内垃圾桶恢复不触发此 effect
一次性事件不能长期保存在 ReviewUiState 中，避免屏幕旋转或重组后重复启动授权页
```

***

### TrashUiState

定义在 `feature/trash/TrashUiState.kt`。

```kotlin
data class TrashUiState(
    val photos: List<PhotoItem> = emptyList(),
    val screenMode: TrashScreenMode = TrashScreenMode.Grid,
    val selectedPhotoIds: Set<Long> = emptySet(),
    val previewPhotoId: Long? = null,
    val showEmptyTrashConfirmDialog: Boolean = false,
    val isLoading: Boolean = false,
    val isProcessingAction: Boolean = false,
    val actionMessage: UiText? = null,
    val errorMessage: UiText? = null,
    val totalBytes: Long = 0L,
    val oldestDays: Int? = null,
    val movedAt: Map<Long, Long> = emptyMap(),
    val dissolving: TrashDissolve? = null,
    val justFreedBytes: Long? = null,
    val totalFreedBytes: Long = 0L,
    val playback: PlaybackTarget? = null,
    val playbackMuted: Boolean = true,
)
```

说明：

```text
photos：垃圾桶照片列表
screenMode：当前屏幕模式（Grid / Selection / Preview）
selectedPhotoIds：多选模式下已选中的照片 ID 集合
previewPhotoId：预览模式下当前查看的照片 ID
showEmptyTrashConfirmDialog：是否显示清空垃圾桶确认弹窗
isLoading：是否加载中
isProcessingAction：是否正在执行恢复、清空等操作，期间忽略重复点击（只用于垃圾桶页；清理页没有这把锁）
iOS `pendingDelete` 在系统确认和执行删除期间保留待删快照，禁用清空和网格选择；PhotoKit 确认成功后才更新本地垃圾桶。
actionMessage / errorMessage：操作结果和错误提示
totalBytes：垃圾桶总大小（「清空后可释放」）
oldestDays：最早一张已放的整天数，满 30 天才有值，卡片副文字换成天数
movedAt：photoId → 移入时间，供单张预览「N 天前移入」
dissolving：清空成功后正在依次溶解的那一批格子（清空前的快照），播完由界面回调清掉
justFreedBytes：本次停留期间刚清空释放的大小，空状态写「刚刚释放了 X」
totalFreedBytes：累计已确认释放的字节，0 不显示
playback / playbackMuted：当前预览可播放的视频或动态照片，以及这次停留的静音（离开预览不清）
```

***

### FavoritesUiState

定义在 `feature/favorites/FavoritesUiState.kt`。

```kotlin
data class FavoritesUiState(
    val totalCount: Int = 0,
    val sortOrder: PhotoSortOrder = PhotoSortOrder.NewestFirst,
    val sections: List<PhotoDaySection> = emptyList(),
    val pendingDays: Int = 0,
    val filedDays: List<FiledDay> = emptyList(),
    val unseenCount: Int = 0,
    val isLoading: Boolean = false,
    val errorMessage: UiText? = null,
)
```

说明：

```text
totalCount：已收藏照片数量
sortOrder：保留默认最新优先，收藏页界面不提供排序按钮
sections：按天分组（BuildPhotoSectionsUseCase，每天前 8 张）
pendingDays：还有几天待整理（顶栏「N 天待整理」）
filedDays：「已冲洗」，装过袋的天，最近装过的在前
unseenCount：空状态「去清理 · N 张未看」
isLoading：是否加载中
errorMessage：错误信息
```

***

## Repository 接口

### PhotoRepository

```kotlin
interface PhotoRepository {
    fun observeAllPhotos(): Flow<List<PhotoItem>>
    fun observeFavoritedPhotos(): Flow<List<PhotoItem>>
    suspend fun refreshPhotos()
    fun observeTrashedPhotos(): Flow<List<PhotoItem>>
    suspend fun refreshTrashedPhotos()
}
```

说明：

```text
observeAllPhotos：返回不在 App 垃圾桶且不在 App 收藏中的照片（排除已收藏和已删除的照片）
observeFavoritedPhotos：返回在 App 收藏中且不在 App 垃圾桶中的照片
observeTrashedPhotos：返回 App 内垃圾桶中的照片列表（根据 AppTrashStateDataSource 的记录从 MediaStore 查询）
refreshTrashedPhotos：刷新垃圾桶照片数据
```

***

### MotionPhotoRepository

```kotlin
interface MotionPhotoRepository {
    suspend fun locate(photo: PhotoItem): MotionPhotoVideo?
}
```

说明：

```text
只对 Image 读文件。缓存键是 id 加 size，上限 256，缓存 null，不缓存抛出的 IO 失败
```

***

### ReviewRepository

```kotlin
interface ReviewRepository {
    suspend fun favoritePhoto(photo: PhotoItem): PhotoOperationResult
    suspend fun removeFavorite(photo: PhotoItem): PhotoOperationResult
    suspend fun movePhotoToTrash(photo: PhotoItem): PhotoOperationResult
    suspend fun restorePhotoFromTrash(photo: PhotoItem): PhotoOperationResult
    suspend fun restorePhotosFromTrash(photos: List<PhotoItem>): PhotoOperationResult
    suspend fun deletePhotosPermanently(photos: List<PhotoItem>): PhotoOperationResult

    // 照片页多选批量接口：每个 Store 一次 edit；不标记看过（由批量 UseCase 统一 markSeen(ids)）
    suspend fun favoritePhotos(photos: List<PhotoItem>): PhotoOperationResult
    suspend fun removeFavorites(photos: List<PhotoItem>): PhotoOperationResult
    suspend fun movePhotosToTrash(photos: List<PhotoItem>): PhotoOperationResult  // 逐张快照 wasFavorited / favoritedAt
}
```

批量 UseCase（`BatchPhotoActionUseCases.kt`）：`ResolveBatchFavoriteUseCase`（混合选择只收藏未收藏的，全部已收藏才取消收藏）、`BatchFavoritePhotosUseCase`、`BatchMovePhotosToTrashUseCase`、`UndoBatchActionUseCase`（只撤 `BatchAction.photos`，移入垃圾桶的撤回走 `restorePhotosFromTrash`）。`SeenStateRepository` 新增 `markSeen(photoIds: Set<Long>)`。

规则：

```text
favoritePhoto 和 removeFavorite 操作 App 内 DataStore 收藏状态，直接返回 Success，不触发系统授权
favoritePhoto：写入 AppFavoriteStore + 标记已看过
removeFavorite：移除 AppFavoriteStore 条目 + 标记已看过
movePhotoToTrash：快照 wasFavorited → 写入 AppTrashStore → 移除 AppFavoriteStore 条目 → 标记已看过，直接返回 Success
restorePhotoFromTrash：读取垃圾桶快照恢复 AppFavoriteStore → 移除 AppTrashStore 条目 → 标记已看过，直接返回 Success
restorePhotosFromTrash：批量恢复收藏快照 + 移除 AppTrashStore 条目，直接返回 Success
deletePhotosPermanently 通过 MediaStore 操作，可能返回 NeedSystemApproval。Android 11+ 每批最多 2000 张，request.remaining 是还没交出去的。用户拒绝则停，只把刷新后确实不在的 id 记入已释放空间。直接删除没有 2000 上限。成功后清理三 Store
```

***

### UserPreferencesRepository

```kotlin
interface UserPreferencesRepository {
    fun observeHasSeenReviewTutorial(): Flow<Boolean>
    suspend fun setHasSeenReviewTutorial(seen: Boolean)
    fun observeHasSeenRandomDayInvite(): Flow<Boolean>
    suspend fun setHasSeenRandomDayInvite(seen: Boolean)
    fun observeTotalFreedBytes(): Flow<Long>
    suspend fun addFreedBytes(bytes: Long) // bytes 必须 > 0，只增不减
}
```

***

## DataStore 字段

```text
has_seen_review_tutorial
has_seen_random_day_invite
app_trash_entries
app_favorite_entries
app_seen_entries
has_migrated_favorites
review_swipe_action_count
total_freed_bytes
app_filing_log
```

含义：

```text
has_seen_review_tutorial：是否已经完成清理页首次清理滑动教学
has_seen_random_day_invite：是否已看过/关闭首页「全部 · 日期分组」顶部随机一天一次性引导卡
app_trash_entries：App 内垃圾桶条目集合（Set<String>，格式 "photoId,movedToTrashAt,wasFavorited,favoritedAt"）
app_favorite_entries：App 内收藏条目集合（Set<String>，格式 "photoId,favoritedAt"）
app_seen_entries：已看过的照片 ID 集合（Set<String>，每条为 photoId 字符串）
has_migrated_favorites：是否已完成系统 IS_FAVORITE 到 AppFavoriteStore 的一次性迁移（含迁移当时在系统垃圾桶里的收藏）
review_swipe_action_count：累计成功的上滑 / 下滑处理次数（Int）。2026-10-23 起清理页不再根据它显示方向提示
total_freed_bytes：累计已确认从垃圾桶永久删除的字节（Long）。只增不减。只计刷新后确认已从图库消失的照片（size 未知按 0）；进程重建后没有删除前快照的那一次不计入
app_filing_log：印样表装袋记录（Set<String>，格式 "photoId|filedAt|dayKey|relativePath"，用 | 分隔是因为 dayKey 含逗号）。同一 photoId 只留最近一次，最多 1000 条，超出丢最旧的。格式非法直接抛错
```

照片页不再读写 `trash_reminder_shown_at`。旧安装里如果还留着这个键，App 不管它。

默认值：

```text
has_seen_review_tutorial = false
has_seen_random_day_invite = false
app_trash_entries = emptySet()
app_favorite_entries = emptySet()
app_seen_entries = emptySet()
has_migrated_favorites = false
review_swipe_action_count = 0
total_freed_bytes = 0
app_filing_log = emptySet()
```

当用户第一次完成有效的向上或向下清理滑动后：

```text
has_seen_review_tutorial = true
```

***

## UseCase 列表

### SortPhotosUseCase

按指定排序方式对照片列表排序。

```kotlin
class SortPhotosUseCase {
    operator fun invoke(
        photos: List<PhotoItem>,
        sortOrder: PhotoSortOrder
    ): List<PhotoItem>
}
```

说明：

```text
根据 sortOrder 对 photos 排序
NewestFirst：dateTaken 降序
OldestFirst：dateTaken 升序
dateTaken 为 null 的照片排在最后
LargestFirst：size 降序，size 相同再按 dateTaken 降序。size 为 null 直接出错
```

***

### FilterPhotosUseCase

先按范围筛，再按 `unseenOnly` 去掉已看过的。suspend 版本自己读 seenIds；已经拿到 seenIds 的调用方用纯函数版本。

```kotlin
class FilterPhotosUseCase {
    suspend operator fun invoke(
        photos: List<PhotoItem>,
        filterMode: PhotoFilterMode,
        unseenOnly: Boolean = false,
    ): List<PhotoItem>

    operator fun invoke(
        photos: List<PhotoItem>,
        filterMode: PhotoFilterMode,
        seenIds: Set<Long>,
        unseenOnly: Boolean = false,
        today: LocalDate,
    ): List<PhotoItem>
}
```

说明：

```text
全部经由 PhotoFilterRules.matches(photo, filterMode, today)
AllPhotos：返回全部照片
Screenshots / LargeFiles / ChatApps：按 SmartFilterRules 过滤
OnThisDay：按 OnThisDayRules 过滤。纯函数用调用方传入的 today；suspend 版本内部取一次 LocalDate.now()
unseenOnly 为 true：上面的结果再去掉 id 在 seenIds 里的照片
```

***

### BuildPhotoSectionsUseCase

把已排序、已筛选的照片切成网格分组。代码类名是 `BuildPhotoSectionsUseCase`。`layout` 默认 `ScopeLayout.Day`，收藏页不传。

```kotlin
class BuildPhotoSectionsUseCase {
    operator fun invoke(
        visible: List<PhotoItem>,
        dayPool: List<PhotoItem>,
        seenIds: Set<Long>,
        layout: ScopeLayout = ScopeLayout.Day,
        capVisible: Boolean = layout == ScopeLayout.Day,
    ): List<PhotoDaySection>
}
```

说明：

```text
visible：要显示的照片（已经叠过「只看没看过」），顺序即显示顺序
dayPool：统计每组总数 / 未看数的池（照片页传当前范围、未叠开关的照片）
capVisible：按天时是否只露出前 8 张。默认跟 layout（按天才截断）。照片页「全部」传 false。收藏和那年今天用默认
Day 按 dateGroup。capVisible 为 true 时每天露出最多 8 张，其余进 overflow；为 false 时 overflow 为空。Month 按 yyyy-MM，不截断，overflow 为空；Flat 合成一组，键 "flat"，overflow 为空
selectableIds 是这一组 visible 的全部 id，含按天没露出的
```

***

### RestorePhotosFromTrashUseCase

从垃圾桶批量恢复照片。

```kotlin
class RestorePhotosFromTrashUseCase(
    private val reviewRepository: ReviewRepository
) {
    suspend operator fun invoke(
        photos: List<PhotoItem>
    ): PhotoOperationResult
}
```

说明：

```text
调用 ReviewRepository.restorePhotosFromTrash 批量恢复照片
系统需要授权时返回 NeedSystemApproval
恢复成功返回 Success
```

***

### DeletePhotosPermanentlyUseCase

永久删除照片（不可恢复）。

```kotlin
class DeletePhotosPermanentlyUseCase(
    private val reviewRepository: ReviewRepository
) {
    suspend operator fun invoke(
        photos: List<PhotoItem>
    ): PhotoOperationResult
}
```

说明：

```text
调用 ReviewRepository.deletePhotosPermanently 永久删除照片
系统需要授权时返回 NeedSystemApproval
此操作不可逆，必须经过用户确认后才能调用
```

***

### StartReviewSessionUseCase

启动清理会话。

```kotlin
class StartReviewSessionUseCase(
    private val photoRepository: PhotoRepository,
    private val sortPhotosUseCase: SortPhotosUseCase,
    private val filterPhotosUseCase: FilterPhotosUseCase
) {
    suspend operator fun invoke(
        startPhotoId: Long,
        sortOrder: PhotoSortOrder,
        filterMode: PhotoFilterMode,
        scope: ReviewScope,
        unseenOnly: Boolean = false,
    ): ReviewSession
}
```

说明：

```text
接受 startPhotoId、sortOrder、filterMode、scope、unseenOnly
执行顺序：根据 scope 选择数据源（AllPhotos → observeAllPhotos，Favorites → observeFavoritedPhotos）→ AllPhotos 先按 filterMode 筛（不叠 unseenOnly），Favorites 不筛 → 再排序 → AllPhotos 需要时再叠 unseenOnly，Favorites 不吃这个开关 → 查找起始照片。先筛再排：按大小排时库里 size 为 null 的照片不在范围内，不能拿去比较
找不到 startPhotoId 直接抛错，不回退到 0。起点已被「只看没看过」滤掉时，落到排序上它后面最近的一张，后面没有就取前面最近的一张
scope 决定候选队列：AllPhotos 排除垃圾桶和已收藏，Favorites 只取已收藏且不在垃圾桶的
```

***

### ObserveTrashedPhotosUseCase

观察垃圾桶照片列表。

```kotlin
class ObserveTrashedPhotosUseCase(
    private val photoRepository: PhotoRepository
) {
    operator fun invoke(): Flow<List<PhotoItem>>
}
```

说明：

```text
委托 PhotoRepository.observeTrashedPhotos()，返回实时更新的 App 内垃圾桶照片 Flow
```

***

### LocateMotionPhotoVideoUseCase

按照片类型给出播放目标。

```kotlin
class LocateMotionPhotoVideoUseCase(
    private val motionPhotoRepository: MotionPhotoRepository
) {
    suspend operator fun invoke(photo: PhotoItem): MotionPhotoVideo?
    suspend fun playbackTarget(photo: PhotoItem): PlaybackTarget?
}
```

说明：

```text
invoke 委托 MotionPhotoRepository.locate
playbackTarget：Video 直接返回 PlaybackTarget.Video，不读文件；Image 调用 invoke，有范围则包成 MotionPhoto，否则 null
```

***

## DataSource 列表

### MotionPhotoDataSource

按 uri 随机读文件并交给 `MotionPhotoLocator`。整段打开、读取、关闭都在 `Dispatchers.IO`。短读或越界抛 `IOException`。不缓存。

```kotlin
class MotionPhotoDataSource {
    suspend fun locate(uri: Uri): MotionPhotoVideo?
}
```

### AppTrashStateDataSource

App 内垃圾桶持久化数据源。

```kotlin
@Singleton
class AppTrashStateDataSource @Inject constructor(
    private val dataStore: DataStore<Preferences>
) {
    fun observeEntries(): Flow<List<AppTrashEntry>>
    suspend fun upsertEntry(photoId: Long, movedToTrashAt: Long)
    internal fun removeIn(preferences: MutablePreferences, photoIds: Set<Long>)
    internal fun removeMissingIn(preferences: MutablePreferences, existingPhotoIds: Set<Long>)
}
```

方法说明：

```text
observeEntries：观察所有垃圾桶条目，按 movedToTrashAt 倒序排列
upsertEntry：新增或更新一条垃圾桶条目，同一 photoId 重复写入时覆盖旧值
removeIn：在调用方的 DataStore edit 里批量删除垃圾桶条目
removeMissingIn：在同一次 edit 里清理失效条目，移除所有不在 existingPhotoIds 中的条目。传入的 id 来自存在性查询，不是展示列表。Android 12+ 用包含最近卸载卷的查询（普通和系统垃圾桶都查）；Android 11 在最近卷都仍挂载时用在线 id 加系统垃圾桶；更老的系统、查询失败或部分照片权限不调用。离线照片留在 DataStore，重新出现在展示查询后才回到列表
```

存储格式：

```text
DataStore key: app_trash_entries（stringSet）
每条记录格式：photoId,movedToTrashAt（严格解析，格式非法时直接抛错）
```

***

### AppFavoriteStateDataSource

App 内收藏持久化数据源。

```kotlin
@Singleton
class AppFavoriteStateDataSource @Inject constructor(
    private val dataStore: DataStore<Preferences>
) {
    fun observeEntries(): Flow<List<AppFavoriteEntry>>
    suspend fun upsertEntry(photoId: Long, favoritedAt: Long)
    suspend fun upsertEntries(entries: Map<Long, Long>)
    suspend fun removeEntries(photoIds: Set<Long>)
    internal fun removeMissingIn(preferences: MutablePreferences, existingPhotoIds: Set<Long>)
}
```

方法说明：

```text
observeEntries：观察所有收藏条目，按 favoritedAt 倒序排列
upsertEntry：新增或更新一条收藏条目，同一 photoId 重复写入时覆盖旧值
upsertEntries：批量新增或更新（photoId → favoritedAt），一次写入；用于首次迁移和批量移出垃圾桶
removeEntries：批量删除收藏条目
removeMissingIn：在调用方的 DataStore edit 里清理失效条目，移除所有不在 existingPhotoIds 中的条目
```

存储格式：

```text
DataStore key: app_favorite_entries（stringSet）
每条记录格式：photoId,favoritedAt（严格解析，格式非法时直接抛错）
```

***

### AppSeenStateDataSource

App 内"已看过"状态持久化数据源。

```kotlin
@Singleton
class AppSeenStateDataSource @Inject constructor(
    private val dataStore: DataStore<Preferences>
) {
    fun observeSeenIds(): Flow<Set<Long>>
    suspend fun markSeen(photoId: Long)
    suspend fun markSeen(photoIds: Set<Long>)
    internal fun removeIn(preferences: MutablePreferences, photoIds: Set<Long>)
    internal fun removeMissingIn(preferences: MutablePreferences, existingPhotoIds: Set<Long>)
}
```

方法说明：

```text
observeSeenIds：观察已看过的照片 ID 集合
markSeen：标记单张或批量照片为已看过
removeIn：在调用方的 DataStore edit 里批量移除已看过记录
removeMissingIn：在同一次 edit 里清理失效条目，移除所有不在 existingPhotoIds 中的条目
```

存储格式：

```text
DataStore key: app_seen_entries（stringSet）
每条记录为 photoId 的字符串表示
```


***

## 暗房重构新增（P2 已实现）

代码：`domain/model/DayReview.kt`、`DayKey.kt`、`ReviewRules.kt`，`domain/usecase/` 下对应 UseCase，测试 `DayReviewUseCasesTest`。

### 天键 DayKey

`PhotoItem.dateGroup`（"MMMM dd, yyyy"，Locale.US）是全 App 统一的天键；`DayKey.parse` 把它转成 `LocalDate`，`"Unknown date"` 返回 null（不进月份条、不生成小结），其他非法格式直接抛错。

### 会话账本 ReviewLedger

`ReviewSession.photos` 会随处理移除照片，按天进度与小结需要会话**初始**顺序，所以单独记账：

```text
orderedPhotos：会话初始顺序（继承入口排序 / 筛选）
viewedIds：本次会话看过的照片
outcomes：photoId → Favorited / Unfavorited / Trashed
summarizedDays：本次会话已出过小结的天
sortOrder：会话排序，默认 NewestFirst。LargestFirst 时不插「这一天整理完了」
```

撤回 `undoOutcome` 只去掉结果，照片仍算看过。引用不在会话里的 photoId 直接抛错。（P4 接入 ReviewViewModel。）

### UseCase

| UseCase | 作用 |
| --- | --- |
| BuildSessionDayProgressUseCase | 当前照片所在那一天的进度格：Favorited / Unfavorited / Trashed / Kept / Current / Pending；> 40 张 `useContinuousBar` |
| ShouldInsertDaySummaryUseCase | 决定 2：前进且跨天（toPhotoId = null 表示会话走到末尾）、离开的那天全部看过或处理过、≥ 6 张、本会话首次、不是未知日期。会话 sortOrder 为 LargestFirst 时直接不插 |
| BuildDaySummaryUseCase | 小结：收藏 / 取消收藏 / 移走 / 保留数、移走字节、前 8 张（带结果）、月份条、下一天（封面 + 未看数）|
| BuildMonthProgressUseCase | 决定 12：月份条 Done / Highlight / Pending / Empty，跨会话（持久化看过 + 收藏 + 垃圾桶），晚于今天为 Empty |
| ObserveLibraryDayStateUseCase | 相册全量照片（可见 + 收藏 + 垃圾桶）、处理过 id、看过 id |
| ObserveTrashSummaryUseCase | `TrashSummary(count, totalBytes)`，size 未知按 0 |
| ObserveAllSeenStatsUseCase | 决定 11：`AllSeenStats(favoriteCount, trashCount, trashBytes)` |
| ObserveTotalFreedBytesUseCase / AddFreedBytesUseCase | 垃圾桶空状态「累计已释放」：读 / 累加 `total_freed_bytes` |
### TrashReminderRules

照片页提醒已删除。`TrashReminderRules` 只留 `AGE_THRESHOLD_MS`（30 天）。名字和数值不变，垃圾桶页读取。不再有 `TrashReminder`、`TrashReminderReason`、大小阈值、间隔、`evaluate`。`UserPreferencesRepository` 不再读写 `trash_reminder_shown_at`。

### Repository 变更

- 新增 `SeenStateRepository.observeSeenIds()`（实现包 `AppSeenStateDataSource`）。
- 滑动计数仍在 DataStore（`review_swipe_action_count`）。`ReviewRepositoryImpl` 在同一次 edit 里调用 `incrementSwipeActionCountIn`。`UserPreferencesRepository` 不提供 `observeSwipeActionCount` / `incrementSwipeActionCount`。

## 相似照片

只读「全部照片」里的图片，不改 `PhotoItem`，也不改 MediaStore 主查询。

### SimilarRules / DHash

```text
MAX_GAP_MS = 10_000
MAX_HAMMING = 10
HASH_PARALLELISM = 2
DHash.fromLuminance：9×8 亮度（72 个）按行比较相邻像素，得到 64 位 Long
DHash.hamming：两个 Long 的不同位数
```

### SimilarGroup

```kotlin
enum class SimilarMark { Keep, Remove }

data class SimilarGroup(
    val photos: List<PhotoItem>, // 拍摄时间升序，至少 2 张
    val recommendedId: Long,     // 推荐，不是唯一能留下的
    val sharpness: Map<Long, Double> = emptyMap(), // 拉普拉斯方差；失败的 id 不在里面
)
```

`key` 由组内 id 串成，和标记无关。扫描结果 `SimilarScan`：`Comparing(done, total)` 或 `Ready(groups)`。

`Sharpness.laplacianVariance` 是纯函数：4 邻域拉普拉斯，方差 = 平方均值 − 均值平方。纯色为 0。清晰度只对已经成组的照片计算。

推荐 `chooseSimilarRecommended`：清晰度高的优先，没有清晰度的最后。其后与旧规则相同：像素数（宽 × 高，缺失算 0）最大，其次 `size` 更大，再其次 `dateTaken` 更早，最后 id 更小。

页面上的标记是 `Map<groupKey, Map<photoId, SimilarMark>>`，只活在 `SimilarViewModel`。默认推荐为留下，其余为移走。上滑写成留下。对比页下滑不改标记，而是把这一张立刻送进垃圾桶，并从标记里拿掉；写失败再放回原来的标记。已经是留下时上滑不变。组 key 因为少了这张而改变时，还在的标记跟着新组走。连着的下滑撤回是一条 `SimilarUndo`（`burst = true`），照片并进同一个 `BatchAction`。组被扫描拿掉、只剩一张时，这张和当时的标记留在 `remainder`。它可能记在变短之后的组 key 上，对比页路由仍是原来的 key，两边对上之后还能再下滑删掉它。这时上滑不新建一组，只把对上的那条 `CompareRemainder.mark` 改成留下；已经是留下则不变。

### 已处理记录

`AppSimilarResolvedDataSource`，DataStore `stringSetPreferencesKey("app_similar_resolved")`。每条是 id 升序后用逗号连接。少于两张、不是严格升序、或有非数字，直接抛错，不静默丢掉。

```kotlin
interface SimilarResolvedRepository {
    fun observeResolved(): Flow<List<Set<Long>>>
    suspend fun addResolved(ids: Set<Long>)
    suspend fun removeResolved(ids: Set<Long>)
}
```

一组的 id 集合是某条记录的子集时，这组不出现在列表里。订阅记录变化不重新计算哈希和清晰度。

### SimilarPhotoRepository

```kotlin
interface SimilarPhotoRepository {
    fun hashPhotos(photos: List<PhotoItem>): Flow<SimilarHashProgress>
    fun measureSharpness(photos: List<PhotoItem>): Flow<SimilarSharpnessProgress>
}
```

实现是 `SimilarPhotoRepositoryImpl`，在 IO 上计算，并发不超过 `HASH_PARALLELISM`。单张失败不写入结果。`PhotoHashDataSource` 和 `PhotoSharpnessDataSource` 把结果放在进程内 Map，进程重启后重算。iOS 端额外在 `Library/Caches` 通过 `SimilarDiskCache` / `AssetSizeCache` 持久化 dHash、清晰度、文件大小与原始文件名，按 `AssetStamp`（修改时间与像素尺寸）校验一致性并在二次启动时直接复用。

### UseCase

| UseCase | 作用 |
| --- | --- |
| GroupSimilarPhotosUseCase | 纯函数：时间窗 + 汉明距离链式分组，并给出 `hashCandidates`（只有 10 秒内有邻居的图片） |
| ObserveSimilarGroupsUseCase | 观察全部照片。先哈希再只给组内算清晰度，然后按已处理记录过滤。记录变化不重新哈希 |
| chooseSimilarRecommended | 一组里默认推荐哪张 |

提交复用 `BatchMovePhotosToTrashUseCase`。撤回调用 `UndoBatchActionUseCase`，并 `removeResolved`。

***

### 文件大小文案

`core/util/FileSizeFormatter`：1024 进制，< 10 保留一位小数，≥ 10 取整（「3.1 MB」「31 MB」「1.2 GB」）。

***

## 印样表 / 底片袋

收藏页按天整理：把圈中的收藏移动到系统相册文件夹（底片袋），移出收藏并记一条装袋记录。见 product.md「整理（印样表 · 底片袋）」和 interaction.md「印样表交互」。

### PhotoAlbum

```kotlin
data class PhotoAlbum(
    val relativePath: String, // RELATIVE_PATH 格式，以 / 结尾，如 Pictures/旅行/
    val name: String,         // 最后一级文件夹名
    val count: Int,           // 照片和视频张数（不含 App 垃圾桶）
    val recent: List<PhotoItem>, // 按拍摄时间倒序最多 5 张；第一张是露角
)
```

### AlbumRules

*   只有 `DCIM/`、`Pictures/` 下的子文件夹算袋子（根目录本身不算，含 `|` 的不算）。
*   新袋子建在 `Pictures/<名字>/`。名字 trim 后非空、不是 `.` / `..`、不以点开头、≤ 64 字，不含 `/ \ : * ? " < > |` 和换行；输入框里直接去掉这些字符。
*   `existingFor`：按文件夹名找同名袋子（两边都去掉首尾空白、忽略大小写，DCIM/ 和 Pictures/ 下都算），找到就合并进去，不另建；好几个同名时先取 `Pictures/<名字>/`，否则按托盘顺序取第一只。

### FilingRecord / MovedPhoto / FilingOutcome / FiledDay

```kotlin
data class FilingRecord(val photoId: Long, val relativePath: String, val dayKey: String, val filedAt: Long)
data class MovedPhoto(val photo: PhotoItem, val fromPath: String)
data class FilingOutcome(
    val relativePath: String,
    val moved: List<MovedPhoto>,     // 移动成功（含本来就在目标里的）
    val failed: List<PhotoItem>,     // 文件已不在、系统拒绝、目录不允许；仍在收藏里
    val favoritedAt: Map<Long, Long>, // 移出收藏前的收藏时间，撤回时写回
)
data class FiledDay(val dayKey: String, val albums: List<FiledAlbumCount>, val photos: List<PhotoItem>, val lastFiledAt: Long)
data class FiledAlbumCount(val name: String, val count: Int)
```

*   `dayKey` 是照片在收藏页所属的天（`PhotoItem.dateGroup`）。
*   `FiledDay` 只算还在图库里的记录；按天合并，袋子按张数降序，天按最后一次装袋时间倒序。

### 页面状态

*   `FavoritesUiState` 新增 `pendingDays: Int`（日期分组数）和 `filedDays: List<FiledDay>`。
*   `ContactSheetUiState(dayKey, date, photos, circled, albums, systemFavorite, systemFavoriteSupported, loaded, busy, undo, summary, message)`：`photos` 为这一天还在收藏里的照片，按拍摄时间正序；`summary` 只在这一天已没有待整理且本次进入做过动作时非空。
*   `ContactSheetEffect`：`LaunchSystemAction`（MoveToAlbum / SystemFavorite）、`RequestWritePermission`（8–10）、`Flight(seq, photos, relativePath)`、`Bounce`。
*   `SystemMediaActionType` 新增 `MoveToAlbum`（createWriteRequest）和 `SystemFavorite`（createFavoriteRequest）。

### AlbumRepository

```kotlin
interface AlbumRepository {
    fun observeFilingLog(): Flow<List<FilingRecord>>
    suspend fun prepareMove(photos: List<PhotoItem>): PhotoOperationResult
    suspend fun fileToAlbum(photos: List<PhotoItem>, relativePath: String): FilingOutcome
    suspend fun undoFiling(outcome: FilingOutcome): List<PhotoItem> // 返回移回失败的
    suspend fun systemFavoriteRequest(photos: List<PhotoItem>): PhotoOperationResult?
}
```

*   `prepareMove`：8–10 没有写权限 → `Failure(WritePermissionRequired)`；11+ 有还没授权的 → `NeedSystemApproval(MoveToAlbum)`，photos 是这一批（最多 2000），remaining 是剩下的；否则 `Success`。ViewModel 只把真要换文件夹的照片传进来（已经在目标里的不传），一张都不用移时不调用。需要多批时依次确认，全部同意后才移动原来的整批；任一批拒绝则整次取消，不调用移动或撤回。
*   `fileToAlbum`：逐张移动（没有 relativePath 的不动，算失败）；成功的在同一次 DataStore edit 里移出收藏、记下收藏时间、写装袋记录；然后刷新照片。
*   `undoFiling`：逐张移回 `fromPath`；成功的写回收藏时间、删掉记录；然后刷新照片。
*   `PhotoRepositoryImpl.refreshPhotos` 在完整授权且存在性查询完整时把失效 id 的装袋记录也清掉（Favorite → Seen → Trash → 装袋记录）。id 集合不是展示列表。证据不足时整次跳过。
*   iOS 以 PhotoKit 成功返回的相册与照片 id 更新成员和收藏。飞入需要保留的格子只存在于展示层，飞入结束后移除。撤回重新插入照片时，格子按照当前收藏状态显示。

### UseCase

```text
BuildAlbumsUseCase(library, log)：图库按文件夹分组，只留袋子路径；最近装过的在前，其余按最新一张拍摄时间
BuildFiledDaysUseCase(log, library)：收藏页「已冲洗」
ObserveFilingLogUseCase
PrepareAlbumMoveUseCase
FilePhotosToAlbumUseCase(photos, relativePath)：photos 不能为空、relativePath 必须是袋子路径（require）
UndoFilingUseCase
RequestSystemFavoriteUseCase：Android 10 及以下返回 null
```

### DataSource

*   `AppFilingLogDataSource`：`observeEntries`（按 filedAt 倒序）、`upsertIn` / `removeIn` / `removeMissingIn`（在调用方的 DataStore edit 里改）。
*   `MediaStoreAlbumDataSource`：
    *   `writeRequest(photos)`：11+ 只为还没有写授权的 uri 建这一批 `createWriteRequest`（最多 2000），全有了返回 null，其余在 remaining。
    *   `favoriteRequest(photos)`：11+ 这一批 `createFavoriteRequest(..., true)`（最多 2000），其余在 remaining。拒绝后续批次不撤销前批。
    *   `move(photo, targetPath)`：已经在目标（忽略大小写）直接 true。10+ 改 `RELATIVE_PATH` 后读回确认；8–9 `File.renameTo` 后写回 `DATA` + `DISPLAY_NAME`，写媒体库失败或抛错时把文件改回原处。目标有同名文件时另起「名字 (1).jpg」（10+ 媒体库自己起名，8–9 用 `freeFileName`）。任何异常记日志返回 false，不影响同批其它照片。

---

## 随机一天（暗房抽片）

*   模型：`PlaceName(zh, en)`、`RandomDayPhotoInput`、`RandomDayCandidate`、`RandomDayInviteBanner`、`RandomDayContext(dayKey, relativeAge, placeName, remainingUnseenDays)`；`ReviewLedger.minSummaryPhotos: Int = ReviewRules.DAY_SUMMARY_MIN_PHOTOS`（随机一天单日会话设为 `1`）。
*   纯规则：`RandomDayRules`（候选构建、3 格封面抽帧、`pickNext` 四档加权抽签、浏览历史栈 `RandomDayBrowseStack`、`shouldShowInvite`、`relativeAge`）与 `OfflinePlaceIndex`（读取小端 `places_v1.bin`、100 km Haversine 最近点、40 点等距抽样 `dominantPlace`、ISO-6709 解析）。
*   iOS 单日清理会话保留当前抽出的日期和浏览历史栈。返回封皮继续使用该栈的当前日期。
*   接口与数据源：`PlaceLookupRepository` / `PlaceLookupRepositoryImpl`（采样最多 40 张非截图/聊天项），协调 `OfflinePlaceDataSource`（读 `assets/places_v1.bin`）与 `ExifLocationDataSource`（Android 10+ 带 `ACCESS_MEDIA_LOCATION` 时通过 `MediaStore.setRequireOriginal` 读图片 EXIF 与视频 `METADATA_KEY_LOCATION`，无权限静默返回 null）。
*   UseCase：`PickRandomDayUseCase`、`ResolveDayPlaceUseCase`、`ObserveRandomDayInviteSeenUseCase`、`SetRandomDayInviteSeenUseCase`。

---

## iOS 额度与买断模型

仅 iOS 使用（`ios/CleanPhotos/Domain/CleanupQuotaRules.swift` 与 `Data/`）：

```swift
struct CleanupQuotaLedger: Codable, Equatable, Sendable {
    var schemaVersion: Int = 1
    var welcomeRemaining: Int = 200
    var welcomeExhaustedDateKey: String? = nil // 首赠归零当天的 yyyy-MM-dd，当日剩余保持 0，次日起按每日 15 结算
    var dailyDateKey: String? = nil
    var dailyUsed: Int = 0
    var latestDateKey: String? = nil           // 见过的最大日期，防止回拨系统时钟重置每日额度
    var totalOrganized: Int = 0                // 净整理张数（撤回时减回），用于买断页战绩展示
}

struct QuotaRefund: Equatable, Sendable {
    var welcomeCount: Int = 0
    var dailyCount: Int = 0
    var dailyDateKey: String? = nil
}

enum QuotaStatus: Equatable, Sendable {
    case unlimited
    case welcome(remaining: Int, total: Int)
    case welcomeExhaustedToday(dailyLimit: Int)
    case daily(remaining: Int, total: Int)
}
```

*   **撤销与连滑合并**：`UndoBanner` 附带 `quotaRefund: QuotaRefund?`；相似对比页连续下滑合并撤回条时通过 `QuotaRefund.merged(with:)` 累加退还张数，`PhotoLibraryService.undoLast()` 触发 `onQuotaRefund` 写回账本。
*   **本机持久层**：`QuotaKeychainStore` 使用 iOS Keychain（`service = "com.winters.cleanphotos.quota"`，访问级别 `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`）存储账本 JSON（`cleanup_quota_ledger_v1`）与买断缓存标志（`full_unlock_entitlement_v1`），卸载重装不丢失；`PerfDryRun.on` 时只改内存、不写入钥匙串。
*   **StoreKit 2**：一次性非消耗型商品 ID 为 `com.winters.cleanphotos.full_unlock`，由 `EntitlementStore` 监听 `Transaction.updates` 并校验 `Transaction.currentEntitlements`（`revocationDate == nil`）。

