#  测试用例设计说明

## 0 暗房重构测试要求

规格：`docs/ui-design.md`（第 1 节最终决定、第 2–4 节设计系统与画面规格）、`docs/interaction.md`。本节是每个阶段都要做的总体要求，下文按页面和模块列具体用例。

### 0.1 每阶段必做

- `make android-debug`、`make test`、`make lint` 全部通过。
- 安装到模拟器或真机，每个画面 `adb exec-out screencap -p` 截图，对照 `docs/ui-design.md` 第 3、4 节逐条核对尺寸、颜色和状态，列出差异。测试照片自备（无版权问题的图片），推进模拟器相册。
- 动效：`adb shell screenrecord` 录屏，逐帧对照 `docs/ui-design.md` 2.4、2.7 核对时长、曲线、编排。
- 性能：清理页连续滑动 50 张，`adb shell dumpsys gfxinfo com.winters.cleanphotos` 查掉帧；缩放、横滑、上下滑无闪烁 / 黑屏，相邻页在拖动时已经出图。
- 降级：API 26 或 30、33、34+ 三档模拟器。
- 系统「移除动画」打开后全部流程可走通、直接显示终态、无限循环停止。

### 0.1.1 验收环境

- 判断流畅只看 release 包（安卓 `make android-install-release`，iOS `make ios-install-release`）。安卓连着多台设备时在终端里选，也可以 `ANDROID_SERIAL=<serial>` 指定。debug 包没有 R8、不装基线配置，同样的动画明显更卡。
- 卡顿先抓 trace 再改代码：`dumpsys gfxinfo` 看长帧分布，perfetto 看主线程上的 binder 和 measureAndLayout。模拟器上长帧卡在 RenderThread 的 `dequeueBuffer` 是主机 GPU 回压，不是 App 在算。
- 「丢操作」先打逐次松手日志（down / dragStart / up 位移 / release），分清是注入问题还是手势状态机问题，不要直接改阈值。
- 能用一条脚本走完的验收就写成脚本（例：`make verify-similar`），中间只按界面文字断言，截图只留关键几张。不要每滑一次就截图、拉无障碍树、看完再决定下一步。
- 撤回胶囊 4 秒就消失。提交和点撤回写在同一条 `adb shell "...; sleep 1.5; input tap ..."` 里。
- API 30 模拟器用 `adb push` 推的图会停在 `is_pending=1`，App 查不到。推完跑 `adb shell content call --uri content://media --method scan_volume --arg external_primary`。
- 接手别人用过的设备，先确认系统动画没被关掉：`adb shell settings get global animator_duration_scale`（以及 `transition_animation_scale`、`window_animation_scale`），是 0 就改回 1。
- 真机装包前先让用户解锁；有些机型装 release 包还要在手机上点确认。
- macOS 的 `date` 没有 `+%N`，设备侧取时间用 `/proc/uptime`。在临时后台 shell 里 nohup 起的模拟器会随会话结束被杀，要放在长期运行的后台进程里。
- iOS 模拟器弹「PosterBoard 意外退出」不是 App 崩了，见 `ios/README.md` 的 `quiet-sim.sh`。

### 0.2 设计系统（P1）单元测试

- `DarkroomColors` 每个值与 HTML `:root` 一致。
- `Motion`：时长 100/150/280/450/600/40，另有开播延迟 `PLAYBACK_START_DELAY` 250；四条贝塞尔控制点；四档弹簧参数（1.0/1500、0.75/400、0.5/400、0.85/200）。
- `DevelopMatrix`：p=0 时亮度 0.06 / 反差 0.55 / 饱和 0；p=1 时为单位矩阵；三通道时间窗（亮度 0–500ms、反差 80–600ms、饱和 200–600ms）。
- `ApiTier`：26/30/31/33/34 各档的模糊、颗粒、触感、预测性返回取值。
- `OdometerText` 逐位差分：增加向上、减少向下，位数变化时正确对齐。
- `AnimationScale`：scale=0 时 `animationsEnabled=false`。

### 0.3 滑动手感验收（interaction.md 硬性要求）

- 距离 < 阈值但松手速度 > 甩动阈值 → 触发（单元测试 `SwipeDecision`）。
- 离场期间立刻开始下一次拖动可被接受；2 秒内连续处理 10 张：不丢操作（ViewModel 收到 10 个操作，数据层 10 条记录）、无闪烁、无卡顿；录屏附报告。
- 左右翻页 snappy 弹簧；跨天不阻塞，日期滚动 + 进度条切换 + CLOCK_TICK。
- 离场主体位移 ≤ 250ms 基本完成（录屏逐帧核对）。
- iOS 用 Release 包从照片和收藏网格打开有留白的照片。逐帧看展开时环境光随照片淡入、落地前后无背景补帧；收回时随照片退场。再从日期行进入，若缩略图不在缓存，检查第一版大图和环境光同帧出现。
- iOS 点清理页左上角返回，逐帧检查收回终止帧至全屏页关闭，真实缩略图留在目标格，画面无重复缩略图或向下退场的残影。返回后再次打开同一张并重复检查。
- iOS 用 Release 包慢拖上滑、快速连滑、上滑后立刻撤回，核对松手衔接、两层余影、下一张升起与可操作性。视频和实况上滑时检查暂停帧持续到离场。ProMotion 的帧时间用真机测量，模拟器录屏用于核对画面。
- iOS 用 Release 包分别点清理页单条「压缩」和照片页选中两条视频后的「压缩视频」。对本地视频录屏逐帧查看打开、关闭和再次打开，核对标题、预设和进场途中返回的体积预估均随底板移动，无文字提前显示在最终位置。
- 小结插页触发条件四项（前进、全部看过、≥6 张、本会话首次）各自的正反用例。
- 清理页进入时只有进度条。单击后出现返回、日期和文件信息，再单击收回。安卓等双击超时才出现。iOS 抬手后等 120ms 才出现；这期间认成双击或开始拖动则不出现。已经出现的双击再无动画撤回去，不留下详情。左右滑动或上下拖动一开始就收回，松手后不自动再出现；进度条仍在。不出现「去垃圾桶 / 回到照片」，也不出现任何手势说明字。
- 清理页和垃圾桶预览：当前页停稳 250ms 后静音自动播放一次，都不循环。这 250ms 里不闪中心播放键。视频播完回到第 0 帧并暂停，显示 64dp 中心播放键；拖动或点按进度，松手后从该位置直接开始播放。动态照片播一次后视频层 short 淡出。首帧前不露黑帧。上下或左右拖动定格并跟着页面走，中心键淡出；双指和双击不暂停。视频播放中单击只唤出暂停键、进度行、返回和右上「压缩」，再单击一起收回，不暂停，日期和文件信息仍收着；点暂停键才暂停并展开详情。未开始或播完时返回跟播放键和进度行一起在。暂停、未开始、播完时点中心播放键才继续。进度行可开关声音、拖动或点按跳转。动态照片单击只切换详情，右上胶囊从头再播且无声。垃圾桶里动态照片单击不做任何事。拖进度不翻页。系统移除动画时不自动播放，未开始直接显示中心键。网格不画播放图标，也不标动态照片。RAW 在照片、收藏、垃圾桶和相似缩略图左下；大文件与大小合成一行。清理页常驻 RAW，详情、教学、撤回时淡出。相似对比页当前大图左下写「动态」，胶片条不写。
- 相似对比页：上滑留下，下滑过阈值只把当前张送进垃圾桶并飞走，没接住就弹回（`SimilarCompareMotionTest`）。方向提示只在按住时跟随。松手后文案停在松手前的方向，266ms 淡出，不跟着回弹换字。左右滑松手即切到目标张，这次手势不会再删；翻页没停就上下滑，停在目标张。连着滑合成一条撤回并重算 4 秒，过期另起一条；提交盖住它，且不再删已经滑走的（`SimilarViewModelTest`）。只剩一张时对比页留下，再删掉这一张才离开；扫描把组拿掉之后这一张还能下滑删掉。扫描换成新组 key 时标记跟着走（`SimilarCompareSessionTest`）。一组比胶片条长时，当前张滚到条的中间，开头和结尾贴边（`SimilarFilmstripTest`）。移走的缩略图保持原色，右上相纸白圆标、垃圾桶图标；留下不打勾。大图静止全彩，按住下滑亮度收到 0.82，饱和度不变，松手回到全亮。
- 相似对比页的模拟器验收用 `make verify-similar`（只连一台设备时直接用它；连着多台时用 `ANDROID_SERIAL=<serial>` 指定）。先跑 `SimilarViewModelTest` 和 `SimilarCompareSessionTest`，再在模拟器上用一条脚本走完下滑。脚本按界面文字断言，截图只留三张：按住时的「松手移到垃圾桶」、停住的「1 / 1」、回到列表后这组消失。飞出从同一次 `screenrecord` 抽一帧。不 `pm clear`。四张 `cpv1.jpg`–`cpv4.jpg` 已经在媒体库里就不再 `scan_volume`。相册里只留这四张，其余图片挪到模拟器的 `/data/local/tmp/cp-verify-stash`，不删除。滑进垃圾桶之后，下次运行从垃圾桶移出来再用。
### 0.4 全项目审查回归（2026-10-30）

以下场景用于防止本轮确认缺陷复发；实际执行结果单独记录，不能以测试设计存在代替测试通过。

- 数据安全：SD 卡暂时卸载后刷新不删除该卷收藏/垃圾桶/看过/装袋记录；重挂载状态恢复；在线卷真实删除仍能失效清理；部分授权和查询失败不触发错误清理。
- 系统批量授权：2000、2001、4001 项删除/装袋写授权/系统收藏，每个请求不超过2000项；第二批拒绝后停止剩余，已完成的真实结果保留，释放空间不多计。
- 相似与动态照片：API26/28尺寸探测正常返回null后继续采样解码；坏图与打不开流正常失败；相同XMP只交换Semantic/Length属性顺序，定位结果不变，不从相邻Item借用Length。
- 清理队列：首项写入挂起时再接纳第二项并返回，全部已接纳动作仍完成；旧操作失败和旧撤回失败不能覆盖同张照片重做后的新动作；最后一张写入失败留在有效照片页，不误判完成退出。计算线程合并掉空页中间态时，只有失败恢复序号变了、且本地已经没有有效页，舞台才从本地结束跟回这张；成功滑走且序号未变时保持结束，不把末张拉回。恢复序号变了但本地页还在序列里时，留在这一页。
- 撤回与恢复：切tab/范围或组合销毁重建不延长同一操作4秒期限，入口拒绝过期撤回，系统关闭动画仍按真实时间；相似对比页在进程重建后能启动扫描；扫描重复启动保持幂等。照片表加载失败不是空结果，对比页不因此离开，再次开始能扫出来；取消加载不当成失败。
- 相似手势：翻页未落定时双指捏合，结束后目标下标正确、dx/dy归零、缩放中心合法；覆盖竖向回弹被捏合打断。
- iOS：预览列表6→1/0不构造非法闭区间；手势结束采样也参与判定；缩放几何与安全区内实际照片fit一致；全选20张后图库刷新仍保留20张；首批240张展示期间不能创建永久截断的清理会话。`MotionPhotoLocatorTests` 用合成 JPEG / HEIC 覆盖与安卓 `MotionPhotoLocatorTest` 相同的分支：属性与元素谁先谁后、Padding 不计入、同一份 XMP 不加两遍、缺 Length 不借用相邻项、无关 rdf:li、MicroVideo、vivo、OPPO、三星 SEFT、荣耀 LIVE_、华为 Make、HEIC mpvd。
- 官网与脚本：离线资源缺digest仍能同步，有digest则严格校验；精确`/download`与最新版地址都返回APK；语言协商按首选权重、手选Cookie优先；演示收藏→回同张→撤回仍有照片，过期动画回调不污染新动作。

## 1 测试目标

测试目标是确保第一版核心流程稳定、安全、可恢复。

重点验证：

```text
首页可以正确读取和展示照片
照片可以按日期分组
用户可以从首页进入清理页
清理页可以正确显示当前照片
清理页可以左右滑动切换照片
清理页照片保持原始宽高比
清理页 pinch / 双击缩放过程中不能闪烁、重载或退回占位。不大的 PNG 一倍按屏幕解。大 PNG 和 RAW 停在当前张时换成屏幕大小；放大后 RAW、大 PNG，以及原图明显比屏幕大的图片（长截图、相机照片）换成放大到 3 倍时的屏幕像素；长截图放大后字是清楚的（不是把一倍那张拉大）；等待中仍是先显示的那张，换上时位置不跳；失败不退成空白
左右翻页拖动中当前页和进入页同时可见，进入页亮度 0.7→1，不缩放，任意图片比例下表现一致
向上滑动可以移动到 App 内垃圾桶（DataStore 软删除，不触发系统授权）
向下滑动可以收入底片袋（默认 0 号位收藏，不松手横移切相册归档；iOS 即时写入 PhotoKit，Android 写入待写入队列 0 弹窗）
操作后顶部撤回胶囊（2.5 秒）可以撤回，与底部底片袋零遮挡冲突；删掉当天最后一张落到小结、或会话最后一张处理完落到结束页时，撤回胶囊仍在，点它照片飞回
首次教学只显示一次
垃圾桶页可以查看和恢复照片，预览可以缩放和左右切换
权限、空状态、失败状态都有正确处理
快速连续滑动不丢操作，同一张照片不会被重复处理
操作失败时照片回到会话原位置并提示
```

测试优先级：

```text
P0：照片安全、核心清理流程、撤回、权限、App 内垃圾桶数据一致性
P1：首页展示、教学状态、垃圾桶恢复、AppTrashStateDataSource 解析与编码
P2：UI 细节、动画表现、边界视觉状态
```

***

## 2 测试分层

项目测试分为以下几层：

```text
单元测试
ViewModel 测试
UseCase 测试
Repository 测试
Compose UI 测试
集成测试
手动验收测试
回归测试
```

### 单元测试

用于测试纯业务逻辑，不依赖 Android 系统环境。

覆盖对象：

```text
清理页一笔流底片袋与未归档过滤（ReviewDockOrderTest / UnfiledFilterRulesTest / AppPendingFilingDataSourceTest / ContactSheetAllDaysTest / iOS FilingRulesTests & ReviewLedgerTests：0 号位固定收藏或取消收藏，后接刚用过 → 同一天已有 → 常用 → 更多；下滑 24dp 浮现、会话级记忆与离开重置；2.5s 顶部撤回期限与上滑让位；Android 待写入队列编码/CRUD/撤回/批量提交/放弃（StateDataSourceTest `放弃全部待写入_…`：清空队列、收藏按原时间放回、不移动文件；AllPhotosViewModelTest `放弃待写入_…`、`写入进行中不能放弃_…`）；首页只看未归档过滤口径；收藏页跨天整理全部印样表）
清理页下滑选袋（双端同一套规则，安卓 ReviewGestureMathTest `选袋_…` + `上下松手_已解锁选袋…` + ReviewStageStateTest `下滑选袋_…`，iOS GestureRulesTests `testFilingSelection…` + ReviewStageMotionTests `testIsVerticalPast…`：托盘未浮现前不累计横向意图；单手弧线直滑与靠边起手不压缩初始 36 解锁门槛，安卓锁定期间照片不左右晃；偶发小抖动继续直滑会衰减归零；刻意横拨或 45° 斜拖超直滑保护锥 36 解锁，解锁后立即进入就绪态、浅拉直接松手即提交（反向用力上甩仍取消）；按 46 步长与 0.18 格回滞切格、靠边温和压缩且不低于 24；边界无格方向不积债务；单帧与多帧一致；解锁后轻度上漂保持托盘，推回 dy≤8 复位取消）
日期分组逻辑
照片排序逻辑（NewestFirst / OldestFirst）
照片过滤逻辑（AllPhotos / Screenshots / LargeFiles / ChatApps / OnThisDay，再叠 unseenOnly）
日期行已看数（总数 − 未看）
相似 start() 只哈希一次
dHash（9×8 亮度 → 64 位、汉明距离）
拉普拉斯方差（纯色为 0，清晰图案大于模糊图案）
相似分组（10 秒与距离 10 的边界、链式、单张不成组、视频排除、取图失败跳过、清晰度优先、没有清晰度排最后、相同再按像素 / 大小 / 时间 / id）
相似扫描（只给组内算清晰度、进度分母含组内张数、已处理记录是超集则隐藏、记录变化不重新哈希）
已处理记录编码（升序逗号、非法格式抛错）
清理队列索引计算
撤回插入位置
教学状态判断
操作状态流转
AppTrashStateDataSource 编码与解析（encodeEntry / parseEntry）
AppTrashStateDataSource CRUD（upsert / remove / removeEntries / removeMissingEntries）
清理页手势与舞台（ReviewGestureMathTest：阈值、方向锁定、松手判定、拖动缩放与去色、进入页亮度、越界阻尼只在会话首尾；ReviewStageStateTest：三页构成、跨天 CLOCK_TICK、离场与撤回位姿、小结页拖动、翻页钉住视频宿主；PhotoGridHitTest：坐标命中与拖选方向锁 / 区间合并剔除）
垃圾桶预览 PhotoPager 的轮播过渡参数（pageScale、pageAlpha、zIndex）、切页位置连续性、任意图片比例验证和稳定请求键（PhotoPagerLayoutTest，清理页不用 PhotoPager）
视频时长格式（DurationFormatter：m:ss / h:mm:ss）
RAW 扩展名与左下角一行（RawFileTest：dng / CR3 大小写、jpeg / heic / 无扩展名不是；RAW、动态、大小按有的用「 · 」连起来；`isHeavyStill` 把 RAW，以及不知道边长或长边超过 4096 的 PNG 当重图，长边不超过 4096 的 PNG 不是；`glanceKind` 区分原图、RAW 内嵌预览和系统缩略图；`stillFrame` 优先已经解好的更清楚图；`sharpStillSize` 是屏幕边长的 3 倍，至少 1；`zoomAddsDetail` 在原图至少是屏幕 Fit 那张的 1.2 倍时为真：长截图、相机照片是，屏幕大小的截图、小图、不知道边长不是。iOS GestureRulesTests `testZoomDecode…`：长截图按自己的显示矩形解到 3 倍，相机照片和 4800 万像素都停在放大上限要的大小，原图不到 3 倍时解到原图，差不到 1.2 倍不另解）
Android 8–9 DATA → relativePath（relativePathFromData / normalizeRelativePath）
权限判定（图片可用、13+ 完整访问要图片+视频、请求列表含 10+ 媒体定位、能否读视频与媒体定位；压缩通知只在 Android 13+、尚未允许且尚未拒绝时询问）
动态照片识别（MotionPhotoLocatorTest：Google 属性与元素、Padding 不计入、多项 Length 相加、同一份 XMP 出现两次不把 Length 加两遍、MicroVideo、vivo Exif 0x02BC 与 uuid 越界尾、vivo Description 夹无关 rdf:li、属性反序、目录项缺 Length 不借用相邻项、OPPO VideoLength 截尾、OPPO 长度失败后的 EOI 扫描、三星 SEFT 有 mpv2 头和无 mpv2 头、荣耀 LIVE_、LIVE_ 起点晚 20 字节时就近扫描、HEIC mpvd、华为 Make 扫描、普通 JPEG null、偏移不是 ftyp null、moov 越出文件 null）
是否自动播放（iOS PlaybackRulesTests：视频和动态照片都不循环；动画开 = 自动播一次，动画关 = 不自动播）。中心键 / 返回跟播放控件 / 详情 / 单击分流 / 播完回到 0（PlaybackChromeTest）
压缩计划（CompressVideoPlanTest：Clear 1080p≤60fps 与 Compact 720p≤30fps 两档尺寸与不放大、90/270 旋转先对调、奇数向下取偶、HEVC 与 H.264 码率及 10-bit HDR ×1.15、低码率封顶下调、已在框内且省不出 15% 则跳过、安卓杜比视界 8.4 优先原格式再选 HLG、HLG/PQ 保留原传递函数、无法保留 HDR 时跳过、时长偏差 ≤ max(500ms, 3%) 与体积压缩率 ≤ 85% `sizeAcceptable`、64MB 余量、`_1080p.mp4`/`_720p.mp4` 命名与两档预估汇总）
压缩执行与队列（CompressVideoUseCaseTest & VideoCompressQueueTest，假的 Transcoder：两档预设透传、成功后收藏和看过迁到新 id 并返回原/新大小、原片进入垃圾桶；体积省不出 15% 返回 NotWorthwhile 且删半成品不动原片；拒绝/取消/时长不符时原片不动；队列串行逐条执行、去重、取消当前项不丢后续、移除等待项、停止剩余队列、单条与批量完成胶囊状态）
iOS 压缩计划与编排（VideoCompressPlanTests、ReviewLedgerTests、BottomSheetMotionRulesTests：Clear/Compact 两档、HEVC/H.264 码率、HDR 保留与降级、15% 省空间 `sizeAccepted`、时长校验；抽屉进出场时长、收起位移余量与中途打断比例缩放；成功迁收藏/看过并 moveToTrash；省空间不足、失败、取消、时长不符、iCloud 无本地文件时不入库）
真机样片验收（不进单测）：4K HEVC/H.264、iPhone 杜比视界 / HDR10、慢动作、竖屏旋转、低码率 1080p 触发 15% 拦截；核对 MP4 文件头及相册中拍摄日期、经纬度、iOS 原自定义相册保留完整，且「去清空」直达垃圾桶后空间真实释放
```

### ViewModel 测试

用于测试页面状态和用户事件响应。

覆盖对象：

```text
AllPhotosViewModel（含多选态直接横滑加选/反选与拖空松手退出）
ReviewViewModel（当前页视频 / 动态照片 / 普通照片的 PlaybackTarget；读失败当成静态图；静音在这次进入里保持）
TrashViewModel（长按多选、直接横滑加选/反选、全选与取消全选保持多选、预览视频与动态照片的 PlaybackTarget；切到普通照片后清空；退出预览仍保持静音）
iOS 领域纯函数（GestureRulesTests：含 GridDragSelectRules 方向锁、区间加减选与全选切换）
SimilarViewModel（默认标记、改标记且扫描不覆盖、移走并记下仍留下的、已处理记录、都留下、全部移走、撤回、失败不出胶囊、撤回过期、start 只哈希一次、出过结果后后台重跑不回到比对中、对比页动态照片标在当前张、换张清掉、识别中换走不写到新张、读失败不当成动态照片）
```

### UseCase 测试

用于测试单一业务动作。

覆盖对象：

```text
ObserveAllPhotosUseCase
SortPhotosUseCase
FilterPhotosUseCase
BuildPhotoSectionsUseCase
StartReviewSessionUseCase
FavoritePhotoUseCase
RemoveFavoritePhotoUseCase
MovePhotoToTrashUseCase
RestorePhotoFromTrashUseCase
RestorePhotosFromTrashUseCase
DeletePhotosPermanentlyUseCase
UndoPhotoActionUseCase
ObserveTutorialStateUseCase
SetTutorialSeenUseCase
```

### Repository 测试

用于测试数据抽象层行为。

Repository 测试中不直接访问真实系统相册。

使用：

```text
临时文件上的 DataStore（PreferenceDataStoreFactory），收藏 / 看过 / 垃圾桶 / 装袋数据源用真实实现
mockk 的 MediaStorePhotoDataSource、MediaPresence
```

ViewModel 和 UseCase 测试用 `fake/` 下的 FakePhotoRepository、FakeReviewRepository、FakeSeenStateRepository、FakeUserPreferencesRepository、FakeAlbumRepository、FakeSimilarResolvedRepository。

### Compose UI 测试

用于验证页面关键元素是否存在，以及用户操作是否触发正确回调。

覆盖对象：

```text
首页
清理页
垃圾桶页
教学层
撤回提示
缩放与左右翻页回归
```

### 集成测试

用于验证多个模块串联后的完整流程。

覆盖流程：

```text
首页 → 清理页 → 收藏 → 撤回
首页 → 清理页 → 移动到 App 内垃圾桶（DataStore 写入）→ 撤回（DataStore 删除）
首页 → 清理页 → 移动到 App 内垃圾桶 → 垃圾桶页 → 恢复（DataStore 删除，无系统授权）
```

***

## 3 测试数据设计

测试中统一使用假照片数据，不依赖真实系统照片。

### 基础照片数据

```text
photo_1：2024-05-20
photo_2：2024-05-20
photo_3：2024-05-19
photo_4：2024-05-18
```

### 多日期分组数据

用于测试首页日期分组。

```text
2024-05-20：10 张照片
2024-05-19：3 张照片
2024-05-18：1 张照片
```

预期：

```text
首页展示 3 个日期分组
2024-05-20 在「全部」里 10 张都露出，overflow 为空。收藏和那年今天仍只露出 8 张
totalCount 保持 10
日期按倒序排列
```

### 空照片数据

```text
photos = emptyList()
```

用于测试：

```text
空相册状态
清理页无照片状态
垃圾桶空状态
```

### 操作失败数据

模拟以下失败：

```text
App 内收藏写入失败（DataStore 写入失败）
取消收藏写入失败（DataStore 写入失败）
移动到 App 内垃圾桶失败（DataStore 写入失败）
从 App 内垃圾桶恢复失败（DataStore 写入失败）
撤回失败
MediaStore 查询失败
DataStore 写入失败
```

## 3.1 缩放与左右翻页回归点

额外回归以下用户可见行为：

```text
清理页静止态保持原始比例居中（Fit），没铺满处为模糊环境光；垃圾桶预览静止态用 ContentScale.Fit，保持原始宽高比
pinch 放大与双击缩放期间图片不闪烁、不重复回到占位态
横滑拖动中当前页和进入页必须同时可见（任意图片比例）
清理页（ReviewStage 自绘三页）：相邻页 1:1 跟手，进入页亮度 0.7→1，不缩放、不改透明度；环境光跟照片一起滑入
垃圾桶预览（TrashPreviewOverlay，PhotoPager）：pageScale 和 pageAlpha 在过渡中段同步变化，进入页 zIndex 高于当前页，切页边界（offsetX = ±screenWidth）时目标页位置无缝衔接
```

### PhotoPagerLayoutTest 已覆盖项

以下测试点由 PhotoPagerLayoutTest 单元测试直接验证，无需手动回归。PhotoPager 只用于垃圾桶预览：

```text
边界页（首张右滑/末张左滑）不生成越界页
过渡中段（左滑/右滑）的 pageScale、pageAlpha、zIndex 参数精确值
静止态无轮播变换（pageScale=1、pageAlpha=1、pageParallaxOffsetPx=0）
切页边界位置连续性（offsetX = ±screenWidth 时目标页偏移无缝衔接）
任意图片比例（横图、竖图、方图、null 尺寸）不影响轮播参数
过渡进度计算（calculatePhotoPagerTransitionProgress）
连续帧位置差异不超过 1 像素
图片请求键稳定性
```

### 权限数据

模拟以下权限状态：

```text
已授权
未授权
用户拒绝
用户永久拒绝
部分照片访问权限
```

***

## 4 首页测试用例

### 用例：首页首次加载照片成功

优先级：

```text
P0
```

前置条件：

```text
用户已授权相册权限
FakePhotoRepository 返回照片列表
```

操作步骤：

```text
1. 创建 AllPhotosViewModel
2. 触发 loadPhotos 或初始化加载
3. 收集 AllPhotosUiState
```

预期结果：

```text
isLoading 最终为 false
hasPermission 为 true
totalCount 等于照片总数
sections 不为空
errorMessage 为空
```

***

### 用例：首页按日期分组

优先级：

```text
P0
```

前置条件：

```text
照片包含多个拍摄日期
```

操作步骤：

```text
1. 输入多日期照片列表
2. 执行 BuildPhotoSectionsUseCase（layout = Day），分别用 capVisible = false（照片页「全部」）和默认值（收藏、那年今天）
3. 检查分组结果
```

预期结果：

```text
照片按日期正确分组
日期按倒序排列
每组 totalCount 正确
capVisible = false 时每组 photos 是当天全部照片，overflow 为空
默认 capVisible 时每组 photos 最多包含 8 张，其余在 overflow
```

***

### 用例：首页排序 NewestFirst

优先级：

```text
P1
```

前置条件：

```text
照片包含 photo_1（2024-05-20）、photo_2（2024-05-19）、photo_3（2024-05-18）
```

操作步骤：

```text
1. 设置 sortOrder = NewestFirst
2. 执行 SortPhotosUseCase
3. 检查排序结果
```

预期结果：

```text
photo_1 排在 photo_2 前面
photo_2 排在 photo_3 前面
dateTaken 为 null 的照片排在最后
```

***

### 用例：首页排序 OldestFirst

优先级：

```text
P1
```

前置条件：

```text
照片包含 photo_1（2024-05-20）、photo_2（2024-05-19）、photo_3（2024-05-18）
```

操作步骤：

```text
1. 设置 sortOrder = OldestFirst
2. 执行 SortPhotosUseCase
3. 检查排序结果
```

预期结果：

```text
photo_3 排在 photo_2 前面
photo_2 排在 photo_1 前面
dateTaken 为 null 的照片排在最后
```

***

### 用例：首页过滤 AllPhotos

优先级：

```text
P1
```

前置条件：

```text
照片包含 photo_1（isFavorite=true）、photo_2（isFavorite=false）、photo_3（isFavorite=true）
```

操作步骤：

```text
1. 设置 filterMode = AllPhotos
2. 执行 FilterPhotosUseCase
3. 检查过滤结果
```

预期结果：

```text
返回全部 3 张照片
不过滤任何照片
```

***

### 用例：首页「只看没看过」叠加

优先级：

```text
P1
```

前置条件：

```text
照片包含 photo_1（未看过）、photo_2（已看过）、photo_3（未看过）
```

操作步骤：

```text
1. filterMode = AllPhotos，unseenOnly = true，执行 FilterPhotosUseCase
2. 检查过滤结果
3. 同一列表再跑 Screenshots 等范围，unseenOnly = true：先留命中项，再去掉已看过
```

预期结果：

```text
仅返回 photo_1 和 photo_3
photo_2 被过滤掉
范围本身的命中项里，已看过的被去掉；unseenOnly = false 时已看过的命中项仍在
```

***

### 用例：智能筛选规则与 FilterPhotosUseCase

优先级：

```text
P1
```

前置条件：

```text
自行构造 PhotoItem（mediaType / relativePath / bucketName / size）
```

操作步骤：

```text
1. 截图：relativePath 或 bucketName 含 screenshot / 截屏 / 截图（含大写），以及 null、不含关键字的反例
2. 大文件：size = 10 * 1024 * 1024、恰少 1 字节、null；图片和视频各一
3. 聊天软件：relativePath 含 weixin / whatsapp / telegram，或以 Pictures/QQ/ 开头（含大小写）；Pictures/QQ 无斜杠、Download/QQ/、仅 bucketName 为反例
4. 对同一列表执行 FilterPhotosUseCase 的 Screenshots / LargeFiles / ChatApps，seenIds 含命中项
5. 那年今天：固定「今天」传入纯函数。同月日且更早年份命中；今年不命中；不同日不命中；2 月 29 日只在 2 月 29 日命中；dateTaken 为 null 或 ≤0 不命中；视频同样命中。FilterPhotosUseCase 的 OnThisDay 只返回命中项，seenIds 含命中项时仍保留
```

预期结果：

```text
正例命中、反例不命中
四个范围只返回命中项；unseenOnly = false 时已看过的命中项仍保留
unseenOnly = true 时 AllPhotos 只剩未看过的
```

***

### 用例：首页筛选数量与结果

优先级：

```text
P1
```

前置条件：

```text
照片页同时有截图、大文件、聊天软件存图和普通照片，其中一张截图已看过
```

操作步骤：

```text
1. 依次切换 Screenshots、LargeFiles、ChatApps、OnThisDay、Similar、All
2. 在截图上打开 unseenOnly，再切到相似
3. onThisDayCount 为 0 且 scope 不是 OnThisDay 时 showOnThisDay 为 false；数量大于 0，或当前已是 OnThisDay，则为 true
4. 截图范围的 visibleBytes 等于可见照片 size 之和，null 记 0
```

预期结果：

```text
onThisDayCount 按全部照片计算，已看过的「那年今天」命中项仍计入
当前范围的可见列表只含命中项，且保留排序；scopeCount 是叠开关之前的张数
打开 unseenOnly 后，截图里已看过的消失，visibleBytes 只加剩下的
相似范围忽略 unseenOnly，可见张数回到全部
切回 All 并关掉开关后，可见数量恢复为全部照片
「那年今天」在数量为 0 且未选中时不出现在范围行
切换范围时照片和日期不从旧位置飞入，切到另一个范围后也不残留在屏幕上；网格重排只在切换排序时发生
```

***

### 用例：收藏后 App 内可见性

优先级：

```text
P0
```

前置条件：

```text
首页显示照片列表
photo_1 未收藏（isFavorite=false）
```

操作步骤：

```text
1. 进入清理页，向上滑动收藏 photo_1
2. App 内收藏写入成功
3. 返回首页
```

预期结果：

```text
photo_1 的 isFavorite 变为 true
首页照片列表更新后 photo_1 不再可见
Favorites 页可见 photo_1
如果 unseenOnly 为 true，已看过的 photo_1 不在过滤结果中可见
```

***

### 用例：首页无权限状态

优先级：

```text
P0
```

前置条件：

```text
权限状态为未授权
```

操作步骤：

```text
1. 创建 AllPhotosViewModel
2. 模拟无权限
3. 收集页面状态
```

预期结果：

```text
hasPermission 为 false
不触发照片查询
显示权限引导状态
errorMessage 不应是崩溃信息
```

***

### 用例：首页空相册状态

优先级：

```text
P1
```

前置条件：

```text
用户已授权
照片列表为空
```

操作步骤：

```text
1. FakePhotoRepository 返回空列表
2. 加载首页
```

预期结果：

```text
totalCount 为 0
sections 为空
显示空状态
页面不崩溃
```

***

### 用例：首页点击照片进入清理页

优先级：

```text
P0
```

前置条件：

```text
首页存在照片 photo_1
```

操作步骤：

```text
1. 点击 photo_1 缩略图
2. 监听导航事件
```

预期结果：

```text
发出导航到 review/{photoId}/{sortOrder}/{filterMode}/{scope}?unseenOnly={unseenOnly} 的事件
photoId 等于被点击照片的 id
sortOrder 用 reviewSortOrder（大文件是 LargestFirst），filterMode、unseenOnly 与当前网格一致，scope 为 AllPhotos
```

***

### 用例：从清理页返回照片页保持滚动位置

优先级：

```text
P0
```

前置条件：

```text
照片页列表可以往下翻过一屏
当前范围是「全部」，或「只看没看过」/ 截图等窄范围（窄范围本身有照片）
```

操作步骤：

```text
1. 在照片页往下翻到中间，记住可见的日期和照片
2. 点开一张照片进入清理页，不左右滑，点左上角返回
3. 再翻到中间，点开一张照片，用系统返回回到照片页
4. 进入清理页后左右滑几张，再返回
5. 切换到另一个范围
6. 在「只看没看过」或截图等范围下重复步骤 1–3
```

预期结果：

```text
点返回按钮、系统返回之后，网格仍停在进入清理页之前的位置，不跳回顶部
左右滑过几张再返回，网格仍停在进入前的位置，不跟到清理页最后看到的那张，也不跳回顶部
每个范围记住自己的滚动位置，切回来停在原处；从清理页返回也停在这个范围的原处
停稳到新范围时顶栏和范围行展开
返回后顶栏和范围行展开
「只看没看过」和截图等范围下，返回同样保持滚动位置
```

没有单独的 Compose UI 测试：滚动位置靠 NavHost 离开组合再恢复，用真机按上面的步骤验收。

***

### 用例：首页点击 Trash 进入垃圾桶页

优先级：

```text
P1
```

前置条件：

```text
首页已显示
```

操作步骤：

```text
1. 点击底部 Trash
2. 监听导航事件
```

预期结果：

```text
发出导航到 trash 的事件
```

***

## 5 清理页测试用例

### 用例：当前页的播放目标

优先级：

```text
P0
```

前置条件：

```text
会话里有一段视频、一张能识别的动态照片、一张普通图片
```

操作步骤：

```text
1. 停在视频上，收集 ReviewUiState.playback
2. 停在动态照片上
3. 停在普通图片上
4. 把动态照片的读取打成 IOException 后再停上去
5. 默认静音，调用 onPlaybackMuted(false)，再翻到另一张
```

预期结果：

```text
视频是 PlaybackTarget.Video，uri 等于该照片
动态照片是 PlaybackTarget.MotionPhoto，offset / length 等于识别结果
普通图片 playback 为 null
读取失败 playback 为 null，页面不崩
静音从 true 变成 false，翻页后仍是 false
```

说明：

```text
开播延迟、不循环、播完回到第 0 帧、中心播放键、进度行、动态胶囊、定格、首帧透明和垃圾桶预览放在手动验收（0.3）。解析分支见 MotionPhotoLocatorTest。
```

***

### 用例：清理页初始化当前照片

优先级：

```text
P0
```

前置条件：

```text
照片列表包含 photo_1、photo_2、photo_3
启动参数 photoId = photo_2.id
```

操作步骤：

```text
1. 创建 ReviewViewModel
2. 调用 initialize(photo_2.id, sortOrder, filterMode, scope)
3. 收集 ReviewUiState
4. 再调用一次 initialize
```

预期结果：

```text
currentKey 为 photo_2 的页 key
pages 按入口排序包含 photo_1、photo_2、photo_3
photo_2 记为看过
第二次 initialize 被跳过，旋转屏幕不重建会话
```

***

### 用例：清理页当天进度条

优先级：

```text
P1
```

前置条件：

```text
当前照片所在那一天有 10 张
当前照片为这一天第 2 张，第 1 张已收藏
```

操作步骤：

```text
1. 渲染 ReviewScreen
2. 检查顶部进度条
3. 换成一天超过 40 张的会话再检查
```

预期结果：

```text
一格一张，共 10 格，2dp 高、3dp 间隔，距屏左右 16dp
第 1 格琥珀，第 2 格相纸白发光并呼吸，其余未处理格为虚线
移走格为退影灰深实线，看过保留为相纸白 78%
从收藏进入时，取消收藏的格子是琥珀短虚线（和未处理的相纸白虚线分得开）；移走格是退影灰 `#6E6862`，叠在暗房底上看得清
不写数字
超过 40 张的一天改为连续细线比例条
```

***

### 用例：左滑切换到下一张照片

优先级：

```text
P0
```

前置条件：

```text
照片列表包含 photo_1、photo_2、photo_3
当前照片为 photo_1
```

操作步骤：

```text
1. 左滑过水平阈值，翻页落定
2. 舞台调用 onPageSettled(photo_2 的页 key)
3. 收集 ReviewUiState
```

预期结果：

```text
currentKey 为 photo_2 的页 key
photo_1 仍在 pages 里
photo_1 记为看过
FavoritePhotoUseCase 未调用
MovePhotoToTrashUseCase 未调用
不显示撤回胶囊
```

***

### 用例：右滑切换到上一张照片

优先级：

```text
P0
```

前置条件：

```text
照片列表包含 photo_1、photo_2、photo_3
当前照片为 photo_2
```

操作步骤：

```text
1. 右滑过水平阈值，翻页落定
2. 舞台调用 onPageSettled(photo_1 的页 key)
3. 收集 ReviewUiState
```

预期结果：

```text
currentKey 为 photo_1 的页 key
photo_2 仍在 pages 里
photo_2 记为看过
FavoritePhotoUseCase 未调用
MovePhotoToTrashUseCase 未调用
不显示撤回胶囊
```

***

### 用例：左右翻页只在会话首尾回弹，跨天不阻塞

优先级：

```text
P1
```

前置条件：

```text
会话按 NewestFirst 排序：2024-05-20 的 photo_1、photo_2，2024-05-19 的 photo_3
```

操作步骤：

```text
1. 停在 photo_1（会话第一张）继续右拉
2. 停在 photo_2（当天最后一张）左滑过阈值
3. 停在 photo_3（会话最后一张）继续左拉
```

预期结果：

```text
1. 照片按阻尼 offset = L·(1 − 1/(d·0.55/L + 1)) 跟手（L = 屏宽 × 0.3），露出「第一张」提示，松手 settle 回位，currentKey 不变
2. 当天最后一张不加阻尼，直接翻到 photo_3；顶部日期里程表滚到新日期，进度条以 150ms 交叉淡入换成新一天的分格，触发一次 CLOCK_TICK
3. 同 1，提示为「最后一张」
三步都不触发业务用例，不显示撤回胶囊
```

单元测试：ReviewGestureMathTest「越界阻尼只在会话首尾」，ReviewStageStateTest「第一张_只有当前页和下一页」「最后一张_只有上一页和当前页」「跨天 CLOCK_TICK 每次跨天恰好一次_同一天不触发_初始不触发」。

***

### 用例：首次进入显示教学

优先级：

```text
P0
```

前置条件：

```text
has_seen_review_tutorial = false
```

操作步骤：

```text
1. 初始化 ReviewViewModel
2. 收集 ReviewUiState
```

预期结果：

```text
showTutorial 为 true
页面显示教学层
教学层不是弹窗
教学层不阻断滑动
```

***

### 用例：已看过教学后不显示教学

优先级：

```text
P0
```

前置条件：

```text
has_seen_review_tutorial = true
```

操作步骤：

```text
1. 初始化 ReviewViewModel
2. 收集 ReviewUiState
```

预期结果：

```text
showTutorial 为 false
页面不显示教学层
```

***

### 用例：向下直滑收入默认袋（收藏）

优先级：

```text
P0
```

前置条件：

```text
当前照片为 photo_1，scope = AllPhotos
FavoritePhotoUseCase 执行成功
```

操作步骤：

```text
1. 调用 onSwipeDown(photo_1.id)（默认袋为 0 号位「收藏」）
2. 等待队列执行完
3. 收集 ReviewUiState
```

预期结果：

```text
onSwipeDown 立即返回下一页的 key，不等写入
FavoritePhotoUseCase 被调用
AppFavoriteStateDataSource 写入 App 内收藏状态
photo_1.isFavorite 最终与 App 内收藏状态一致
photo_1 从 pages 移除
currentKey 切换到下一页
undo.type 为 Favorite，主文案为「已收藏」
显示撤回胶囊
教学关闭
scope = Favorites 时下滑 0 号位走 RemoveFavoritePhotoUseCase，undo.type 为 Unfavorite，主文案为「已取消收藏」
```

***

### ~~用例：系统需要授权后收藏成功~~（已移除）

> **移除原因**：收藏已改为 App 内 DataStore 写入，`FavoritePhotoUseCase` 直接返回 `Success`，不存在 `NeedSystemApproval` 分支。

***

### ~~用例：用户取消系统收藏授权不切换照片~~（已移除）

> **移除原因**：收藏链路已无系统授权步骤，因此不存在“用户取消收藏授权”的失败分支。

***

### 用例：向上滑动触发移动到 App 内垃圾桶

优先级：

```text
P0
```

前置条件：

```text
当前照片为 photo_1
移动到 App 内垃圾桶用例执行成功（DataStore 写入，不触发系统授权）
```

操作步骤：

```text
1. 调用 onSwipeUp(photo_1.id)
2. 等待队列执行完
3. 收集 ReviewUiState
```

预期结果：

```text
onSwipeUp 立即返回下一页的 key，不等写入
MovePhotoToTrashUseCase 被调用
App 内垃圾桶写入 photo_1 的条目
photo_1 从 pages 移除
currentKey 切换到下一页
undo.type 为 MoveToTrash，主文案为「已移到垃圾桶」
显示撤回胶囊
无需系统授权，MovePhotoToTrashUseCase 直接返回 Success
```

***

### ~~用例：移动到垃圾桶需要系统授权后成功~~（已移除）

> **移除原因**：App 内垃圾桶改用 DataStore 软删除，MovePhotoToTrashUseCase 直接写入 AppTrashStateDataSource，不再需要系统授权。moveToTrash 直接返回 Success，不存在 NeedSystemApproval 分支。

***

### ~~用例：用户取消移动到垃圾桶系统授权不切换照片~~（已移除）

> **移除原因**：App 内垃圾桶不再需要系统授权，因此不存在用户取消系统授权的场景。moveToTrash 直接返回 Success。

***

### 用例：收藏失败时照片插回原位

优先级：

```text
P0
```

前置条件：

```text
当前照片为 photo_1
FavoritePhotoUseCase 返回失败，例如 DataStore 写入失败
```

操作步骤：

```text
1. 调用 onSwipeDown(photo_1.id)（默认袋为「收藏」）
2. 等待队列执行完
```

预期结果：

```text
滑动当下已经切到下一页
写入失败后 photo_1 回到 pages 原位置
App 内收藏状态未改变
这次操作的撤回胶囊消失
显示错误提示
用户已经停在别的有效页时不被拉回；会话已经滑完、没有有效页时回到 photo_1，restoreEpoch 加一
后面已入队的操作照常执行
```

***

### 用例：移动到 App 内垃圾桶失败时照片插回原位

优先级：

```text
P0
```

前置条件：

```text
当前照片为 photo_1
MovePhotoToTrashUseCase 返回失败（例如 DataStore 写入失败）
```

操作步骤：

```text
1. 调用 onSwipeUp(photo_1.id)
2. 等待队列执行完
```

预期结果：

```text
滑动当下已经切到下一页
写入失败后 photo_1 回到 pages 原位置
App 内垃圾桶未新增 photo_1 条目
这次操作的撤回胶囊消失
显示错误提示
用户已经停在别的有效页时不被拉回；会话已经滑完、没有有效页时回到 photo_1，restoreEpoch 加一
后面已入队的操作照常执行
```

***

### 用例：快速连续滑动不丢操作

优先级：

```text
P0
```

前置条件：

```text
会话包含 photo_1、photo_2、photo_3
```

操作步骤：

```text
1. 依次调用 onSwipeUp(photo_1.id)、onSwipeDown(photo_2.id)、onSwipeUp(photo_3.id)，不等写入完成
2. 等待队列执行完
3. 第 1 步之后立刻离开清理页，重复一次
```

预期结果：

```text
每次调用都立即返回下一页的 key，下一次滑动不等上一次写入或离场动画
三个操作按调用顺序全部执行，一个都不丢
离开清理页后，已入队的写入仍按顺序落盘
```

***

### 用例：同一张照片不会被重复处理

优先级：

```text
P0
```

前置条件：

```text
当前照片为 photo_1
```

操作步骤：

```text
1. 连续调用 onSwipeUp(photo_1.id) 两次
2. 调用 onSwipeUp(photo_1.id) 后立刻调用 onSwipeDown(photo_1.id)
3. 等待队列执行完
```

预期结果：

```text
同一张照片的第二次调用返回 null，不产生操作
FavoritePhotoUseCase 只调用一次
不会同时收藏并移动到垃圾桶
photo_1 只被移除一次，不会跳过两张照片
队列状态一致
```

***

### 用例：处理最后一张照片后会话结束

优先级：

```text
P1
```

前置条件：

```text
清理队列只有 photo_1，这一天不满足小结条件
```

操作步骤：

```text
1. 调用 onSwipeUp 或 onSwipeDown
2. 写入完成前收集 ReviewUiState
3. 等待写入完成
```

预期结果：

```text
pages 里不再有照片页，currentKey 为空
写入完成前 isCompleted 为 false
写入成功后 isCompleted 为 true，离场播完换成「这一批整理完了」，撤回胶囊还在；撤回条到期后回到入口页
结束页上点撤回：photo_1 飞回会话，isCompleted 变回 false，不回入口页（ReviewViewModelTest `会话结束后撤回条还在_…`，iOS ReviewLedgerTests `testUndoAfterSessionCompleted_…`）
写入失败时 photo_1 回到会话，isCompleted 保持 false
最后一天满足小结条件时停在小结插页，「下一天」隐藏，只留「回到照片」；小结上撤回胶囊照常显示，点它照片飞回、小结退后压暗
```

***

### 用例：清理页进度文字隐藏

优先级：

```text
P1
```

前置条件：

```text
清理页显示当前照片
```

操作步骤：

```text
1. 渲染 ReviewScreen
2. 检查进度文字是否显示
```

预期结果：

```text
进度文字（如 2 / 10）不显示
进入时只显示顶部当天进度条
```

***

### 用例：清理页撤回胶囊位置

优先级：

```text
P1
```

前置条件：

```text
完成一次有效操作（收藏或移动到垃圾桶）
撤回胶囊显示
```

操作步骤：

```text
1. 向上或向下滑动完成操作
2. 检查撤回胶囊位置
3. 在下一张上开始上下拖动，再松手
```

预期结果：

```text
撤回胶囊位于屏幕底部
上下拖动期间让开，松手后回来，倒计时细线从剩余比例接着走
出现时底部 RAW 角标淡出
横屏时收窄到 320dp 靠右下
```

***

### 用例：清理页首帧显示图片不灰屏（P0 回归）

优先级：

```text
P0
```

前置条件：

```text
照片页显示照片列表
照片列表至少包含 5 张照片
```

操作步骤：

```text
1. 从照片页点击一张中间位置的照片进入清理页
2. 观察首帧渲染
```

预期结果：

```text
首帧直接显示点击的照片，不出现持续灰屏
照片加载过程中最多短暂显示深色 loading 占位，加载完成后稳定显示图片
```

***

### 用例：左滑切换不灰屏（P0 回归）

优先级：

```text
P0
```

前置条件：

```text
清理页显示中间位置的照片
左侧（下一张方向）存在照片
```

操作步骤：

```text
1. 向左滑过阈值，切换到下一张
2. 观察目标照片渲染
```

预期结果：

```text
目标照片稳定显示，不出现先显示再退回灰底的现象
切换完成后图片持续可见
```

***

### 用例：左右翻页 - 拖动中双页同时可见（P0 回归）

优先级：

```text
P0
```

前置条件：

```text
清理页显示中间位置的照片
存在横图、竖图、方图、null 尺寸四类测试照片
```

操作步骤：

```text
1. 向左拖动（不松手），观察当前页和下一页
2. 向右拖动（不松手），观察当前页和上一页
3. 对横图、竖图、方图、null 尺寸分别重复上述操作
```

预期结果：

```text
拖动过程中当前页和进入页同时可见，相邻页 1:1 跟手
进入页亮度随位移 0.7→1；两页都不缩放、不改透明度、不显影
进入页的模糊环境光已经画好，跟照片一起滑入，边上没有灰边
松手用 snappy 弹簧（1.0 / 1500）落定
图片比例不影响翻页表现
```

单元测试：ReviewGestureMathTest「左右翻页进入页亮度 0_7 到 1」，ReviewStageStateTest「中间张_完整三页」。

***

### 用例：左右翻页 - 落定时位置连续（P0 回归）

优先级：

```text
P0
```

前置条件：

```text
清理页显示中间位置的照片
```

操作步骤：

```text
1. 左滑过阈值松手，录屏观察翻页落定
2. 弹簧还没落定时按下，接着再左滑一次
3. 右滑重复上述步骤
```

预期结果：

```text
落定瞬间目标照片不跳、不闪
弹簧没落定时按下可以接着拖，本地已切到的页不被 ViewModel 的旧页盖掉
逐帧看没有位置突变
```

单元测试：ReviewStageStateTest「快滑到的本地页在恢复序号未变时不被盖掉」「翻页目标在落定前从序列里消失_留在原页不停在空白」。

***

### 用例：右滑切换不灰屏（P0 回归）

优先级：

```text
P0
```

前置条件：

```text
清理页显示非第一张照片
右侧（上一张方向）存在照片
```

操作步骤：

```text
1. 向右滑过阈值，切换到上一张
2. 观察目标照片渲染
```

预期结果：

```text
目标照片稳定显示，不出现先显示再退回灰底的现象
切换完成后图片持续可见
```

***

### 用例：会话第一张和最后一张反向滑动仅回弹（P0 回归）

优先级：

```text
P0
```

前置条件：

```text
清理页会话包含两天以上的照片
```

操作步骤：

```text
1. 会话第一张时向右滑过阈值
2. 会话最后一张时向左滑过阈值
3. 停在某一天最后一张（不是会话最后一张）向左滑过阈值
```

预期结果：

```text
1、2：照片按阻尼跟手，露出「第一张 / 最后一张」提示，松手弹回原位，不越界
1、2：不切换到不存在的照片，不崩溃，当前显示的照片不变
3：不加阻尼，直接翻到下一天
```

***

### 用例：安卓确认压缩后启动前台服务

在 Android 15 或更新版本用 release 包，从清理页和照片多选栏分别压缩一条本地测试视频。点「开始压缩」后应留在 App 内并显示进度。`adb shell dumpsys activity services com.winters.cleanphotos` 应显示 `VideoCompressService` 作为前台服务运行，类型为 `mediaProcessing`（`0x00002000`）。完成后成品应可见，前台服务应退出。Android 14 同样验收，服务类型应为 `dataSync`（`0x00000001`）。允许和拒绝通知权限均应完成压缩。

### 用例：安卓保留 HDR 动态范围

用 4K 杜比视界 8.4 样片打开压缩托盘，检查提示与设备能力一致。高清档完成后用 ffprobe 检查编码尺寸、10-bit、BT.2020 和 HLG 传递函数。杜比视界成品还须包含 8.4 配置和 RPU。只有 HLG 编码可用时，成品应为 HLG HDR。无法保留 HDR 时，该条保留原片，垃圾桶和媒体库均无新增项。批量混选时，其余可压缩项继续执行。

## 6 撤回测试用例

### 用例：收藏后撤回

优先级：

```text
P0
```

前置条件：

```text
photo_1 已通过向上滑动收藏
undo.type = Favorite，还没过 4 秒
```

操作步骤：

```text
1. 点击撤回胶囊的「撤回」
2. 调用 onUndo(undo.seq)
3. 等待队列执行完
4. 另做一次收藏，过了 4 秒截止时间再调用 onUndo
```

预期结果：

```text
onUndo 返回 photo_1 的页 key
RemoveFavoritePhotoUseCase 被调用（经 UndoPhotoActionUseCase）
App 内收藏状态被取消
photo_1 插回会话原位置
currentKey 切回 photo_1
undo 被清空
撤回胶囊收起
过了截止时间的 onUndo 不执行
```

***

### 用例：移动到 App 内垃圾桶后撤回

优先级：

```text
P0
```

前置条件：

```text
photo_1 已通过向上滑动移动到 App 内垃圾桶
undo.type = MoveToTrash，还没过 4 秒
```

操作步骤：

```text
1. 点击撤回胶囊的「撤回」
2. 调用 onUndo(undo.seq)
3. 等待队列执行完
```

预期结果：

```text
onUndo 返回 photo_1 的页 key
RestorePhotoFromTrashUseCase 被调用（经 UndoPhotoActionUseCase）
App 内垃圾桶中 photo_1 条目被移除
photo_1 插回会话原位置
currentKey 切回 photo_1
undo 被清空
撤回胶囊收起
撤回直接返回 Success，不需要系统授权
```

***

### ~~用例：撤回收藏需要系统授权后成功~~（已移除）

> **移除原因**：撤回收藏现在只需删除 App 内收藏登记，`RemoveFavoritePhotoUseCase` 直接返回 `Success`，不存在系统授权分支。

***

### ~~用例：撤回移动到垃圾桶需要系统授权后成功~~（已移除）

> **移除原因**：App 内垃圾桶的撤回（restoreFromTrash）只需从 DataStore 删除条目，不需要系统授权，直接返回 Success。

***

### ~~用例：用户取消撤回时的系统授权保留队列~~（已移除）

> **移除原因**：撤回收藏和撤回垃圾桶恢复都已改为纯 App 内状态写入，不存在撤回阶段的系统授权取消场景。

***

### 用例：撤回失败不破坏当前队列

优先级：

```text
P0
```

前置条件：

```text
undo 存在
撤回用例返回失败
```

操作步骤：

```text
1. 调用 onUndo(undo.seq)
2. 等待队列执行完
```

预期结果：

```text
点撤回当下照片先回到原位
写入失败后这张照片重新移出会话，保持撤回前的处理结果
当前页停在这张时切到它后面的那一页
其他照片和顺序不被错误修改
显示撤回失败提示
```

***

## 7 手势与 UI 测试用例

手势阈值（`core/design/Motion.kt` 的 `GestureTokens`）：

```text
垂直阈值：120dp，横屏按屏幕短边计算
垂直甩动：速度超过 1000dp/s，且位移至少 24dp
水平阈值：屏幕宽度 12%，最小 48dp，最大 96dp
水平甩动：速度超过 600dp/s
方向锁定：越过 touch slop 后，主轴位移至少是另一轴的 1.2 倍
```

### 用例：未达到阈值时照片回弹

优先级：

```text
P1
```

前置条件：

```text
清理页显示 photo_1
```

操作步骤：

```text
1. 模拟向上拖动，但距离小于垂直阈值
2. 松手
```

预期结果：

```text
不触发收藏
照片回到中心
不显示撤回胶囊
```

***

### 用例：达到向上阈值时触发收藏

优先级：

```text
P0
```

前置条件：

```text
清理页显示 photo_1
```

操作步骤：

```text
1. 模拟向上拖动超过垂直阈值
2. 松手
```

预期结果：

```text
触发 onSwipeUp
照片向上飞出
显示下一张照片
```

***

### 用例：达到向下阈值时触发移动到垃圾桶

优先级：

```text
P0
```

前置条件：

```text
清理页显示 photo_1
```

操作步骤：

```text
1. 模拟向下拖动超过垂直阈值
2. 松手
```

预期结果：

```text
触发 onSwipeDown
照片向下飞出
显示下一张照片
```

***

### 用例：达到水平阈值时只切换照片

优先级：

```text
P0
```

前置条件：

```text
清理页显示 photo_1
photo_2 存在
```

操作步骤：

```text
1. 模拟左滑超过水平阈值
2. 松手
```

预期结果：

```text
翻页落定后触发 onPageSettled(photo_2 的页 key)
显示 photo_2
不触发 onSwipeUp
不触发 onSwipeDown
不显示撤回胶囊
```

***

### 用例：斜向滑动按主方向锁定

优先级：

```text
P1
```

前置条件：

```text
清理页显示 photo_1
```

操作步骤：

```text
1. 模拟水平位移明显大于垂直位移的斜向滑动
2. 模拟垂直位移明显大于水平位移的斜向滑动
```

预期结果：

```text
水平主导时只触发照片切换
垂直主导时只触发清理动作
不会一次手势同时触发切换和清理
```

***

### 用例：照片保持原始宽高比

优先级：

```text
P1
```

前置条件：

```text
存在横图、竖图、方图三类测试照片
```

检查点：

```text
照片不被拉伸变形
横图、竖图、方图均按原始比例显示
图片使用完整显示策略
没铺满的地方是同一张照片的模糊环境光（API 31 以下为暗房底色）
```

***

### 用例：上滑 / 下滑提示

优先级：

```text
P1
```

前置条件：

```text
清理页已渲染
```

检查点：

```text
静止时不显示方向提示，也没有任何手势说明字
上滑未过阈值：顶部 32dp 空心细线圆 + 垃圾桶图标，没有任何文字
圆的描边进度 = 拖动距离 / 阈值
上滑过阈值：同一圆心弹出 56dp 实心相纸白圆 + 暗色垃圾桶图标（1.14 过冲 pop + 触感），没有任何文字
拖回阈值内原路退回
下滑：底部底片袋托盘上方没有名签和提示文字；命中格上浮，过阈值再多抬一点、描边提亮
下滑托盘里未选中的牛皮纸袋露出的白边小相片完整，顶边不被切；选中格上浮后也不被托盘顶边切
402pt / 360dp 宽屏上托盘 5 格都在屏内，「更多」完整，每格同宽（`ReviewDockGeometryTest`、`ReviewDockRulesTests`）
底部光：命中「收藏」琥珀、相册暖褐、「取消收藏」「更多」中性；面板里「取消收藏」的勾是相纸白
松手收进底片袋：托盘停在命中格，底部胶囊等飞完才回来；照片缩成白边小相纸落进那一格的袋口（相册）或在格子里收小淡出（收藏 / 取消收藏），没铺满时环境光原地淡掉，不出现整页缩成色块
收藏的琥珀余影紧跟主体、沿同一条路径，不像旁边另一张照片
从底片袋撤回：从那只袋子的袋口飞回，起始大小与袋口小相纸一致
会话最后一张放进相册：飞入播完换成「这一批整理完了」，撤回条还在；到期才退回网格
当天进度条：移走、取消收藏两格叠在暗房底上能看清
上下滑全程不出现红色或警示色
```

***

### 用例：撤回胶囊样式正确

优先级：

```text
P1
```

前置条件：

```text
完成一次有效操作
```

检查点：

```text
56dp 玻璃胶囊（#1A1816 78%），左侧 40dp 圆形照片小样
主文案 14sp 500，副文案 11sp dim
右侧相纸白「撤回」按钮
底部 2dp 细线 4 秒倒计时，到时自动收起
移到垃圾桶时小样去色压暗，描边和倒计时为中性灰；收藏时为琥珀
```

***

## 7.1 收藏页顶栏

### 用例：收藏页顶栏单位与琥珀点

优先级：

```text
P1
```

检查点：

```text
没有小标题
大号张数后的单位：中文「张」，英文 1 张为 favorite、其余 favorites
非空时琥珀点在单位后面，左距 6dp，大小与光晕不变
空状态不显示琥珀点
右侧没有按钮
```

***

## 8 垃圾桶页测试用例

### 用例：垃圾桶页加载 App 内垃圾桶照片成功

优先级：

```text
P1
```

前置条件：

```text
FakePhotoRepository 的垃圾桶照片流返回照片（来自 App 内垃圾桶）
```

操作步骤：

```text
1. 创建 TrashViewModel
2. 加载垃圾桶页
```

预期结果：

```text
photos 不为空
isLoading 最终为 false
errorMessage 为空
```

***

### 用例：垃圾桶为空

优先级：

```text
P1
```

前置条件：

```text
FakePhotoRepository 的垃圾桶照片流返回空列表
```

操作步骤：

```text
1. 加载垃圾桶页
```

预期结果：

```text
显示空状态
页面不崩溃
「清空后可释放」卡片不出现，天数副文字也不出现
```

***

### 用例：最早一张已放天数

优先级：

```text
P1
```

前置条件：

```text
TrashOldestDays.wholeDays(movedAt, now)
一天按 24 小时，与 TrashReminderRules.AGE_THRESHOLD_MS 同一把尺子
```

操作步骤：

```text
1. 垃圾桶没有移入时间
2. 最早一张距现在正好 30 天
3. 最早一张距现在差 1 毫秒不满 30 天
4. 最早一张超过 30 天（另有较新的照片）
```

预期结果：

```text
1. 返回 null，卡片副文字保持 free_sub
2. 返回 30，副文字为「最早一张已放 30 天」/ “Oldest item: 30 days in trash”
3. 返回 null，副文字保持 free_sub
4. 返回已放的整天数（取最早一张），英文 N 用 day / days
没有间隔，没有关闭按钮
```

***

### 用例：垃圾桶顶栏与多选栏

优先级：

```text
P1
```

检查点：

```text
没有小标题
大号张数后的单位：中文「张」，英文 1 张为 item、其余 items
多选栏高度与顶栏相同（状态栏下 56dp），底对齐
英文单位不截断
```

iOS `TrashDissolveRecordUITests.testLongPressSelectionAndClearTrash` 使用专用模拟器中的测试照片。顶栏进入多选时选中 0 项，「移出垃圾桶」可读且禁用。取消后长按第一格选中该项，点第二格加入选择，清空入口隐藏。取消多选后验证 App 内取消删除保留照片，再通过系统确认完成删除，检查空状态和累计释放大小。

***

### 用例：从 App 内垃圾桶恢复照片成功

优先级：

```text
P0
```

前置条件：

```text
App 内垃圾桶中存在 photo_1
RestorePhotoFromTrashUseCase 成功（从 DataStore 删除条目，直接返回 Success）
```

操作步骤：

```text
1. 点击恢复 photo_1
2. 等待操作完成
```

预期结果：

```text
RestorePhotoFromTrashUseCase 被调用
App 内垃圾桶中 photo_1 条目被移除
photo_1 从垃圾桶列表移除
显示恢复成功提示
无需系统授权
```

***

### 用例：从 App 内垃圾桶恢复照片失败

优先级：

```text
P0
```

前置条件：

```text
RestorePhotoFromTrashUseCase 返回失败（例如 DataStore 写入失败）
```

操作步骤：

```text
1. 点击恢复 photo_1
```

预期结果：

```text
photo_1 仍保留在垃圾桶列表
App 内垃圾桶中 photo_1 条目未被移除
显示恢复失败提示
页面不崩溃
```

***

### 用例：垃圾桶预览模式 - 点击进入预览

优先级：

```text
P0
```

前置条件：

```text
垃圾桶页 Grid 模式显示 photo_1、photo_2、photo_3
```

操作步骤：

```text
1. 点击 photo_1 缩略图
2. 收集 TrashUiState
```

预期结果：

```text
screenMode 切换为 Preview
previewPhotoId 等于 photo_1.id
显示 photo_1 大图预览
```

***

### 用例：垃圾桶预览模式 - 左右切换照片

优先级：

```text
P1
```

前置条件：

```text
垃圾桶页 Preview 模式显示 photo_1
照片列表为 [photo_1, photo_2, photo_3]
使用 PhotoPager + HorizontalSwipeState
```

操作步骤：

```text
1. 左滑切换到下一张
2. 右滑切换到上一张
```

预期结果：

```text
左滑后 previewPhotoId 切换到 photo_2.id
右滑后 previewPhotoId 切换回 photo_1.id
首尾照片滑动到边界时有橡皮筋回弹效果
横滑拖动中当前页和进入页同时可见，进入页 zIndex 高于当前页
```

***

### 用例：垃圾桶预览模式 - 恢复后自动切换

优先级：

```text
P0
```

前置条件：

```text
垃圾桶页 Preview 模式显示 photo_1
照片列表为 [photo_1, photo_2, photo_3]
RestorePhotosFromTrashUseCase 成功
```

操作步骤：

```text
1. 在预览模式点击恢复 photo_1
2. 等待操作完成
```

预期结果：

```text
photo_1 从垃圾桶列表移除
恢复前快照当前列表和索引，基于快照计算目标照片
previewPhotoId 自动切换到 photo_2.id（原下一张）
仍保持 Preview 模式
```

***

### 用例：垃圾桶预览模式 - 最后一张恢复后退出预览

优先级：

```text
P0
```

前置条件：

```text
垃圾桶页 Preview 模式显示 photo_1
照片列表仅剩 [photo_1]
RestorePhotosFromTrashUseCase 成功
```

操作步骤：

```text
1. 在预览模式点击恢复 photo_1
2. 等待操作完成
```

预期结果：

```text
photo_1 从垃圾桶列表移除
photos 为空
screenMode 切换回 Grid
显示垃圾桶空状态
```

***

### 用例：垃圾桶预览模式 - 恢复中间张后切到原下一张（回归）

优先级：

```text
P0
```

前置条件：

```text
垃圾桶页 Preview 模式显示 photo_2（中间张）
照片列表为 [photo_1, photo_2, photo_3]
RestorePhotoFromTrashUseCase 成功
```

操作步骤：

```text
1. 点击恢复 photo_2
2. 等待操作完成
```

预期结果：

```text
photo_2 从垃圾桶列表移除
基于恢复前快照：索引 1 恢复后，原下一张是 photo_3
previewPhotoId 切换到 photo_3.id
不闪退
```

***

### 用例：垃圾桶预览模式 - 恢复最后张后切到新最后张（回归）

优先级：

```text
P0
```

前置条件：

```text
垃圾桶页 Preview 模式显示 photo_3（最后一张）
照片列表为 [photo_1, photo_2, photo_3]
RestorePhotoFromTrashUseCase 成功
```

操作步骤：

```text
1. 点击恢复 photo_3
2. 等待操作完成
```

预期结果：

```text
photo_3 从垃圾桶列表移除
基于恢复前快照：索引 2 已是最后一张，显示新的最后一张 photo_2
previewPhotoId 切换到 photo_2.id
不闪退
```

***

### 用例：垃圾桶预览模式 - 恢复成功时 Flow 先更新也不闪退（回归）

优先级：

```text
P0
```

前置条件：

```text
垃圾桶页 Preview 模式显示 photo_2（中间张）
照片列表为 [photo_1, photo_2, photo_3]
RestorePhotoFromTrashUseCase 成功
observeTrashedPhotos Flow 可能在 refreshPhotoLists 前后发出更新
```

操作步骤：

```text
1. 点击恢复 photo_2
2. 模拟 Flow 在恢复成功后、目标计算前发出更新
3. 等待操作完成
```

预期结果：

```text
恢复后 previewPhotoId 基于恢复前快照计算，不受 Flow 更新影响
不出现 indexOfFirst == -1 导致闪退
previewPhotoId 切换到正确目标照片
```

***

### 用例：垃圾桶多选模式 - 选中与取消

优先级：

```text
P1
```

前置条件：

```text
垃圾桶页 Grid 模式显示 photo_1、photo_2、photo_3
```

操作步骤：

```text
1. 进入多选模式
2. 点击 photo_1 选中
3. 点击 photo_2 选中
4. 再次点击 photo_1 取消选中
```

预期结果：

```text
进入多选模式后 screenMode 为 Selection
选中 photo_1 后 selectedPhotoIds 包含 photo_1.id
选中 photo_2 后 selectedPhotoIds 包含 photo_1.id 和 photo_2.id
取消 photo_1 后 selectedPhotoIds 仅包含 photo_2.id
```

***

### 用例：垃圾桶多选模式 - 批量恢复

优先级：

```text
P0
```

前置条件：

```text
垃圾桶页 Selection 模式
selectedPhotoIds 包含 photo_1.id 和 photo_2.id
RestorePhotosFromTrashUseCase 成功
```

操作步骤：

```text
1. 点击批量恢复按钮
2. 等待操作完成
```

预期结果：

```text
RestorePhotosFromTrashUseCase 被调用，参数包含 photo_1 和 photo_2
photo_1 和 photo_2 从垃圾桶列表移除
selectedPhotoIds 清空
screenMode 切换回 Grid
显示恢复成功提示
```

***

### 用例：垃圾桶多选模式 - count 为 0 时禁用操作

优先级：

```text
P1
```

前置条件：

```text
垃圾桶页 Selection 模式
selectedPhotoIds 为空
```

操作步骤：

```text
1. 检查批量恢复按钮状态
```

预期结果：

```text
批量恢复按钮不可点击（disabled）
不触发任何恢复操作
```

***

### 用例：垃圾桶清空 - 打开确认框

优先级：

```text
P0
```

前置条件：

```text
垃圾桶中存在 photo_1、photo_2
```

操作步骤：

```text
1. 点击清空垃圾桶按钮
2. 收集 TrashUiState
```

预期结果：

```text
showEmptyTrashConfirmDialog 为 true
显示确认弹窗
标题「永久删除 2 张照片？」
正文「会释放 X。删除后无法撤回，系统还会再请求一次授权。」
左侧「取消」相纸白文字按钮，右侧「删除」实心删除红胶囊
```

***

### 用例：垃圾桶清空 - 取消确认

优先级：

```text
P0
```

前置条件：

```text
showEmptyTrashConfirmDialog 为 true
```

操作步骤：

```text
1. 点击确认弹窗的取消按钮
```

预期结果：

```text
showEmptyTrashConfirmDialog 为 false
确认弹窗关闭
照片列表不变
不触发删除操作
```

***

### 用例：垃圾桶清空 - 确认清空

优先级：

```text
P0
```

前置条件：

```text
垃圾桶中存在 photo_1、photo_2
showEmptyTrashConfirmDialog 为 true
DeletePhotosPermanentlyUseCase 成功
```

操作步骤：

```text
1. 点击确认弹窗的确认按钮
2. 等待操作完成
```

预期结果：

```text
DeletePhotosPermanentlyUseCase 被调用，参数包含全部垃圾桶照片
photos 为空
showEmptyTrashConfirmDialog 为 false
显示清空成功提示
显示垃圾桶空状态
total_freed_bytes 增加本次确认消失照片的 size 之和（null 记 0）
空状态在累计大于 0 时显示「累计已释放 X」，且包含这一次
```

***

### 用例：累计已释放只计确认消失的照片

优先级：

```text
P0
```

前置条件：

```text
垃圾桶中有若干照片，部分 size 为 null
```

操作步骤：

```text
1. 清空垃圾桶
2. 刷新后只有一部分照片从垃圾桶消失
```

预期结果：

```text
total_freed_bytes 只增加已消失照片的 size 之和，null 记 0
合计为 0 时不写入
刷新后没有照片消失时不写入
进程重建后收到授权结果、没有删除前快照时不写入
累计为 0 时空状态不显示「累计已释放」
```

***

### 用例：用户取消系统授权静默处理（仅永久删除）

优先级：

```text
P0
```

前置条件：

```text
垃圾桶中存在 photo_1
操作为永久删除，返回 NeedSystemApproval
用户在系统授权页取消
注意：App 内垃圾桶的恢复操作不再触发系统授权，此场景仅适用于永久删除
```

操作步骤：

```text
1. 触发需要系统授权的永久删除操作
2. 回传授权取消结果
```

预期结果：

```text
不显示错误提示弹窗
不显示 Toast
照片列表不变
isProcessingAction 最终为 false
页面保持当前状态，不崩溃
```

***

## 9 AppTrashStateDataSource 测试用例

### 用例：编码条目格式正确

优先级：

```text
P1
```

操作步骤：

```text
1. 调用 upsertEntry(photoId=123, movedToTrashAt=1700000000000, wasFavorited=true, favoritedAt=1690000000000)
2. 调用 upsertEntry(photoId=456, movedToTrashAt=1700000000000)
3. 读取 app_trash_entries 原始字符串
```

预期结果：

```text
photoId=123 写成 "123,1700000000000,true,1690000000000"
photoId=456 写成 "456,1700000000000,false,-"
四段用逗号分隔，favoritedAt 为 null 时写 -
```

***

### 用例：解析合法条目

优先级：

```text
P1
```

操作步骤：

```text
1. 解析 "123,1700000000000"（旧的 2 段格式）
2. 解析 "123,1700000000000,true"
3. 解析 "123,1700000000000,true,1690000000000"
4. 解析 "123,1700000000000,false,-"
```

预期结果：

```text
1. AppTrashEntry(photoId=123, movedToTrashAt=1700000000000)，wasFavorited=false，favoritedAt=null
2. wasFavorited=true，favoritedAt=null
3. wasFavorited=true，favoritedAt=1690000000000
4. wasFavorited=false，favoritedAt=null
```

***

### 用例：解析非法条目直接抛错

优先级：

```text
P1
```

操作步骤：

```text
1. 解析 "abc,1700000000000"
2. 解析 "123"
3. 解析 "123,abc"
4. 解析 ""
5. 解析 "123,1700000000000,yes"
6. 解析 "123,1700000000000,true,abc"
7. 解析 "1,2,true,3,4"
```

预期结果：

```text
每个都抛出 IllegalArgumentException
不静默容错
错误信息包含原始值以便排查
```

***

### 用例：upsert 新增条目

优先级：

```text
P0
```

前置条件：

```text
DataStore 中无任何条目
```

操作步骤：

```text
1. 调用 upsertEntry(photoId=123, movedToTrashAt=1700000000000)
2. 收集 observeEntries()
```

预期结果：

```text
返回列表包含 AppTrashEntry(photoId=123, movedToTrashAt=1700000000000)
```

***

### 用例：upsert 同一 photoId 覆盖旧值

优先级：

```text
P0
```

前置条件：

```text
DataStore 中已存在 photoId=123 的条目，movedToTrashAt=1700000000000
```

操作步骤：

```text
1. 调用 upsertEntry(photoId=123, movedToTrashAt=1700000009999)
2. 收集 observeEntries()
```

预期结果：

```text
返回列表仅包含一条 photoId=123 的条目
movedToTrashAt 更新为 1700000009999
不出现重复条目
```

***

### 用例：upsert 不同 photoId 各自独立

优先级：

```text
P1
```

前置条件：

```text
DataStore 中已存在 photoId=123 的条目
```

操作步骤：

```text
1. 调用 upsertEntry(photoId=456, movedToTrashAt=1700000010000)
2. 收集 observeEntries()
```

预期结果：

```text
返回列表包含两条条目
photoId=123 条目不受影响
按 movedToTrashAt 倒序排列
```

***

### 用例：removeIn 删除单条

优先级：

```text
P0
```

前置条件：

```text
DataStore 中存在 photoId=123 和 photoId=456 的条目
```

操作步骤：

```text
1. 在一次 edit 里调用 removeIn(photoIds=setOf(123))
2. 收集 observeEntries()
```

预期结果：

```text
photoId=123 的条目被移除
photoId=456 的条目保留
```

***

### 用例：removeIn 删除不存在的 photoId 无副作用

优先级：

```text
P1
```

前置条件：

```text
DataStore 中存在 photoId=123 的条目
```

操作步骤：

```text
1. 在一次 edit 里调用 removeIn(photoIds=setOf(999))
2. 收集 observeEntries()
```

预期结果：

```text
photoId=123 的条目不受影响
不抛错
```

***

### 用例：removeIn 批量删除

优先级：

```text
P0
```

前置条件：

```text
DataStore 中存在 photoId=123、456、789 的条目
```

操作步骤：

```text
1. 在一次 edit 里调用 removeIn(photoIds=setOf(123, 456))
2. 收集 observeEntries()
```

预期结果：

```text
photoId=123 和 456 的条目被移除
photoId=789 的条目保留
```

***

### 用例：removeIn 空集合不操作

优先级：

```text
P1
```

前置条件：

```text
DataStore 中存在 photoId=123 的条目
```

操作步骤：

```text
1. 在一次 edit 里调用 removeIn(photoIds=emptySet())
2. 收集 observeEntries()
```

预期结果：

```text
photoId=123 的条目不受影响
不改写 app_trash_entries
```

***

### 用例：removeMissingIn 清理失效条目

优先级：

```text
P0
```

前置条件：

```text
DataStore 中存在 photoId=123、456、789 的条目
```

操作步骤：

```text
1. 在一次 edit 里调用 removeMissingIn(existingPhotoIds=setOf(123, 789))
2. 收集 observeEntries()
```

预期结果：

```text
photoId=456 的条目被移除（不在 existingPhotoIds 中）
photoId=123 和 789 的条目保留
```

***

### 用例：removeMissingIn 全部有效时不变

优先级：

```text
P1
```

前置条件：

```text
DataStore 中存在 photoId=123、456 的条目
```

操作步骤：

```text
1. 在一次 edit 里调用 removeMissingIn(existingPhotoIds=setOf(123, 456))
2. 收集 observeEntries()
```

预期结果：

```text
所有条目保留
列表不变
```

***

## 10 StartReviewSessionUseCase 测试用例（sortOrder / filterMode）

### 用例：使用 NewestFirst 排序启动会话

优先级：

```text
P0
```

前置条件：

```text
照片列表包含 photo_1（2024-05-20）、photo_2（2024-05-19）、photo_3（2024-05-18）
startPhotoId = photo_1.id
sortOrder = NewestFirst
filterMode = AllPhotos
```

操作步骤：

```text
1. 调用 StartReviewSessionUseCase(startPhotoId, NewestFirst, AllPhotos, AllPhotos)
```

预期结果：

```text
返回 ReviewSession
photos 按 NewestFirst 排序（photo_1 → photo_2 → photo_3）
currentIndex 指向 photo_1
totalCount = 3
```

***

### 用例：使用 OldestFirst 排序启动会话

优先级：

```text
P1
```

前置条件：

```text
照片列表包含 photo_1（2024-05-20）、photo_2（2024-05-19）、photo_3（2024-05-18）
startPhotoId = photo_3.id
sortOrder = OldestFirst
filterMode = AllPhotos
```

操作步骤：

```text
1. 调用 StartReviewSessionUseCase(startPhotoId, OldestFirst, AllPhotos, AllPhotos)
```

预期结果：

```text
返回 ReviewSession
photos 按 OldestFirst 排序（photo_3 → photo_2 → photo_1）
currentIndex = 0
```

***

### 用例：使用 unseenOnly 启动会话

优先级：

```text
P1
```

前置条件：

```text
照片列表包含 photo_1（未看过）、photo_2（已看过）、photo_3（未看过）
startPhotoId = photo_1.id
sortOrder = NewestFirst
filterMode = AllPhotos
unseenOnly = true
```

操作步骤：

```text
1. 调用 StartReviewSessionUseCase(startPhotoId, NewestFirst, AllPhotos, AllPhotos, unseenOnly = true)
```

预期结果：

```text
返回 ReviewSession
photos 仅包含 photo_1 和 photo_3
photo_2 被过滤掉
currentIndex = 0
totalCount = 2
```

***

### 用例：智能筛选下会话只含筛选结果

优先级：

```text
P1
```

前置条件：

```text
AllPhotos 列表含一张截图、一张普通照片、一张达到 10 MB 的视频
Favorites 列表含这三张
```

操作步骤：

```text
1. scope = AllPhotos，filterMode = Screenshots，从截图启动
2. scope = AllPhotos，filterMode = LargeFiles，从该视频启动
3. scope = Favorites，filterMode = Screenshots，从普通照片启动
4. scope = AllPhotos，filterMode = OnThisDay，列表里只有往年同月日的照片（含一条视频），从其中一张启动
```

预期结果：

```text
AllPhotos 会话的 photos 只有该筛选的命中项，currentIndex 指向起点
Favorites 会话跳过过滤，三张都在
OnThisDay 会话的 photos 只有往年同月日的命中项
```

***

### 用例：startPhotoId 被「只看没看过」滤掉时落到最近的未看照片

优先级：

```text
P0
```

前置条件：

```text
照片按 NewestFirst 为 photo_1（未看过）、photo_2（已看过）、photo_3（未看过）
sortOrder = NewestFirst
filterMode = AllPhotos
unseenOnly = true
```

操作步骤：

```text
1. startPhotoId = photo_2.id，调用 StartReviewSessionUseCase(startPhotoId, NewestFirst, AllPhotos, AllPhotos, unseenOnly = true)
2. 去掉 photo_3 后再调用一次
```

预期结果：

```text
1. photos 为 photo_1、photo_3，currentIndex 指向 photo_3（排序后 photo_2 后面最近的一张未看）
2. photos 只有 photo_1，currentIndex 指向它（后面没有未看时取前面最近的一张）
两次都不抛错
```

***

### 用例：startPhotoId 在 App 内垃圾桶中时不在列表中

优先级：

```text
P0
```

前置条件：

```text
照片列表包含 photo_1、photo_2、photo_3
photo_1 已在 App 内垃圾桶中
observeAllPhotos 返回的列表不包含 photo_1
startPhotoId = photo_1.id
```

操作步骤：

```text
1. 调用 StartReviewSessionUseCase(startPhotoId, NewestFirst, AllPhotos, AllPhotos)
```

预期结果：

```text
抛出 IllegalStateException
错误信息包含 photoId、scope、sortOrder、filterMode、unseenOnly、listSize
因为 photo_1 已被 PhotoRepository 过滤掉，不在排序后的列表中
```

***

## 11 PhotoRepository App 内垃圾桶过滤测试用例

### 用例：observeAllPhotos 排除 App 内垃圾桶条目

优先级：

```text
P0
```

前置条件：

```text
MediaStore 照片包含 photo_1、photo_2、photo_3
AppTrashStateDataSource 中存在 photo_2 的条目
```

操作步骤：

```text
1. 收集 observeAllPhotos()
```

预期结果：

```text
返回列表包含 photo_1 和 photo_3
photo_2 被过滤掉
```

***

### 用例：observeAllPhotos 垃圾桶为空时返回全部照片

优先级：

```text
P1
```

前置条件：

```text
MediaStore 照片包含 photo_1、photo_2、photo_3
AppTrashStateDataSource 无任何条目
```

操作步骤：

```text
1. 收集 observeAllPhotos()
```

预期结果：

```text
返回列表包含全部 3 张照片
不过滤任何照片
```

***

### 用例：observeTrashedPhotos 返回 App 内垃圾桶中的照片

优先级：

```text
P0
```

前置条件：

```text
MediaStore 照片包含 photo_1、photo_2、photo_3
AppTrashStateDataSource 中存在 photo_2 和 photo_3 的条目
photo_2.movedToTrashAt > photo_3.movedToTrashAt
```

操作步骤：

```text
1. 收集 observeTrashedPhotos()
```

预期结果：

```text
返回列表包含 photo_2 和 photo_3
按 movedToTrashAt 倒序排列（photo_2 在前）
```

***

### 用例：observeTrashedPhotos 条目对应的 MediaStore 照片不存在时跳过

优先级：

```text
P1
```

前置条件：

```text
MediaStore 照片包含 photo_1
AppTrashStateDataSource 中存在 photo_1 和 photo_999（不存在）的条目
```

操作步骤：

```text
1. 收集 observeTrashedPhotos()
```

预期结果：

```text
返回列表仅包含 photo_1
photo_999 被跳过（MediaStore 中不存在）
```

***

### 用例：refreshPhotos 后自动清理失效条目

优先级：

```text
P0
```

前置条件：

```text
MediaStore 当前照片包含 photo_1、photo_2
AppTrashStateDataSource 中存在 photo_1、photo_3（已被外部删除）的条目
```

操作步骤：

```text
1. 调用 refreshPhotos()
2. 收集 AppTrashStateDataSource.observeEntries()
```

预期结果：

```text
photo_3 的条目被移除（不在 MediaStore 中）
photo_1 的条目保留
```

***

## 12 权限测试用例

### 用例：Android 13 及以上请求图片权限

优先级：

```text
P0
```

前置条件：

```text
设备版本 Android 13 或以上
```

预期结果：

```text
请求 READ_MEDIA_IMAGES 和 READ_MEDIA_VIDEO
Android 14+ 再请求 READ_MEDIA_VISUAL_USER_SELECTED
不请求 READ_EXTERNAL_STORAGE
```

***

### 用例：Android 12 及以下请求读取权限

优先级：

```text
P0
```

前置条件：

```text
设备版本 Android 12 或以下
```

预期结果：

```text
请求 READ_EXTERNAL_STORAGE
```

***

### 用例：已有图片权限、缺少视频权限

优先级：

```text
P0
```

前置条件：

```text
Android 13+
已授予 READ_MEDIA_IMAGES
未授予 READ_MEDIA_VIDEO
冷启动后进入照片页
```

预期结果：

```text
进入照片页时请求一次 READ_MEDIA_VIDEO
拒绝后照片仍可浏览、收藏、移入垃圾桶
本次不按「图库里已不存在」清理收藏 / 看过 / 垃圾桶（查询不含视频）
同一进程内再次进入照片页不再请求
下次冷启动再请求一次；系统拒绝两次后不再弹窗
```

***

### 用例：用户拒绝权限

优先级：

```text
P0
```

前置条件：

```text
用户拒绝相册权限
```

预期结果：

```text
不查询照片
显示权限引导
页面不崩溃
```

***

### 用例：用户授权后刷新照片

优先级：

```text
P0
```

前置条件：

```text
用户从未授权变为已授权
```

预期结果：

```text
自动或手动刷新照片列表
首页显示照片内容
```

***

## 13 DataStore 测试用例

### 用例：默认未看过教学

优先级：

```text
P0
```

前置条件：

```text
DataStore 中不存在 has_seen_review_tutorial
```

预期结果：

```text
observeHasSeenReviewTutorial 返回 false
```

***

### 用例：保存已看过教学

优先级：

```text
P0
```

操作步骤：

```text
1. 调用 setHasSeenReviewTutorial(true)
2. 再次读取状态
```

预期结果：

```text
observeHasSeenReviewTutorial 返回 true
```

***

### 用例：教学完成后不再显示

优先级：

```text
P0
```

操作步骤：

```text
1. 首次进入清理页
2. 完成一次有效滑动
3. 退出清理页
4. 再次进入清理页
```

预期结果：

```text
第一次进入 showTutorial 为 true
完成有效滑动后写入 true
再次进入 showTutorial 为 false
```

***

### 用例：累计释放字节默认 0 且只增

优先级：

```text
P0
```

前置条件：

```text
DataStore 中不存在 total_freed_bytes
```

操作步骤：

```text
1. 读取 observeTotalFreedBytes
2. 调用 addFreedBytes 两次（每次 bytes > 0）
3. 再次读取
```

预期结果：

```text
默认返回 0
两次累加后等于两次之和
bytes <= 0 直接失败
```

***

## 14 MediaStore 相关测试说明

MediaStore 行为受 Android 版本、设备厂商、权限状态影响较大，不能完全依赖单元测试。

### 单元测试策略

通过 Fake DataSource 模拟：

```text
查询成功
查询失败（主查询短暂失败会重试，成功则不报错；连续失败才向上抛，且不记成已加载。取消不重试）
首次迁移读取系统收藏状态成功（含当时在系统垃圾桶里的收藏；查询失败不标记完成，下次重试）
App 内收藏状态写入成功
App 内收藏状态写入失败
移动到 App 内垃圾桶成功（DataStore 写入）
移动到 App 内垃圾桶失败（DataStore 写入失败）
从 App 内垃圾桶恢复成功（DataStore 删除）
从 App 内垃圾桶恢复失败（DataStore 删除失败）
权限不足
永久删除需要系统授权
```

### 手动测试设备建议

至少覆盖：

```text
Android 13 及以上设备
Android 12 或以下设备
有大量照片的设备
照片数量为空的设备或模拟环境
存在云端照片占位的设备
存在截图、相机照片、下载图片的设备
```

### 必测场景

```text
读取系统照片
收藏照片后在 Favorites 页可见
撤回收藏后 Favorites 页移除
移动照片到 App 内垃圾桶（DataStore 写入，无需系统授权）
从 App 内垃圾桶恢复照片（DataStore 删除，无需系统授权）
权限被拒绝
权限重新授权
App 被切到后台后恢复
清空垃圾桶时触发系统永久删除（需要系统授权）
```

***

## 15 回归测试清单

每次修改以下模块后，必须执行回归测试：

```text
权限模块
MediaStore 查询模块
清理页手势模块
清理页左右翻页（ReviewStageStateTest、ReviewGestureMathTest 覆盖）
垃圾桶预览横滑（PhotoPagerLayoutTest 覆盖）
ReviewViewModel
撤回逻辑
DataStore 教学状态
App 内垃圾桶数据源（AppTrashStateDataSource）
垃圾桶恢复逻辑
导航参数
```

### 核心回归路径

```text
1. 打开 App
2. 授权相册权限
3. 首页显示照片
4. 点击照片进入清理页
5. 左右滑动切换照片
6. 向上滑动收藏
7. 到 Favorites 页确认照片可见
8. 点击撤回
9. 向上滑动移动到 App 内垃圾桶（DataStore 写入）
10. 点击撤回（DataStore 删除条目）
11. 再次向上滑动移动到 App 内垃圾桶
12. 进入垃圾桶页
13. 恢复照片（DataStore 删除条目，无需系统授权）
14. 返回首页
```

预期结果：

```text
全流程无崩溃
照片没有被永久删除（App 内垃圾桶为软删除，仅 DataStore 记录）
撤回逻辑正确
App 内收藏状态正确
首页、清理页、垃圾桶页状态一致
首页照片列表中不包含 App 内垃圾桶中的照片
```

***

## 16 测试完成标准

测试完成需要满足：

```text
P0 测试用例全部通过
P1 测试用例主要路径通过
核心 ViewModel 测试通过
核心 UseCase 测试通过
权限相关测试通过
撤回相关测试通过
快速连续滑动测试通过
操作失败路径测试通过
AppTrashStateDataSource 编码/解析/CRUD 测试通过
PhotoRepository App 内垃圾桶过滤测试通过
ReviewStageStateTest、ReviewGestureMathTest 清理页手势与翻页测试通过
PhotoPagerLayoutTest 垃圾桶预览横滑测试通过（边界页、过渡参数、位置连续性、任意图片比例）
无严重崩溃
无照片误删风险
```

如果以下任一问题存在，不能发布：

```text
照片被意外永久删除（App 内垃圾桶应为软删除，仅清空垃圾桶时才触发永久删除）
移动失败后照片没有回到会话原位置
撤回失败后队列错乱
快速连续滑动丢操作或重复处理
首次教学每次都出现
无权限状态下仍查询照片
App 在核心流程中崩溃
首页显示了已在 App 内垃圾桶中的照片
左右翻页时当前页或进入页不可见
翻页落定时位置跳动导致闪烁
```

***

## 17 垃圾桶提醒

照片页提醒整条链路已删除（胶囊、Observe / Mark UseCase、DataStore 读写、对应单测）。`TrashReminderRules` 只保留 `AGE_THRESHOLD_MS`（30 天），名字和数值不变，垃圾桶页使用。不再测大小阈值、7 天间隔或照片页胶囊。

***

## 18 照片页按范围分组

### 多选越过每天 8 张

- 「全部」一天 30 张：30 张都在 `photos` 里，`overflow` 为空，`selectableIds` 为 30。拖选和「全选」都是 30。批量移入垃圾桶传入这 30 张。
- 那年今天仍只露出 8 张。拖选只覆盖屏幕上露出的格子。没展开时不含 overflow；展开后可以拖到这些格子。收起不清除已选。
- 顶栏「已选 N」用 `selection.count`。
- 「全部 · 日期分组」顶部还有随机一天引导卡时进入多选：卡片留在原位，其下照片的滚动位置不变。多选中点卡片和关闭都不生效。退出多选后这两处恢复。引导已关闭时，进入多选本来就不会动这块高度。

### 按天展开

- 一天 14 张、已看 1–5、只看没看过，且 `capVisible` 为默认：`photos` 为前 8 张未看，`overflow` 为剩下的未看，`selectableIds` 为全部未看。`totalCount` / `seenCount` 仍按这一天没叠开关的池。`capVisible = false` 时 14 张都在 `photos`，`overflow` 为空。
- 按月、平铺的 `overflow` 为空。
- 不超过 8 张时不能展开。只有那年今天记展开的日期，同时只记一天；展开另一天时前一天收起。「全部」调用展开不改变记录。过滤后这一天不再超过 8 张，展开记录被清掉。离开照片页时 `onLeavePhotosPage` 清掉展开，并把「全部」的视图放回日期分组；截图等非按天范围调用展开不改变记录。
- 滚动：展开时如果视口顶上那一项前面的键没变，不滚动。纯收起且首个可见项在日期行之后，滚回日期行；日期行自己还在视口顶上时不滚。
- 吸附：顶栏偏移为 0 时，日期行贴在状态栏加顶栏高度；顶栏完全收起时贴在状态栏。日期行还在这条线下面时不叠。有下一天时吸顶行停在针上，不往上滑；下一天的顶边到了针就换成那一天，不把当前行推走。流里的日期行顶边一高于针线就藏掉，只留吸顶那一份。最后一张已经过了针、中间还隔着年份行时，不提前推走。没有下一天才跟着最后一张离开。最后一项的底边已经滚出视口、叠层会整行离开时不叠。

### 全部的视图和日期滑块

- 默认 `AllPhotosViewMode.DateGrouped`。切到沉浸后，排序重算和换范围都不改回。`onLeavePhotosPage` 改回日期分组。不写入 DataStore。
- 滑块的站按当前分组顺序。日期分组的锚是日期行的键，沉浸的锚是这一天第一张的 id。平铺（没有标题）没有站。
- 手指在轨道上的位置按天数均分：一天时永远是第一天；三天时 0、0.5、1 分别落到第 1、2、3 天。
- 拖动气泡一行带年份。中文「2024年8月3日」，月和日不补零；繁体同样用「年」「月」「日」。英文「Aug 3, 2024」。月、日在界面上各占两位，个位数靠右；英文月份短名占十二个月里最宽的空位。未知日期仍是整句现有文案。
- 没在拖时，拇指位置按列表项（下标 + 已滚过的比例）/（项数 − 1）。不满两项时停在顶上。
- 可滚动的「全部」列表在顶部短滑时，右侧应完整露出滑块。继续滚动或反向短滑时，轨道上沿保持在顶栏完全展开时的下沿。
- 锚点下标和网格项顺序一致：日期分组是年份行、日期行、照片；沉浸只有照片。找不到时是 0。
- 切到沉浸或切回日期分组时，停在切换前视口里第一张照片。这一帧只组合新视口附近的格子。预取窗按行号保留，日期行去掉之后行号会错位；不在换内容之前把滚动位置定到新下标，主线程会把中间的行全部组合出来。
- 吸顶候选是视口里碰得到的那些天，中间空着的天也算。年份键 `year-$year-$dayKey` 里的 dayKey 可以含 `-`。

### 排序与分组

- 大文件：先筛再按 `LargestFirst`（size 降序，相同按 dateTaken 降序）。非大文件和 size 为 null 的不进列表。菜单 `sortOrder` 保持用户所选；在这个范围里改菜单排序不改变网格顺序；切回全部后菜单排序生效。`reviewSortOrder` 为 `LargestFirst`。⋯ 菜单 `showsSortMenu == false`。
- 平铺：一组，键 `flat`，没有日期、没有年份、`SectionHeader.None`，不截断。
- 截图 / 聊天：按 `yyyy-MM` 分组，超过 8 张不截断。跨年出现年份分隔。已看 / 总数用未叠「只看没看过」的这一月。全选作用于这一月叠上开关之后的全部 id。
- 那年今天：仍按天，每年一组，每天最多露出 8 张，全选含没露出的。「全部」不截断，`photos` 与 `selectableIds` 相同。
- `FilterPhotosUseCase` 纯函数使用调用方传入的 `today`，不取 `LocalDate.now()`。`PhotoFilterRules.matches` 对 `AllPhotos` 一律命中。
- 从网格进入清理页时，会话照片顺序与各组 `selectableIds` 拼起来的顺序一致。那年今天被收起的也算在内，不只是露出的 8 张。「全部」没有被收起的。大文件用 `reviewSortOrder`（`LargestFirst`），不用菜单里留着的排序。`ShouldInsertDaySummaryUseCase` 在 `sortOrder == LargestFirst` 时不插小结，即使原来的四条件都满足。

### 空状态

`AllPhotosUiState.content`：加载（相似范围除外）→ 空列表上的错误 → 相似 → 全部看过了 → 范围为空 → 范围都看过 → 相册为空 → 网格。空列表上的错误先于相似、全部看过了、范围为空。全部看过了在分组非空时不看错误。网格在分组非空且不是上面几种时出现，错误可以同时非空。

### 范围刻度与左右滑

- 标签透明度：距离 0 为 1，0.5 为 0.725，1 为 0.45，2 及以上为 0.22。位置在相邻标签中心之间线性，滑出两端按相邻中心的间距外推。热区至少 48dp 宽。
- 选中文字的中心落在视口中心：位移是视口中心减去该进度的文字中心。短线固定在行正中。两端渐隐始终画。
- 手指向左拖刻度，页进度增加。点在文字热区里选中对应项，点在外面不选。
- ViewModel 只预算相邻页：当前是全部时 `pages` 只有全部和相似；当前是大文件时是相似、大文件、截图。大文件页和截图页的照片不同。更远的范围先显示骨架。
- 相似 `start()` 只在停稳到相似时调用。滑到一半不算。
- 扫完后滑到别的范围再滑回来，列表还在。状态层只在没有列表、或列表刚从隐藏揭开还没淡完时盖着；列表本来就看得见时马上拿掉（`SimilarListCover`）。这一页卸掉重装时，要等有窗口和宽度再装格子。
- 点相邻范围走翻页；隔两个及以上直接换到目标页，刻度自己滑过去。系统移除动画时直接到位。
- 慢滑过了视口大约三成（`SCOPE_SNAP_FRACTION`）松手进下一页；没过则回到当前页。
- iOS 顶部刻度向两个方向拖过多页，松手停在最靠近中央短线的范围，覆盖首尾边界。取消手势回原范围。内容区滑动仍按相邻范围验收。
- 相似卡片：缩略图放得下时横滑切范围。这一行还能滚时，横滑只滚卡片，滚到头也不把剩余位移交给内容区。
- 多选、菜单、语言弹层打开时，内容区和刻度左右滑都不翻页。
- iOS 中段滚动后点「⋯」，逐帧确认顶部刻度底色连续实心，只有文字和指示线变暗。
- iOS 在非默认范围打开照片，左缘返回后核对范围、筛选和滚动位置。从「随机一天」翻开照片后左缘返回，核对原日期封皮和浏览历史。封皮点左上角，逐帧对照左缘右滑的横向退场。

### 月份标题

- 中文 `DayDisplay.monthTitle`：大号数字「10」加「月」。
- 英文：月份短名（「Oct」），第二段为空。

***

## 19 印样表 / 底片袋

### 单元测试

- `AlbumUseCasesTest`：只有 DCIM / Pictures 下的子文件夹算袋子；相册名校验；同名忽略大小写合并；同名不管在 DCIM 还是 Pictures、首尾空白和大小写都算同一个，不另建；好几个同名先取 Pictures 下那只；托盘按最近装过排序、没装过的按最新一张；露角取最新、最多 5 张；已冲洗按天合并、只算还在图库里的。
- `AppFilingLogDataSourceTest`：同一张再装一次覆盖旧记录、按时间倒序；超过 1000 条丢最旧的；撤回和失效清理删掉对应记录。
- `FreeFileNameTest`（Android 8–9 同名改名）：没有同名原样；`IMG_1 (1).jpg`；序号被占往后找；没有扩展名 / 以点开头整个名字后加序号；多个点只把最后一段当扩展名。
- `ContactSheetViewModelTest`：只显示这一天的收藏、按拍摄时间正序；装袋成功飞入、圈选清空、可撤回；系统授权被拒照片叠弹回、什么都不动；没放进去的保持圈选并提示；新袋子同名合并进已有文件夹；和 DCIM 下的相册同名时放进那个相册、不算新建；整理完出小结、下一天是更早的一天；已经在目标文件夹的照片不弹授权、照常算装好，撤回也不弹；混着已在目标的照片时只为真要移动的申请授权。
- `DragStackTest`：拿起 / 落回每张的进度两头收在 0 和 1、前几张错开、第 5 张起不再往后错；拿起后圈中的格子空着、没拿起的照常显示，落回落定后原图回来；从手指下的叠入袋时格子一直空着，点袋子起飞的不受影响。
- `PhotoRepositoryRefreshTest` 只接上 `AppFilingLogDataSource`；失效 id 的清理逻辑由 `AppFilingLogDataSourceTest`「撤回和失效清理」覆盖。

### 相册多时的托盘（2026-10-27 实现）

- iOS `FilingCancelUITests`：用同一天的两张测试照片，圈选后拖到「新袋子」，核对「相册名」和未填名字时禁用的「放进」按钮。点「取消」后保留圈选，原格恢复显示照片。
- iOS `FilingHandoffUITests`：同一天的两张测试照片，走新袋子、PhotoKit 写入和撤回，逐像素比对原格。袋子外松手应归位且保持圈选。装走一张后回到收藏，日期行与「已冲洗」显示最新张数。装完最后一张后能进入小结。另用同一天三张收藏、十个相册（含 Sleeve 01）验证拖到「还有 2 个」、停靠、在面板装袋和撤回。
- iOS 动效录屏：逐帧核对新袋子先定位、照片落进真实袋口，相册面板上的照片飞进目标封面、面板随后带着暗幕降下，以及最后一条胶片从原位卷起。
- iOS 托盘布局：`FilingHandoffUITests` 核对标题开关和袋子行之间的间距、「加系统收藏」与「取消收藏」的 48pt 热区。底部热区有 12pt 伸进 Home Indicator（安全区更矮时不伸出）。截图检查袋口露角和底部操作行，横向滚动并拖放后核对仍命中可见袋子。

单元测试（已实现）：

- `AlbumUseCasesTest`：
  - `托盘按最后装进去的时间倒序_没装过的按张数从多到少_再按名字`；
  - `撤回删掉记录后按剩下的记录排`。
- `TrayRulesTest`（纯函数，代替计划里的 `AlbumSearchTest` / `EdgeScrollTest` / `TagPlacementTest`）：
  - 托盘：`还有 N 个_N 等于总数减 8_不超过 8 个时没有`、`本次进入位置固定_装过的不往前挪`、`从面板装进托盘外的相册_插到第一格_第 8 只挤出去`、`新出现的相册排最前_不在了的跳过`；
  - 搜索：`搜索按名字和路径包含_忽略大小写和全半角`、`没有同名时给新建_同名或不合法时不给`；
  - 贴边滚动：`贴边深度_区外为 0_越靠边越接近 1`、`目标速度等于 600 乘深度平方`、`进入贴边区 150ms 后才滚_缓入_离开约 150ms 停`（加速 120ms 时间常数，减速 40ms 时间常数、低于 20dp/s 直接停）、`滚到头清零_还在区内继续等着`；
  - 名签和照片叠：`名签下沿取手指上方和袋口扇形上方更高的那个`、`名签左右夹到屏幕边 8_宽度 64 到 160`、`名签让开指尖上的照片叠_叠的半高取转过的外接框和张数角标的大者`、`照片叠浮在指尖正上方_横向跟手指不夹边`（2026-10-27 改回指尖，代替原来的左上偏移用例）；
  - 面板行时间：`面板行时间_今天_几天前_日期`；
  - 面板行的相片（方案 A）：`面板行的相片_按拍摄时间取最新 3 张_第一张是封面`、`面板行的相片_不到 3 张就少画_空相册一张不画`、`面板行的相片_没有拍摄时间的排最后_同一时间 id 大的在前`、`放进去的照片拍得更晚就成了封面_更早的不顶掉原来的封面`；
  - 袋子停住：`托盘袋子从点下到合盖都停在点下那一刻_数据先更新也不先跳`、`点下的是别的袋子_这只照常显示`（录屏 rec27：点「孩子」→ 允许，张数一直是 8，合盖那一刻滚到 9）。
- `ContactSheetViewModelTest`：
  - `托盘露 8 只_其余算进还有 N 个`；
  - `本次进入托盘位置固定_装进托盘里的相册不换位`（决定 1）；
  - `从面板装进托盘外的相册_飞入播完才插到第一格`；
  - `下次进入按最近使用重新排`；
  - `面板里选了相册被拒_圈选保留_再选一次能放进去`、`从面板新建相册被拒_圈选保留_再确认一次能建好`（被拒后面板留着、照片叠停靠，由页面处理，见录屏）。

没有 Compose UI 测试：面板打开 / 关闭、名签、贴边滚动、停靠小叠、搜索 + 新建在 API 33 无窗口模拟器上录屏验收（只用测试数据，27 个相册）。2026-10-27 第二轮录屏：照片叠浮在指尖 + 名签切换（名签不压叠、不碰「加系统收藏」）；拖着停在「还有 N 个」上 2.8 秒不打开、松手才打开；面板里选相册被拒后面板留着、再选成功；面板里新建被拒后回到面板、再确认成功。2026-10-27 第三轮录屏（方案 A 相片封面）：测试相册里有 3 张以上的（猫 / Beach / 旅行 / 美食…）和 1–2 张的（pond / lake / bea / 收据…），面板列表滚动、停靠时标题下的提示、点一行后拒绝（等授权时这一行是打开的样子）、再点允许、照片飞进这一行变成封面（旅行，原封面拍得更早）；授权通过到落定之间这一行的张数和相片不跳。

### 动效与性能验收

用户 2026-10-27 决定 4：流畅度由用户真机测。

- 包：release（`make android-release`，R8 + 基线配置）。debug 包不作数。
- 模拟器只做功能检查和录屏：API 33、`-no-window -gpu swiftshader_indirect`（无窗口、不抢 Mac 前台）。不用 `-gpu host`（会开窗口）。软件 GPU 的帧时间不作数，不用它判通过。
- 实现约束（代码审查验收）：动画只动 `graphicsLayer` 属性；拖动中照片叠 / 名签 / 悬停位置只在绘制阶段读；贴边滚动只让托盘一行布局；键盘升起时面板只重新布局。
- 真机场景（用户）：① 拿起 + 拖 3 秒 ② 在 4 只袋子之间来回悬停（名签弹出 / 缩回 ×8）③ 托盘贴边自动滚动从头到尾再回来 ④ 点「还有 N 个」打开面板、搜索输入 3 个字、关掉 ⑤ 把照片叠松在「还有 N 个」上、点一行、面板降下、托盘外的相册插到第一格 ⑥ 面板里点一行后拒绝授权：面板留着、再点一行允许。
- 手感确认：名签高度、照片叠浮在指尖的高度、贴边速度、触感强弱；按反馈只调 `FilingMotion` 里的数。

### 仪器测试

`app/src/androidTest/.../data/MediaStoreAlbumDataSourceTest`（只用测试自己建的 `Pictures/CsTestSrc*/`、`Pictures/CsTestDst*/`，结束删掉）：

- `move_keepsIdAndMovesFile_thenUndoMovesBack`：移动后 _ID 不变、文件在新文件夹、内容不变；移回原处。
- `move_sameNameInTarget_keepsBothFiles`：目标已有同名文件，移动后两份都在、内容各自不变、路径不同。
- `move_alreadyInTarget_isNoOp`。

```bash
ANDROID_SERIAL=<emulator> ./gradlew :app:connectedDebugAndroidTest \
  -Pandroid.testInstrumentationRunnerArguments.class=com.winters.cleanphotos.data.MediaStoreAlbumDataSourceTest
```

2026-10-27 在 API 26 / 29 / 30 / 33 模拟器上通过；同名时四个版本都另起 `cs_dup (1).jpg`。

### 手动 / 录屏验证（模拟器，测试图片）

| 项目 | API 33 | API 30 | API 29 | API 26 |
| --- | --- | --- | --- | --- |
| 点袋子 / 拖进袋子、悬停 0.4 秒自动打开、飞入合盖、计数滚动 | ✓ | ✓ | ✓ | ✓ |
| 授权 | 整批一次 | 整批一次（adb 推入、别的应用的文件） | 写权限一次（同组已授权时系统直接放行） | 同 29 |
| 移动后 _ID 不变、文件在新文件夹 | ✓ | ✓ | ✓ | ✓ |
| 撤回移回、不再弹授权、收藏回来 | ✓ | ✓ | ✓ | ✓ |
| 同名：另起「名字 (1).jpg」，两份内容都在 | ✓ | ✓ | ✓ | ✓ |
| 已在目标文件夹：不弹授权 | — | — | ✓ | — |
| 托盘授权期间不先降下再升起；撤回胶囊出现时底部提示让开 | ✓ | ✓ | — | — |

撤回胶囊只有 4 秒：用 adb 测撤回时，装袋和点撤回放在同一条 `adb shell "…; sleep 2.3; input tap …"` 里。

---

## 20 iOS 免费额度与一次性买断

### 单元测试（`ios/CleanPhotosTests/CleanupQuotaRulesTests.swift`）

- 初始账本：首赠 200 张、`totalOrganized = 0`。
- 首赠耗尽边界：第 2 天用完剩余首赠后当日状态立即为 `welcomeExhaustedToday`（剩余 0，不额外送 15 张），第 3 天才切到每日 15 张。
- 每日额度重置：前一天未用完不叠加，次日恢复 15 张。
- 回拨系统时钟：回拨至早于 `latestDateKey` 时沿用已知最新日期，不重置每日额度。
- 批量超额拦截：剩余 8 张时批量选 12 张返回 `insufficient(needed: 12, remaining: 8)` 且不扣减；改选 8 张可通过。
- 撤回退还：退还第 200 张首赠清除 `welcomeExhaustedDateKey`；连续下滑 `QuotaRefund.merged` 累加退还准确；跨天后撤回旧日期每日额度不误扣新一天。
- 已买断与编解码：解锁后 `status = .unlimited` 且不扣减、继续累加 `totalOrganized`；`CleanupQuotaLedger` `Codable` 往返无损。

### StoreKit 与模拟器实测

- 工程挂载 `ios/CleanPhotos.storekit`（商品 `com.winters.cleanphotos.full_unlock`，Non-Consumable），供 Xcode Run / 模拟器直接跑 StoreKit 2 购买与恢复流程。
- 重新测试首次购买时，运行 `make ios-reset-purchase`，可用 `IOS_DEVICE=UDID` 或 `IOS_SIMULATOR=名字或UDID` 指定设备。命令用 Debug 测试包清除该设备上的本地 StoreKit 买断交易并检查清除结果，保留免费额度。成功后用 Xcode Run 打开 App，在照片页 `⋯` 菜单进入「解锁完整版」。TestFlight 使用 Apple 沙盒账户的购买记录清除功能。
- `UnlockFlowUITests`（`ios/CleanPhotosUITests/UnlockFlowUITests.swift`）：以 `-cpQuotaWelcomeRemaining 1` 启动模拟器，核对 `⋯` 菜单底部显示「解锁完整版 / 余 1」、从菜单打开暗房买断页且主按钮/次按钮/关闭按钮热区均 ≥ 48pt；进入清理页消耗最后 1 张后继续上滑触发回弹拦截与「200 张免费体验已用完」弹窗，撤回并执行 `-cpResetQuota` 复原。
- Debug 启动参数（真机/模拟器测试用，验收后以 `-cpResetQuota` 复原）：
  - `-cpQuotaWelcomeRemaining N`：覆写首赠剩余张数（如设 `1` 测 `⋯` 菜单「余 1」及清完最后 1 张后拦截弹窗）。
  - `-cpQuotaDailyUsed N`：模拟首赠已于昨日用完、今日已用 `N` 张的每日状态。
  - `-cpForceUnlocked 1`：模拟已买断状态；`-cpResetQuota`：清空 Keychain 额度与买断缓存。

