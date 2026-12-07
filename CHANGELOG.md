# Changelog

本文件记录项目所有值得注意的变更。All notable changes to this project are documented in this file.

格式参照 [Keep a Changelog](https://keepachangelog.com/en/1.1.0/)，版本号遵循 [语义化版本](https://semver.org/spec/v2.0.0.html)。每个版本先写中文，英文在下。
The format is based on Keep a Changelog, and this project adheres to Semantic Versioning. Chinese first, English below.

## [Unreleased]

## [1.7.16] - 2026-12-08

### 新增

- 安卓和 iOS：收藏页有待整理时，顶栏有「整理全部」。还没整理的收藏按时间摊在一张印样表上，可以一次放进同一个相册。
- 安卓和 iOS：照片页可以只看还没归档的。安卓先记在待写入队列里，首页可以一次授权写入，也可以放弃并把它们放回收藏。iOS 下滑直接写入系统相册。

### 修复

- 安卓和 iOS：删掉某一天的最后一张、进到「这一天整理完了」时，顶部撤回还在，2.5 秒内可以撤回。整批最后一张、当天不出小结时，先停在「这一批整理完了」，撤回过了才回到照片。
- 安卓和 iOS：放大时，只要原图比屏幕上那张大得多，就换成更清楚的一张。长截图放大后字能看清。
- 安卓和 iOS：底片袋五个格子能排进屏幕。放进去的照片缩成小相纸飞进袋口，撤回从袋口按同样大小飞回。

### 变更

- 安卓和 iOS：清理页改为上滑移入垃圾桶，下滑收入底片袋。直滑稳锁当前默认袋，不因单手弧线或靠边起手滑错相册；下拉后明确横拨即可切换相册并松手直接入袋，上推回原位可取消，停在「更多」松开打开相册面板。收藏里下滑是取消收藏，或放进相册。
- 安卓和 iOS：清理页撤回改到顶部进度条下面，2.5 秒。教学跟着新的上下滑方向。
- 这次只发安卓，不附 iOS 安装包。iOS 仍从源码编译。

---

### Added

- Android and iOS: when favorites are still waiting to be filed, Organize all sits in the top bar. Unfiled favorites are laid out in time order on one contact sheet, so they can go into the same album together.
- Android and iOS: the photos page can show only photos that are not filed yet. On Android they wait in a queue; from the home screen you can allow the write once, or discard the queue and put them back in favorites. On iOS a downward swipe writes straight into a system album.

### Fixed

- Android and iOS: after the last photo of a day is removed and the day summary appears, the undo capsule at the top stays for 2.5 seconds. If the last photo of the whole session does not earn a summary, review stops on "You're done here" until undo expires, then returns to the photos.
- Android and iOS: while zoomed in, a photo that is much larger than the one on screen is replaced with a sharper image. Text in a long screenshot stays readable.
- Android and iOS: the five album slots fit on screen. A filed photo shrinks into a small print and flies into the slot; undo flies back out at the same size.

### Changed

- Android and iOS: swipe up to move a photo into the trash, swipe down to file it. A straight swipe stays locked on the default album despite natural thumb curve or edge starts; sliding sideways intentionally switches albums and files immediately on release (push back up to cancel, or let go on More to open the album sheet). In favorites, swipe down removes the favorite or files the photo.
- Android and iOS: undo on the review page sits under the top progress bar and lasts 2.5 seconds. The tutorial follows the new swipe directions.
- This release is Android only and does not include an iOS build. iOS is still built from source.

## [1.7.15] - 2026-11-30

### 新增

- 安卓和 iOS：视频可以选两档再压。清理页里，普通视频点一下，右上角就有「压缩」。照片多选里只要含有普通视频，底栏中间是「压缩视频」，只压这些视频。确认托盘默认「高清压缩」（1080p），可以换成「极致压缩」（720p）。一行写着原来多大、预估多大、能省多少。
- 安卓和 iOS：确认后进入一条全局队列，一次压一条。翻页、缩放和整理不用等它结束。正在压的那一条不能上下滑。顶部有进度，点「队列」可以取消当前的、拿掉还没开始的，或停掉剩下的。
- 安卓：杜比视界优先压成杜比视界，不行就留 HLG。保不住 HDR 就留下原片。
- iOS：优先保留 10-bit HDR。成品加回原来的用户相册。在前台时屏幕保持常亮，切到后台接着压。被系统挂起时，已经压完的都留着，回到前台可以继续剩下的。

### 修复

- 安卓：开始压缩时不再因为前台服务类型被滤掉而闪退。
- iOS：压缩确认、压缩队列和买断托盘打开时，从左缘滑不再把底下的页面带走。离开这一页或换成别的照片时，这些托盘清掉。
- iOS：刚打开一条视频时，播放、返回、压缩和进度不再先闪一下再消失。
- iOS：压缩抽屉的底板、文字、档位和按钮一起从底部进来。收回时抽屉留在暗幕上面。

### 变更

- 安卓和 iOS：压完必须时长对得上，并且至少省出 15%，否则半成品删掉，原片不动。文件名加上 `_1080p` 或 `_720p`。原片进垃圾桶，清空后才腾出空间。还停在这条上可以撤回；一批压完或已经离开这一页时，底部提示去清空。
- 安卓和 iOS：各页收掉重复说明。首次教学改成一行，随手势换成「上滑收藏 / 下滑移走 / 左右切换」。相似对比的提示缩短。清空确认只说明会释放多少、删了不能恢复。菜单里不再标「默认」。印样表底部不再放操作说明。
- iOS：播放中轻点也会露出「压缩」，和返回一起出现。印样表「取消收藏」的热区伸进系统底边，胶片少让出 12。买断托盘有「恢复购买」时，安全区上面只再留一点空隙。
- 这次只发安卓，不附 iOS 安装包。iOS 仍从源码编译。

---

### Added

- Android and iOS: video compress offers two presets. On the review page, a tap on an ordinary video shows Compress at the top right. In photo multi-select, if the selection includes an ordinary video, Compress sits in the middle and only those videos are compressed. The tray opens on Clear (1080p) and can switch to Compact (720p). One line shows the original size, the estimate, and how much it saves.
- Android and iOS: confirming adds the videos to one global queue that compresses one at a time. Paging, zooming, and reviewing do not wait for it. The video being compressed cannot be swiped up or down. A progress capsule at the top opens the queue, where you can cancel the current item, remove ones that have not started, or stop the rest.
- Android: Dolby Vision is kept as Dolby Vision when it can, otherwise as HLG. If HDR cannot be kept, the original stays.
- iOS: 10-bit HDR is kept when the hardware can. The result is added back to the original user albums. The screen stays awake while the queue runs in the foreground, and compression continues in the background. If the system suspends it, finished items stay, and the rest can be resumed on return.

### Fixed

- Android: starting a compress no longer crashes because the foreground service type was filtered out.
- iOS: while the compress confirm tray, the queue tray, or the unlock sheet is open, a left-edge swipe no longer takes the page underneath away. Leaving the page or switching photos clears those sheets.
- iOS: opening a video no longer flashes play, back, compress, and the progress bar before they disappear.
- iOS: the compress sheet’s panel, text, presets, and buttons enter together from the bottom. On the way out, the sheet stays above the dim scrim.

### Changed

- Android and iOS: a result is kept only when the duration matches and it saves at least 15%. Otherwise the partial file is deleted and the original stays. The name gains `_1080p` or `_720p`. The original moves to the trash, and space is freed only after the trash is emptied. Undo is available while you are still on that video. After a batch, or after you have left the page, a capsule offers to open the trash.
- Android and iOS: repeated explanations are gone. The first tutorial is one line that changes with the gesture: swipe up to favorite, swipe down to move away, swipe sideways to switch. Similar-compare cues are shorter. Emptying the trash says how much will be freed and that it cannot be undone. Menus no longer mark a choice as Default. The contact sheet no longer carries operating instructions at the bottom.
- iOS: a tap during playback also shows Compress, together with Back. On the contact sheet, Unfavorite’s hit area reaches into the system bottom inset, and the film yields 12 less. When the unlock tray includes Restore purchase, only a small gap remains above the safe area.
- This release is Android only and does not include an iOS build. iOS is still built from source.

## [1.7.14] - 2026-11-29

### 新增

- 安卓和 iOS：照片页和垃圾桶可以拖着连续选中。多选时顶栏常驻全选和取消全选。横滑加选或反选，竖滑仍是滚动。
- 安卓：Android 13 及以上第一次确认压缩时，会问一次通知权限。允许或拒绝都开始压缩。已经选过不再问。拒绝后离开页面，通知栏没有进度。

### 修复

- iOS：收藏整理短拖松手时，相片白边先收回，笔圈再跟着格子出现，不再叠在一起。取消圈选时末尾圆圈不再抽一下。放进相册后撤回不再闪出「放进相册」。
- iOS：从照片墙打开和收回一张照片更跟手，开头不再顿一下。收回后网格缩略图先回来，不再留下向下飞走的残影。
- iOS：清理页上滑收藏、下滑进垃圾桶、提示圆和缩放跟着手指。清空垃圾桶时，格子在原地化掉，「可释放」数字滚到零，整页列表不再拆掉重画。
- 安卓和 iOS：随机一天的引导卡在多选时留在原位，照片墙不再按卡片高度上跳。

### 变更

- 这次只发安卓，不附 iOS 安装包。iOS 仍从源码编译。

---

### Added

- Android and iOS: on the photos page and in the trash, you can drag to select a run of photos. While multi-select is on, select all and cancel all stay under the top bar. A horizontal swipe adds or toggles a photo; a vertical swipe still scrolls.
- Android: on Android 13 and later, the first time you confirm a compress, the system asks once for notification permission. Allowing or denying both start the compress. A choice already made is not asked again. If you deny it, leaving the page means the notification shade has no progress.

### Fixed

- iOS: when a short drag in favorites filing is released, the photo’s white edge settles before the pen circle appears with the cell, so they no longer stack. Cancelling a circle no longer twitches the last circle. Undoing after filing into an album no longer flashes File into album.
- iOS: opening and closing a photo from the wall follows the finger, and the start no longer stalls. On close, the grid thumbnail returns first, with no leftover that flies downward.
- iOS: on the review page, swipe up to favorite, swipe down into the trash, the cue circle, and zoom follow the finger. When the trash is emptied, the cells dissolve in place and the reclaimable-space number rolls to zero. The list is not torn down and redrawn.
- Android and iOS: the Random day invite card stays put during multi-select, so the photo wall no longer jumps by the card’s height.

### Changed

- This release is Android only and does not include an iOS build. iOS is still built from source.

## [1.7.13] - 2026-11-29

### 新增

- 安卓和 iOS：照片页顶栏有「随机一天」。骰子抽一天，封皮是 35mm 灯箱，可离线显示城市或县区。翻开后按拍摄时间从早到晚整理这一天。第一次在全部照片里会看到一张引导卡。
- iOS：全部照片右侧有日期滑条。全屏二级页可以从左缘向右滑返回。
- iOS：商店版有免费整理额度。首次 200 张，用完后每天 15 张。可以一次性买断，没有订阅。额度用尽仍可看、恢复和清空垃圾桶，收藏和印样表也不锁。只在购买或恢复时与 Apple 通信，不上传照片。

### 修复

- iOS：相似照片比对完再滑回来，列表还在。
- iOS：随机一天换片不再黑闪，侧滑返回不再退两次。从单日清理页返回原来的日期封皮。
- iOS：日期滑块不再挡住照片，位置对齐。
- iOS：清空垃圾桶时系统删除回调不再把 App 闪退。垃圾桶可以长按进入多选。
- iOS：顶部范围刻度可以跟手跨多项，松手停在最靠近中间的一项。打开更多菜单时范围底色保持实心。
- iOS：多选后的「放进相册」不再挡住牛皮纸袋封面，底部空档收掉。「取消收藏」和「袋子 = 系统相册」在同一行。拖到新袋子后取消，照片回到原格并保留圈选。
- 安卓和 iOS：垃圾桶网格先用照片页已经有的缩略图，再补适合三列的图。

### 变更

- 开源协议改为 GPLv3。官方商店版由版权方按对应商店条款发布。
- 这次只发安卓，不附 iOS 安装包。iOS 仍从源码编译。

---

### Added

- Android and iOS: Random day sits in the photos toolbar. The dice picks one day, the cover is a 35mm lightbox, and a city or county can appear from an offline lookup. Opening the day reviews it from morning to night. The first visit to All Photos can show a one-time invite card.
- iOS: All Photos has a date scrubber on the right. Full-screen secondary pages can be dismissed with a left-edge swipe.
- iOS: the App Store edition has a free cleanup allowance. The first 200 photos are free, then 15 a day. A one-time unlock removes the limit, with no subscription. When the allowance is gone, trash can still be viewed, restored, and emptied, and favorites and the contact sheet stay open. The app talks to Apple only when you purchase or restore, and it does not upload photos.

### Fixed

- iOS: after similar photos finish scanning, swiping back still shows the groups.
- iOS: Random day no longer flashes black when the film strip changes, and the edge swipe no longer leaves twice. Review for that day returns to the same date cover.
- iOS: the date scrubber no longer covers photos, and its position lines up.
- iOS: emptying the trash no longer crashes when the system delete callback returns. A long press in the trash starts multi-select.
- iOS: the scope dial follows the finger across several scopes and lands on the one nearest the center. Opening the more menu keeps the dial’s background solid.
- iOS: after multi-select, File into album no longer covers the envelope covers, and the empty band at the bottom is gone. Unfavorite and “envelope = system album” share one row. Cancelling a drag onto a new envelope returns the photos to their cells and keeps the selection.
- Android and iOS: the trash grid shows a thumbnail already loaded on the photos page first, then fills in one sized for three columns.

### Changed

- The open-source license is now GPLv3. Official store builds are distributed by the copyright holder under the store’s terms.
- This release is Android only and does not include an iOS build. iOS is still built from source.

## [1.7.12] - 2026-11-23

### 新增

- 安卓和 iOS：清理页可以把一条普通视频压成 1080p。文件信息旁边有「压缩」；确认后才开始，确认钮用相纸白。原片移入垃圾桶，清空后才空出空间。进行中锁住这一页的上下滑和左右换页。安卓离开页面后通知里仍有进度和取消；iOS 没有这则通知。

### 修复

- 安卓和 iOS：清理页视频的暂停键、播放键或进度行出现时，左上角返回一起出现。再点一下一起收回。日期和文件信息仍只在暂停时展开。
- 安卓：离开照片页再回来，沉浸和「那年今天」里展开过的位置对回日期分组，不再停在更早的格子或列表末尾。
- 安卓：清理页快滑跨天不再停在空白小结。撤回只撤胶囊上正在显示的那一次。
- 安卓：照片网格刚出现、还没滚过时，点照片不再空等大约 300 毫秒。
- 安卓：垃圾桶恢复时，系统弹出授权不算已经移出。没批下来就保持原样。
- 安卓：相似组被扫描拿掉之后，最后一张仍能上滑改成留下。
- iOS：清理页左右滑不再每帧重算整页。返回钮进入清理页就建好，点开详情只改透明度。单击仍等双击超时，双击缩放不会先闪出详情。

### 变更

- iOS：照片、收藏、垃圾桶、相似和印样表改成原生列表。范围左右滑跟着手指走。
- iOS：图标、玻璃、首屏显影、印样表和底片袋对齐暗房。相似对比的返回避开安全区。垃圾桶预览用状态栏下面的方槽，文件名在方槽下面。
- iOS：日期滑块气泡改成固定宽度的一行。离开照片页再回来停在对应的日期分组位置。厂商动态照片按和安卓同一套规则识别。相似对比下滑过阈值，立刻把眼前这一张送进垃圾桶。
- 这次只发安卓，不附 iOS 安装包。iOS 仍从源码编译。

---

### Added

- Android and iOS: the review page can compress one ordinary video to 1080p. Compress sits beside the file info and starts only after confirmation. The confirm button is paper white. The original moves to the trash, and space is freed only after the trash is emptied. While it runs, that page cannot swipe up, down, left, or right. Android keeps progress and cancel in a notification after leaving the page; iOS has no notification.

### Fixed

- Android and iOS: on the review page, the back button appears together with the video pause button, play button, or progress row. Another tap hides them together. The date and file info still open only when playback is paused.
- Android: leaving the photos page and coming back maps immersive view, and a day expanded in On This Day, onto the date-grouped position, instead of an earlier cell or the end of the list.
- Android: a fast swipe in review that crosses a day no longer stops on a blank summary. Undo only undoes the action the capsule is showing.
- Android: tapping a photo on a grid that has just appeared, before any scroll, no longer waits about 300 milliseconds.
- Android: restoring from the trash does not treat the system permission prompt as already done. If it is not approved, the photos stay.
- Android: after a scan drops a similar group, swipe up can still mark the last photo to keep.
- iOS: horizontal swipes on the review page no longer rebuild the whole page every frame. The back button is created when review opens, and opening the details only changes its opacity. A single tap still waits out the double-tap window, so double-tap zoom does not flash the details.

### Changed

- iOS: Photos, Favorites, Trash, Similar, and the contact sheet use native lists. Swiping between scopes follows the finger.
- iOS: icons, glass, the opening develop, the contact sheet, and envelopes follow the darkroom. Similar compare keeps the back button clear of the safe area. Trash preview uses the square under the status bar, and the filename sits below that square.
- iOS: the date scrubber bubble is one fixed-width line. Coming back to the photos page lands on the matching date-grouped position. Motion photos from the camera maker are recognized with the same rules as Android. On similar compare, swiping down past the threshold immediately moves the current photo to the trash.
- This release is Android only and does not include an iOS build. iOS is still built from source.

## [1.7.11] - 2026-11-15

### Changed

- 安卓和 iOS：删掉已经没有人读的方向提示、没人调用的参数和重复的小函数。画面和手势不变。成功上下滑的次数仍会记下。
- 这次只发安卓，不附 iOS 安装包。

---

### Changed

- Android and iOS: removed direction-hint reads nobody used, unused parameters, and duplicate helpers. The screen and gestures are unchanged. A count of successful up and down swipes is still stored.
- This release is Android only and does not include an iOS build.

## [1.7.10] - 2026-11-14

### Fixed

- 安卓：清理页和相似对比里，截图和普通 PNG 不放大时按屏幕大小显示，不再发糊。特别大的 PNG 仍先出小图，停在当前这一张再变清楚。RAW 不放大时用相机放在文件里的预览；预览比屏幕小的，停住后再解清楚。放大仍只给当前这一张换更清楚的。JPEG 和 HEIC 不变。

### Changed

- 安卓：拖动「全部」右侧日期滑块时，气泡写成一行「2024年8月3日」（英文 “Aug 3, 2024”）。「年」「月」「日」位置固定，只有数字变，气泡宽度不变。
- 安卓：相似对比里，下滑过阈值立刻把眼前这一张送进垃圾桶并飞走，不用等底部胶囊。连着滑合成一条撤回，4 秒从最后一滑重算。只剩一张时页面还在，再下滑才回到列表。上滑仍只是留下。
- 这次只发安卓，不附 iOS 安装包。

---

### Fixed

- Android: in review and similar compare, screenshots and ordinary PNGs are shown at screen size when you are not zoomed in, so they are no longer blurry. A very large PNG still starts as a small preview and sharpens when you stop on it. A RAW photo uses the preview stored in the file; if that preview is smaller than the screen, it sharpens after you stop. Zooming still loads a sharper image of the current photo only. JPEG and HEIC are unchanged.

### Changed

- Android: while dragging the date scrubber on All photos, the bubble is one line, “Aug 3, 2024” (Chinese “2024年8月3日”). The year, month, and day markers stay put and only the digits change, so the bubble does not resize.
- Android: on the similar-photo compare screen, swiping down past the threshold moves the photo you are looking at into the trash and it flies away. You do not wait for the button at the bottom. Swipes in a row share one undo, and the 4 seconds restart from the last swipe. When one photo is left, the page stays; another swipe down returns to the list. Swiping up still only marks it to keep.
- This release is Android only and does not include an iOS build.

## [1.7.9] - 2026-11-08

### Fixed

- 安卓：快速拖动「全部」右侧的日期滑块时，不再每跨一天就把整页网格在主线程上重测一遍。仍按天跳，松手停在这一天的开头。
- 安卓：右上角菜单点「沉浸」，或从沉浸切回日期分组，不再卡死、闪退。滑过很多天之后再切，仍停在当时视口里的第一张照片。
- 安卓：日期分组换天时，吸顶的日期行停在针上，下一天顶到针再换成那一天，不再被顶上去。同一年换天时，已经滑过针线的那一行藏掉，不再和针上的叠层错开成两行。列表最后一天仍跟着最后一张照片离开。

---

### Fixed

- Android: dragging the date scrubber quickly on All photos no longer remeasures the whole grid on the main thread at every day. It still jumps by day, and letting go lands at the start of that day.
- Android: choosing Immersive in the top-right menu, or switching back to date grouped, no longer freezes or crashes. After scrolling through many days, the switch still stays on the first photo that was in view.
- Android: when the next day takes over in date grouped view, the stuck date row stays on the pin until the next day's row reaches it, instead of being pushed up. Within the same year, a date row that has passed the pin is hidden so it does not sit beside the stuck row. The last day of the list still leaves with its last photo.

## [1.7.8] - 2026-11-07

### Fixed

- 安卓：日期分组里，滑到下一天时日期行不再跳一下。下一天的日期行把这一行顶上去，两行相接。跨年时中间的年份分隔从底下穿过去。列表最后一天仍跟着最后一张照片离开。

---

### Fixed

- Android: in date grouped view, the date row no longer jumps when the next day takes over. The next day's date row pushes this one up, and the two rows meet. A year divider between them scrolls underneath. The last day of the list still leaves with its last photo.

## [1.7.7] - 2026-11-07

### Added

- 安卓：「全部」右上角菜单多了「视图」，可以换成沉浸。沉浸还是四列格子，照片连续铺开，没有日期行，也没有年份分隔。这一项只在「全部」里，放在排序前面。默认是日期分组，旁边标着「默认」。不记住这次选择：离开照片页回到日期分组，旋转屏幕还停在刚才那个。
- 安卓：「全部」上下滚动时，右侧会出现日期滑块，用来按天跳。列表正在滚、或刚松手时才出现，停一会儿再淡出。拖动时旁边是暗房样式的日期。松手停在这一天的开头：日期分组停在日期行，沉浸停在这一天的第一张。
- 安卓：「那年今天」每天先显示前 8 张，可以展开看完，也可以收起。一次只展开一天。

### Changed

- 安卓：「全部」的日期分组直接显示当天全部照片，不再有「还有 N 张」和「收起」。往下滚时，这一天的日期行贴在顶栏下面；顶栏收起后贴在状态栏下面，不挡住状态栏。
- 收藏、截图、聊天、大文件的排列不变。这次只发安卓，不附 iOS 安装包。iOS 照片页仍先显示每天前 8 张。

---

### Added

- Android: the All photos menu has a View section, and can switch to immersive. Immersive keeps the four-column grid and lays photos out continuously, with no date rows and no year separators. The section is only on All, and it sits above sort. Date grouped is the default, and it is labeled Default. The choice is not remembered: leaving the photos page returns to date grouped, and rotation keeps the current one.
- Android: while All photos scrolls, a date scrubber appears on the right and jumps by day. It shows only while the list is moving, or just after you let go, then fades. Dragging shows the date in the darkroom style. Letting go lands at the start of that day: the date row in date grouped, the first photo of that day in immersive.
- Android: On This Day still shows the first 8 photos of each day, and can expand to the rest or collapse again. Only one day is expanded at a time.

### Changed

- Android: date grouped on All photos shows every photo of the day. The "N more" row and collapse are gone. While you scroll, that day's date row sticks under the top bar; when the top bar hides, it sticks under the status bar and does not cover it.
- Favorites, screenshots, chat, and large files are unchanged. This release is Android only and does not include an iOS build. The iOS photo page still shows the first 8 photos of each day.

## [1.7.6] - 2026-11-05

### Changed

- 安卓：视频播放中单击不再暂停。只唤出中间的暂停键和底部进度条，再单击收回。点暂停键才暂停。拖动或点按进度后，从那个位置继续播放。垃圾桶里的预览同一套。动态照片单击仍然只切换详情。
- 安卓：RAW 照片可以一眼看出来。照片、收藏、垃圾桶和相似缩略图的左下角写 RAW；大文件和文件大小写在同一行。清理页左下一直写着 RAW，打开文件名、教学或撤回时淡出。不跟着下滑变灰。
- 安卓：相似对比里，当前这张如果是动态照片，左下写「动态」。同时又是 RAW 时写成一行。胶片条和其他列表不标动态照片。
- 安卓：清理页和相似对比里，RAW 和 PNG 左右滑时先显示一张够看的小图。放大当前这一张时再换成更清楚的；等的时候照片跟着放大，清楚的好了再换，位置不跳。放回去再放大不用重新等。没换成更清楚的，就还看原来那张。JPEG 和 HEIC 不变。

---

### Changed

- Android: tapping a playing video no longer pauses it. The tap only brings up the pause button in the center and the progress row at the bottom; tap again to hide them. The pause button is what pauses. After dragging or tapping the progress row, playback continues from that position. Trash preview uses the same controls. Tapping a motion photo still only toggles details.
- Android: RAW photos are visible at a glance. RAW sits at the bottom left of photo, favorite, trash, and similar thumbnails; on large files it shares a line with the file size. Review keeps RAW at the bottom left, and fades it out when the filename, the tutorial, or undo is showing. It does not turn gray on a downward swipe.
- Android: on the similar-photo compare screen, the current photo shows Motion at the bottom left when it is a motion photo. A RAW motion photo shows both on one line. The filmstrip and other grids do not mark motion photos.
- Android: in review and similar compare, RAW and PNG photos show a glanceable preview while you swipe. Zooming the current photo loads a sharper image of that photo only; while it loads, the preview follows your fingers, and the sharper image replaces it without jumping. Zooming out and back in does not load it again. If the sharper image does not load, the preview stays. JPEG and HEIC are unchanged.

## [1.7.5] - 2026-11-01

### Fixed

- 安卓：存储卡暂时卸载后再打开，不再清掉卡上照片的收藏、看过、垃圾桶和装袋记录。重新插上之后这些状态还在。只授权了部分照片，或这次没能读全图库时，同样不清理。在线照片被系统删掉时，记录仍会清掉。
- 安卓：一次系统确认最多 2000 张。清空垃圾桶、装进相册、加系统收藏超过这个数时，分成几批依次确认。删除时如果取消某一批，后面的不再问，已经删掉的留下，没确认的仍在垃圾桶，释放空间只算真正消失的。装进相册要每一批都同意才移动文件；任一批拒绝，文件不动，圈选还在。加系统收藏时拒绝，只停掉后面的收藏，不把已经放进相册的照片移回来。
- 安卓：Android 8 和 9 上，读不出尺寸探测结果时不再把整张照片当成坏图。
- 安卓：动态照片里，描述项的 Semantic 和 Length 谁写在前面都能找到视频。某一项没有长度时，不再拿旁边那一项的长度来算。
- 安卓：撤回的 4 秒从这次操作记下来的那一刻算。切页面、切范围，或页面重建，都不会重新计时。过了 4 秒再点撤回不再执行。
- 安卓：清理时如果离开页面，已经做出的收藏和移走仍会记下来。最后一张写入失败时回到这张，不再停在黑屏上。
- 安卓：相似照片在相册还没读出来时，不再显示成「没有找到相似照片」。读失败可以重试。对比页翻页或回弹还没停就捏合，松手后停在已经翻到的那张。
- 安卓：清空垃圾桶后，溶解不会在刷新时再挂一次而停住。
- iOS：图库还在分批读入时，先不进入清理，避免会话只停在先读出的那一批。全选一天时按这一天的全部照片，而不是屏幕上先画出的几张。清理页缩放按安全区内照片的实际位置计算。垃圾桶预览在列表变短后仍用夹紧后的位置。手指抬起时最后一段位移也算进手势。
- 官网：`/download` 和最新版地址一样返回 APK。浏览器语言按权重最高的一条选择中文或英文，手动选过的语言优先。首页演示里，收藏当前这张再撤回，照片还在。

---

### Fixed

- Android: refreshing after a storage card is unmounted no longer drops favorites, seen marks, trash entries, or filing records for photos on that card. They come back when the card is mounted again. The same skip happens with partial photo access, or when the library could not be read completely. Photos deleted from an online volume are still cleaned up.
- Android: one system confirmation covers at most 2000 photos. Emptying the trash, filing into an album, or adding system favorites past that is split into batches. Cancelling a delete batch stops the rest: photos already deleted stay deleted, the rest remain in the trash, and freed space counts only photos that are actually gone. Filing moves files only after every write batch is allowed; denying any batch moves nothing and keeps the selection. Denying a system-favorite batch stops later favorites and does not move back photos already filed.
- Android: on Android 8 and 9, a bounds probe that returns no size is no longer treated as a broken photo.
- Android: motion photos are found whether Semantic or Length is written first. An item with no length no longer borrows the length of the item beside it.
- Android: the 4-second undo starts when the action is recorded. Switching pages or scopes, or recreating the screen, does not start it over. After 4 seconds, undo does nothing.
- Android: favorites and trash actions already made are still saved if you leave review while they are being written. If the last photo fails to save, review returns to that photo instead of a black screen.
- Android: similar photos no longer show "No similar photos" while the library is still loading. A failed load can be retried. If you pinch before a page turn or a vertical spring has settled, letting go stays on the page you already reached.
- Android: emptying the trash no longer gets stuck by hanging the dissolve animation a second time during refresh.
- iOS: review does not open while the library is still arriving in batches, so the session is not cut off at the first batch. Select-all uses every photo in that day, not only the ones drawn first. Zoom follows the photo's real frame inside the safe area. Trash preview stays on a valid index after the list shrinks. The last movement as the finger lifts counts toward the gesture.
- Site: `/download` returns the latest APK, the same as the latest-version address. Language follows the highest-priority Accept-Language tag, and a manual choice wins. In the homepage demo, undoing a favorite of the photo on screen keeps that photo visible.

## [1.7.4] - 2026-10-29

### Fixed

- 安卓：照片页的范围刻度可以连续左右滑。之前滑一次之后就不再动。

---

### Fixed

- Android: the scope dial on the photo page can be swiped again and again. Previously it stopped responding after the first swipe.

## [1.7.3] - 2026-10-29

### Fixed

- 安卓：照片页上方的范围刻度本身可以左右滑，和在内容区滑一样切到相邻范围。点刻度上的名字仍然选中那一项。
- 安卓：相似页里，缩略图放得下的那一行横滑可以切范围，不再滑不动。这一行比屏幕宽时，横滑仍然只滚缩略图。
- 安卓：左右滑过了大约三成屏幕就停在下一页，不再滑过去又弹回来。滑到最后一项也一样。

---

### Fixed

- Android: the scope dial at the top of the photo page can itself be swiped left or right, and moves to the next scope the same way swiping the content does. Tapping a name still selects it.
- Android: on the similar page, swiping a thumbnail row that fits on screen changes scope instead of getting stuck. A row wider than the screen still only scrolls its thumbnails.
- Android: a horizontal swipe that passes about 30% of the screen stays on the next scope instead of snapping back. That includes swiping onto the last scope.

## [1.7.2] - 2026-10-28

### Changed

- 安卓：照片页顶部的范围从一排小胶囊改成居中的刻度，当前项在中间，下面一条短线。左右滑动内容可以切到相邻范围；点相邻的名字同样滑过去，隔得远就直接跳到那一页。每个范围记住自己滚到哪里，切回来还停在原处。多选、菜单或语言弹层打开时不能横滑切换。
- 安卓：相似对比页里，一组比底部胶片条长时，当前这张保持在条的中间，开头和结尾贴边。打开对比页时直接对准当前张，不会从最左边滑过去。

### Fixed

- 安卓：刚打开时如果系统图库还没准备好，不再马上显示「加载照片失败」。先停在加载中再试几次，仍然失败才提示。空的查询结果也不会被当成空相册。

---

### Changed

- Android: the scope row at the top of the photo page is now a centered dial with a short line under the current name, instead of a row of small chips. Swipe the content left or right to move to the next scope; tapping a neighboring name does the same, and tapping one farther away jumps straight there. Each scope keeps its own scroll position. Swiping between scopes is disabled while multi-select, the menu, or the language sheet is open.
- Android: on the similar-photo compare screen, when a group is longer than the filmstrip, the current photo stays centered and the first and last thumbnails stay at the ends. Opening compare lands on the current photo instead of sliding in from the left.

### Fixed

- Android: if the system gallery is not ready the moment the app opens, it no longer shows "Couldn't load photos" right away. It stays on the loading state and tries again; the error appears only if those tries still fail. An empty query is not treated as an empty library.

## [1.7.1] - 2026-10-27

### Changed

- 安卓：拖着照片叠时，照片叠改回浮在指尖，不再偏到手指左上方；名签弹在照片叠上方，不压住照片，也不碰「加系统收藏」开关。
- 安卓：把照片叠拖到「还有 N 个」上停着不再自己打开相册面板，松手（或点它）才打开；托盘贴边滚到头时也不会误开。面板里不再拖着照片叠选相册，松手后照片叠停在标题旁，点一个相册放进去。
- 安卓：在相册面板里选了相册或新建相册后，如果在系统授权里点了拒绝，面板留着，照片叠还停在标题旁、圈选保留，可以重新选一次，不用从头再来。
- 安卓：相册面板的每一行改成这个相册最新的 3 张相片插在牛皮纸卡座里，一眼就认得出是哪个相册（不到 3 张就少几张）。点了一个相册、等系统授权时这几张相片散开；放进去的照片落在最上面，拍得更晚的就成了新封面。照片叠停在标题旁时，标题下面提示「点一个相册放进去」。

### Fixed

- 安卓：点袋子或把照片叠拖进袋子、在系统授权里点了允许之后，袋子上的张数和露角不再先跳一下、再退回、再变，合盖那一刻才换成新的；相册面板里也一样。

---

### Changed

- Android: the dragged stack floats right at your fingertip again instead of up and to the left. The name tag pops up above the stack, clear of the photos and the "Gallery favorite" switch.
- Android: holding the stack over the "N more" card no longer opens the album sheet by itself. It opens when you release over the card or tap it, and reaching the end of the tray while auto-scrolling won't open it by accident. You no longer drag inside the sheet: after you release, the stack waits next to the title until you tap an album.
- Android: if you pick or create an album in the sheet and then deny the system permission prompt, the sheet stays open with the stack waiting and your selection kept, so you can simply pick again.
- Android: each album in the sheet now shows its 3 latest photos as small prints tucked into a kraft holder, so albums are easy to tell apart (fewer prints if the album has fewer photos). The prints fan out while the permission prompt is up, and the photos you file land on top, becoming the new cover if they were taken more recently. While the stack waits next to the title, a hint below it says "Tap an album to put them in".

### Fixed

- Android: after you tap an envelope (or drop the stack on one) and allow the system prompt, its count and peeking photo no longer jump ahead, snap back and change again. They now change once, when the flap closes. The same goes for rows in the album sheet.

## [1.7.0] - 2026-10-27

### Added

- 安卓：整理收藏时相册很多也好找。托盘只露最近用的 8 只袋子，最右「还有 N 个」打开相册面板，列出全部相册和最后放进去的时间，可以按名字或路径搜索（不分大小写和全 / 半角）；搜不到时直接「新建」这个名字。点它、把照片叠拖到上面停一下，或在上面松手都能打开面板；松在面板空白处，照片叠先停在标题旁，再点一个相册。
- 安卓：拖着照片叠时，手指下的袋子上方弹出名签写着相册名，照片叠移到手指左上方，不再挡住袋子；拖到托盘左右边缘（或面板列表上下边缘）会自动滚动，越靠边越快；换了袋子轻震一下。

### Changed

- 安卓：托盘按最后放进去的时间排序，没放过的按张数从多到少。整理一天时袋子位置不变，下次打开再按最近使用重排；从面板放进去的相册临时排到最前面。

---

### Added

- Android: albums are easier to find when sorting Favorites. The tray shows your 8 most recently used envelopes, and a "N more" card at the end opens an album sheet. The sheet lists every album with when you last filed into it, and you can search by name or path (case and full-/half-width insensitive). If nothing matches, you can create an album with that name. Tap the card, or drag the stack onto it and hover or release, to open the sheet. If you release over an empty part of the sheet, the stack waits next to the title until you tap an album.
- Android: while dragging the stack, the envelope under your finger shows a name tag above it, and the stack sits up and to the left of your finger so it no longer hides the envelope. Dragging to the left or right edge of the tray (or the top or bottom of the sheet list) scrolls it automatically, faster the closer you get to the edge. A light tick plays when you move onto a different envelope.

### Changed

- Android: the tray is ordered by when you last filed into each album, then by photo count. Envelopes keep their places while you sort a day and are re-sorted the next time you open it. An album you pick from the sheet moves to the front.

## [1.6.1] - 2026-10-27

### Changed

- 安卓：整理收藏时长按拿起圈中的照片，照片会从各自的格子里被抓起来、飞到手指下叠好，原来的格子空着；在袋子外松手（或拒绝授权），照片各自落回原位。拖到袋子上时不再显示「松手放进……」，袋子打开的动作已经够清楚。

---

### Changed

- Android: when sorting Favorites, long-pressing the circled photos now lifts them out of their frames and gathers them under your finger, leaving the frames empty. Releasing away from an envelope (or denying permission) puts each photo back in its frame. The "Release to put in …" hint over envelopes is gone; the envelope opening is clear enough.

## [1.6.0] - 2026-10-27

### Added

- 安卓：收藏页可以按天「整理」。这一天的收藏摊成一张印样表：点照片或手指划过把要放到一起的圈出来，点底片袋，或拿起一叠拖到袋子上（停一下袋子自己打开），照片就移进那个相册文件夹，并移出收藏。可以新建袋子，名字和已有相册相同（不分大小写）时直接放进那个相册，不另建；可以顺带加系统收藏（Android 11+）。长按袋子能偷看里面最近几张。
- 安卓：放进相册可以撤回，照片回到原来的文件夹和收藏里。Android 11+ 整批只确认一次，撤回不再确认；Android 8–10 有存储写权限后直接移动。目标文件夹里有同名文件时另起「名字 (1)」，不覆盖。
- 安卓：一天整理完出小结，写清每个相册放进几张，可以接着整理下一天。收藏页顶部写还有几天待整理，底部「已冲洗」列出放进过相册的天，点开能看是哪些照片。

---

### Added

- Android: Favorites can now be sorted day by day. A day of favorites opens as a contact sheet: circle photos by tapping or swiping across them, then tap an envelope, or pick up the stack and drag it onto one (it opens after a short hover). The photos move into that album folder and leave Favorites. You can make a new envelope; if its name matches an existing album (ignoring case), the photos go into that album instead of a new one, and optionally add the photos to system favorites (Android 11+). Long-press an envelope to peek at its latest photos.
- Android: putting photos in an album can be undone, which moves them back to their old folder and Favorites. Android 11+ asks once per batch and does not ask again to undo. Android 8–10 move directly once storage write access is granted. A file with the same name in the target folder is never overwritten; the moved photo is renamed "name (1)".
- Android: finishing a day shows a summary of how many photos went into each album, with a button to sort the next day. The Favorites header shows how many days are left to sort, and a "Filed" section at the bottom lists the days you have filed and the photos in each.

## [1.5.5] - 2026-10-25

### Fixed

- 安卓：照片页排序还在滑动时，点到的是屏幕上看到的那张，不再打开旁边那张。
- 安卓：从垃圾桶切回收藏时，收藏页保持原来的滚动位置。
- 安卓：清理页放大后快速拖动，松手那一下不再被当成点按。
- 安卓：垃圾桶预览放大后快速拖动，最后一段也会跟着移动，不会被当成单击。
- 安卓：垃圾桶预览里当前这张已经不在列表中时，左右滑不再闪退；单击视频作用在还在的那一张上。外面把这张删掉后，停在原位置的下一张；原来是最后一张就停在新的最后一张；一张不剩就回到网格。
- 安卓：从垃圾桶预览往回滑时，背后能看到刚才的网格。
- 安卓：相似照片里，同一张被裁剪或旋转后会重新计算，不再沿用改之前的结果。
- 安卓：第一次把系统收藏迁入时，当时在系统垃圾桶里的收藏也会一起写入。已经迁过的安装不会再迁一次。
- iOS：照片页拖选只选中屏幕上画出来的照片，不再把每天 8 张以后没显示的也选上。

---

### Fixed

- Android: while photos are still sliding into place after a sort, a tap opens the photo you see, not the one beside it.
- Android: switching from Trash back to Favorites keeps the Favorites scroll position.
- Android: on the review screen, a fast drag while zoomed in is no longer treated as a tap when you lift your finger.
- Android: in the trash preview, the last bit of a fast zoomed pan moves with your finger instead of counting as a tap.
- Android: swiping in the trash preview no longer crashes when the current photo has left the list, and tapping a video acts on the photo still shown. If that photo disappears, the preview stays on the next photo at the same position, or the new last photo, or returns to the grid when none remain.
- Android: swiping back from the trash preview shows the grid behind it.
- Android: after a photo is cropped or rotated, similar-photo comparison uses a new result instead of the one from before the edit.
- Android: the one-time import of system favorites also includes photos that were in the system trash at that moment. Installs that already imported do not import again.
- iOS: drag-select on the photo grid only selects photos drawn on screen, not the ones hidden past the eight-per-day cap.

## [1.5.4] - 2026-10-25

### Changed

- 安卓：相似照片比对期间，顶栏和列表改成骨架，不再只跳一行进度，顶栏也不再写「0 组」。
- 安卓：第一次比对出结果时，首屏缩略图像洗照片一样显出来；这次打开里滚走再回来不再重播。
- 安卓：一组出现或消失时，旁边的卡片让开；新的一组插到最前面，并且列表停在顶部时，跟着回到顶上。

### Fixed

- 安卓：已经出过结果之后，相册有变化而重新比对时，不再闪回「正在比对」，算完直接换上新结果。

---

### Changed

- Android: while similar photos are being compared, the header and the list show skeletons instead of a single ticking progress line, and the header no longer reads "0 groups".
- Android: the first time results appear, the thumbnails on screen develop in like a print. Scrolling away and back during the same visit does not play that again.
- Android: when a group appears or disappears, the cards beside it move aside. A new group inserted at the front brings the list back to the top when it was already there.

### Fixed

- Android: after results have appeared once, a later comparison caused by library changes no longer flashes back to "Comparing". The new results replace the old ones when they are ready.

## [1.5.3] - 2026-10-25

### Changed

- 安卓：相似照片里，留下的缩略图不再打勾。标成移走的改为右上角一枚相纸白圆，里面是垃圾桶图标，没有黑边，照片底部也不再画灰线。

---

### Changed

- Android: in similar photos, kept thumbnails no longer show a check. Photos marked for removal get a paper-white circle in the top-right with a trash icon and no black ring, and the gray line under the photo is gone.

## [1.5.2] - 2026-10-25

### Fixed

- 安卓：垃圾桶预览放大后，拖动和双击定位不再走两倍距离，也不会拖出半屏黑边。
- 安卓：垃圾桶预览里恢复照片后再左右滑，偶尔会闪退；恢复后补上来的那张是视频时，现在能正常播放。
- 安卓：清理页上下滑后立刻左右翻回，偶尔会停在一页空白上、怎么滑都没反应，现在会回到正常的那一页。
- 安卓：清理页翻页途中按下再双指缩放，照片不再停在偏到一边的位置；很短的上下轻拨之后，顶部进度条不会再消失。
- 安卓：点照片页顶栏、导航条两侧的空白处，不会再打开或选中被挡在下面的照片。
- 安卓：照片页和收藏页滚到很深处再移走照片，后面的照片不再要等好几秒才归位。

---

### Fixed

- Android: when zoomed in the trash preview, dragging and double-tap no longer move twice as far, and you can no longer drag the photo half off the screen.
- Android: swiping left or right after restoring a photo in the trash preview could occasionally crash; a video that moves in after a restore now plays.
- Android: flicking back right after a swipe up or down on the review screen could occasionally leave a blank page that ignored every gesture; it now returns to the right photo.
- Android: pinching after interrupting a page turn no longer leaves the photo shifted to one side, and the top progress bar no longer disappears after a very short vertical flick.
- Android: tapping empty space in the Photos header or beside the navigation bar no longer opens or selects a photo hidden underneath.
- Android: after removing photos deep in a long Photos or Favorites list, the remaining photos no longer take several seconds to settle.

## [1.5.1] - 2026-10-25

### Added

- 新增官网 https://cleanphotos.winters.click ，可以直接下载最新的 APK。

### Changed

- 安卓：照片页的大文件、截图、聊天按各自用途排列。大文件不分天，固定从大到小平铺，格子左下角显示文件大小，⋯ 菜单里不显示排序；从大文件进入清理页，翻页顺序和网格一致，也不再插入「这一天整理完了」小结。截图和聊天改为按月分组、不再截断，月份标题右侧显示「已看 / 总数」，点它从这个月第一张开始清理。全部和那年今天仍按天分组。
- 安卓：带大小或时长角标的缩略图底部加了一层淡渐变，亮色照片上也看得清角标。
- 安卓：拖动或点按视频进度后，从该位置直接开始播放，之前暂停或已播完也一样；拖到结尾仍回到开头并暂停。

### Fixed

- 安卓：多选时全选一天原来只选中露出的前 8 张，现在选中这一天的全部照片，批量操作和撤回也作用于全部。

---

### Added

- New website at https://cleanphotos.winters.click, where you can download the latest APK directly.

### Changed

- Android: Large files, Screenshots and Chat on the Photos page are laid out for what they are. Large files form one flat grid from largest to smallest, with no days, and each thumbnail shows its file size in the bottom-left corner; the ⋯ menu hides sorting there. Reviewing from Large files follows the grid order and no longer inserts the end-of-day summary. Screenshots and Chat are grouped by month without truncation; each month title shows "seen / total", and tapping it starts review from that month's first photo. All and On this day still group by day.
- Android: thumbnails with a size or duration badge get a faint gradient along the bottom, so the badge stays readable on bright photos.
- Android: after dragging or tapping the video progress, playback starts right there, even if the video was paused or had finished; dragging to the very end still returns to the start and pauses.

### Fixed

- Android: in multi-select, selecting a whole day picked only the first 8 photos shown; it now selects every photo of that day, and batch actions and undo cover all of them.

## [1.5.0] - 2026-10-24

### Added

- 安卓：清理页和垃圾桶全屏预览可以播放视频。当前页停稳后静音自动开始，只播一次，播完回到开头并暂停。单击切换播放 / 暂停；暂停、未开始和播完时画面中央有一颗玻璃播放键。详情打开时有进度行（两端时间、可拖动轨道、声音开关），声音只在这次停留里记住，默认静音。上下或左右拖动立刻定格。系统关闭动画时不自动播放。相似对比页和网格仍然不播放。
- 安卓：识别动态照片（Google、小米、vivo、OPPO、三星、荣耀、华为）。清理页停稳后静音自动播一次，播完露出静态图；右上角「动态」胶囊从头再播，始终无声。垃圾桶预览同样播放，单击不做额外操作。

---

### Added

- Android: videos play in review and in the trash full-screen preview. After the page settles they start muted and play once, then return to the first frame and pause. Tap to play or pause; a glass play button sits in the center when paused, not started, or finished. With details open, a progress row shows the times, a draggable track and a sound switch. Sound is remembered only for this visit and starts muted. Dragging up, down, left or right freezes the current frame. With system animations off, playback does not start by itself. The similar-photo compare page and the grid still do not play.
- Android: motion photos are recognized (Google, Xiaomi, vivo, OPPO, Samsung, Honor, Huawei). In review they play once, muted, after the page settles, then the still image shows again. The "Motion" capsule replays from the start and stays silent. The trash preview plays the same way; a tap does nothing extra there.

## [1.4.0] - 2026-10-24

### Fixed

- 安卓：清理页照片四周的环境光提前准备好，左右滑入时已经在，不再等照片落定后过一会儿才亮起来。

### Changed

- 安卓：相似照片可以挑着留了。点缩略图进入对比页看大图，放大后切换照片位置不变，方便逐张比较；上滑留下并打勾，下滑移走，一组可以留多张，也可以全部移走。默认推荐最清晰的一张，处理过的组不会再出现。移走的照片保持彩色，缩略图底部一条退影灰。松手后方向提示停住并淡出。
- 安卓：照片页改版，减少界面上的「点」。顶栏下一排常驻的范围按钮（全部 / 相似 / 大文件 / 截图 / 聊天 / 那年今天），取代原来的筛选菜单，一步就能切到；大号数字显示当前范围的张数，大文件、截图、聊天再显示总大小。往下翻时顶栏和按钮收起，往上一拨就回来。
- 安卓：相似照片不再单独开一页，切到「相似」就在照片页里成组对比。
- 安卓：顶栏只留 ⋯（排序、只看没看过、语言）；「只看没看过」改成开关，可以和截图、大文件等范围叠加。
- 安卓：缩略图不再画未看光点，日期行改为「已看 / 总数」，看完显示「已看完」。照片、收藏、垃圾桶三页顶栏去掉小标题。
- 安卓：垃圾桶提醒不再在照片页弹胶囊；最早一张放满 30 天时，垃圾桶「清空后可释放」卡片写明「最早一张已放 N 天」。
- 安卓：清理页默认只显示顶部进度条；单击照片才显示返回、日期和文件名 · 大小，再单击收起，开始滑动时也会自动收起。右上角的菜单去掉了。

---

### Fixed

- Android: the ambient glow around photos on the Review screen is prepared in advance, so it is already there as you swipe left or right instead of fading in a moment after the photo settles.

### Changed

- Android: similar photos are easier to choose from. Tap a thumbnail to compare them full size; the zoom stays put as you switch photos. Swipe up to keep it (a check), down to remove it, and keep as many as you like, or none. The sharpest photo is suggested by default, and groups you have handled will not come back. Photos marked for removal stay in color, with a gray line along the bottom of the thumbnail. The swipe hint freezes and fades out when you let go.
- Android: redesigned Photos page with less visual noise. A permanent row of scope buttons under the header (All / Similar / Large files / Screenshots / Chat / On this day) replaces the filter menu; the big number shows the count for the current scope, plus total size for large files, screenshots and chats. The header and buttons slide away as you scroll down and come back when you scroll up a little.
- Android: similar photos no longer open a separate page; choose "Similar" to compare groups right on the Photos page.
- Android: the header keeps only ⋯ (sort, unseen only, language). "Unseen only" is now a switch that combines with any scope, such as screenshots or large files.
- Android: thumbnails no longer carry unseen dots; each day shows "seen / total", or "All seen" when done. Photos, Favorites and Trash headers drop their small titles.
- Android: the trash reminder no longer pops up on the Photos page; once the oldest item has been in the trash for 30 days, the "Empty to free up" card on the Trash page says so.
- Android: the Review screen shows only the progress bar by default; tap the photo to show back, date and file name · size, tap again to hide them, and they also hide as soon as you start swiping. The top-right menu is gone.

## [1.3.0] - 2026-10-22

### Added

- 安卓：支持视频。视频和照片一起按日期显示，可以收藏、移入垃圾桶、撤回和清空；只显示首帧，网格右下角和清理页底部显示时长。Android 13+ 会多申请视频权限（与照片同一个系统弹窗），已授权照片的用户启动时补请求一次。
- 安卓：首页筛选新增「截图」「大文件」（≥ 10 MB）「聊天软件存图」（微信 / WhatsApp / Telegram / QQ），右侧显示数量，进清理页后只在筛选结果里翻页。
- 安卓：新增「相似照片」页（筛选菜单最后一项）：拍摄时间相差 10 秒以内、画面相近的照片成组，默认保留像素最高的一张，点缩略图可改，「移走其余 N 张」一键移入垃圾桶并可撤回。
- 安卓：首页筛选新增「那年今天」：往年同月同日的照片和视频，右侧显示数量，没有时不显示这一项。
- 安卓：垃圾桶空状态显示「累计已释放 X」，只计清空后确实从图库删掉的照片。
- 安卓：垃圾桶超过 1 GB 或有照片放了 30 天以上时，照片页底部提醒一次（每 7 天最多一次），「去看看」直接切到垃圾桶。只在 App 内提示，不发系统通知。
- iOS：读屏（VoiceOver）可用性：清理页照片整页朗读拍摄时间，提供「收藏 / 取消收藏」「移入垃圾桶」自定义操作，上下轻扫翻页。
- iOS：只授权了部分照片时，照片页 ⋯ 菜单里多一项「选择更多照片」；系统不再在启动时自动弹出选择提示。
- iOS：新增隐私清单（PrivacyInfo.xcprivacy）：不追踪、不收集数据，声明用到的本地设置存储与系统时钟接口。

### Fixed

- 安卓：在清理页切到后台、进程被系统回收后再回来，显示「加载照片失败」并停在一块没有返回按钮的黑屏：现在先读图库再建立会话，并从上次正在看的那张接着看（它已处理过时就近选一张）；会话确实建立不了时提示后自动回到入口页。
- 安卓：在系统相册或其它 App 里增删照片后，回到 App 不刷新、要重开才能看到变化：回到前台时重新读取图库（2 秒内不重复读）；几个页面同时刷新时旧结果不再覆盖新结果。
- 安卓：存储空间满或配置文件损坏时直接闪退：读写失败按普通失败处理（清理页照片插回原位并提示），损坏的配置文件重置后继续运行。
- 安卓：小结页入场动画没播完就翻走，再翻回来时数字和比例条停在半截。
- 安卓：垃圾桶里打开一张预览再返回，网格跳回顶部；清空垃圾桶的溶解也总是从顶部开始。现在都停在原来的位置。
- 安卓：清理页上下拖一下没过阈值、回弹中马上再点或横滑，顶栏、日期和底部信息可能一直透明。
- 安卓：上滑收藏时两层琥珀余影在照片落入后一帧突然消失，现在会走完各自的路径再淡出（外观、透明度和延迟不变）。
- 安卓：撤回条在上下拖动后重新出现时 4 秒倒计时从头开始，反复拖动能让它一直不消失；现在按真实时间计满 4 秒。
- 安卓：系统语言为阿拉伯语等从右到左的语言时，界面整体镜像而文字仍是英文，手势方向和照片飞向的落点错位；App 只有中英文，统一按从左到右显示。
- 安卓：清理页每滑一张要把整份本地状态文件重写三四次；现在操作、下一张记为看过和滑动计数合成一次写入，翻回已看过的照片不再写文件；照片很多时每次滑动也不再在主线程重建整条翻页序列。
- 安卓：清空垃圾桶的几种收尾问题：Android 8–10 有照片删不掉时，已经删掉的仍显示在垃圾桶里；只授权了部分照片时，清空后留下失效的垃圾桶 / 收藏 / 看过记录；在系统删除确认期间 App 被回收，回来后没有任何结果提示。
- 安卓：照片页长按没生效（列表还没停稳、批量处理中）时接着拖动，仍会按上一次的起点批量选中。
- 安卓：清理页左右翻页动画还没落定时按住改成上下拖，照片会一帧跳回中间；现在剩下的横向位移会弹回去。
- 安卓：系统字体调得很大时，底栏标签、页头和日期标题被裁切或挤出：这些固定尺寸位置的文字缩放有上限（默认字号下外观不变）；多选底栏的「移到垃圾桶」不再折行被裁，垃圾桶多选时右侧的已选大小不再被挤成「1.」。
- 安卓：横屏时左右两侧的系统导航栏 / 挖孔会挡住页面内容。
- 安卓：读屏（TalkBack）可用性：清理页提供「收藏 / 取消收藏、移入垃圾桶、上一张、下一张」自定义操作；照片页缩略图可双击打开、双击按住进入多选；计数整体朗读；语言选项读出「已选中」。
- 安卓：快速滚动网格时，被取消的缩略图请求会改去读取整张原图，白白占用读盘和内存。
- iOS：在系统相册或其它 App 里增删照片、调整「部分照片」的选择后，App 不刷新；从系统设置改了照片权限回来要重开 App。现在都会自动刷新（清理页打开期间先记下，关掉清理页时再刷新）。
- iOS：清空垃圾桶要等整个图库重读完才开始溶解（照片多时要等几百毫秒到几秒），中间还可能闪一下空页面；照片已在系统相册里删掉时清空会出错；任何失败都提示「操作已取消」。现在确认后溶解马上开始，只删还在的照片，只有点了「不允许」才提示已取消，其它失败提示「操作失败」。
- iOS：「清空后可释放」把已经不在图库里的照片也算了进去；在 App 外删掉的照片一直留在收藏 / 垃圾桶 / 看过记录里。现在只算还在的照片，失效记录在完整授权下自动清理（只授权部分照片时不清理）。
- iOS：清理页处理完最后一张时，离场动画和余影还没播就直接换成完成页；现在播完再回入口页，期间仍可撤回。
- iOS：清理页拖到一半被来电、通知中心等系统手势打断时，照片停在半路、顶栏不再出现，下一次滑动可能失效；现在照片弹回原位。
- iOS：收藏 / 移入没有生效时点撤回，会撤回上一张或撤错照片；翻出去几页后再撤回，飞回来的照片是空白。撤回「取消收藏」后照片跳到收藏页最前面，现在回到原来的位置。
- iOS：上滑收藏的两层余影在照片落入时突然整块消失，现在走完各自的路径再淡出；撤回条被上下拖动或小结页暂时藏起、再出现时倒计时细线从满格重来，现在按真实剩余时间接着走。
- iOS：清理页顶部进度条当前格的呼吸从没动过；现在按设计 1.6 秒呼吸（减弱动态效果时常亮），呼吸以 30fps 刷新，不让上下滑多掉帧。小结页入场播完后不再每帧重绘。
- iOS：垃圾桶预览翻过的大图一直占着内存（每张约 9MB），文件名和大小在主线程反复查询；照片页批量移到垃圾桶时逐张同步计算文件大小导致卡顿。
- iOS：横屏时网格、清理页顶栏和底部信息被刘海挡住，垃圾桶预览的方框和教学页说明超出屏幕；小屏或大字号下授权页内容和按钮重叠（现在放不下时可以滚动）。
- iOS：照片 / 收藏网格快速甩动时仍可能误点进清理页（现在滚动中和停稳后约 300ms 内不响应点按）；从收藏页打开照片没有展开动画。
- iOS：没有拍摄时间的照片被归到公元 1 年的一天并生成小结，现在归为「未知日期」；英文界面数量为 1 时露出原始文案 key。

### Changed

- iOS：只支持 iPhone，不再提供 iPad 安装。
- iOS：系统字号最大按 xxxLarge 显示（更大的辅助功能字号不再继续放大），避免固定高度位置的文字被裁切。

---

### Added

- Android: video support. Videos sit alongside photos by date and can be favorited, moved to trash, undone and emptied; only the first frame is shown, with the duration in the grid corner and in the review footer. Android 13+ also asks for video access (same system prompt as photos); users who already granted photo access are asked once on launch.
- Android: new home filters "Screenshots", "Large files" (≥ 10 MB) and "Chat app images" (WeChat / WhatsApp / Telegram / QQ), each with a count; review then pages only through the filtered photos.
- Android: new "Similar photos" page (last item in the filter menu): photos taken within 10 seconds of each other that look alike are grouped, the highest-resolution one is kept by default (tap a thumbnail to change it), and "Remove the other N" moves the rest to the trash with undo.
- Android: new "On this day" home filter: photos and videos from the same date in earlier years, with a count; hidden when there are none.
- Android: the empty trash shows "Freed X in total", counting only items actually removed from the gallery.
- Android: when the trash holds over 1 GB or has items older than 30 days, the Photos page shows a reminder (at most once every 7 days); "Review" jumps to the trash. In-app only, no system notification.
- iOS: VoiceOver support in review: the photo page reads its capture time as one element, offers Favorite/Unfavorite and Move to Trash custom actions, and swiping up or down pages between photos.
- iOS: with limited photo access, the Photos ⋯ menu has a new "Select more photos" entry; the system no longer pops up its own selection prompt on launch.
- iOS: added a privacy manifest (PrivacyInfo.xcprivacy): no tracking, no data collection, and declarations for the local settings storage and system clock APIs used.

### Fixed

- Android: backgrounding the app during review and coming back after the system killed the process showed "Couldn't load photos" and left a black screen with no back button. The library is now loaded before the session starts and review resumes at the photo you were on (or the nearest one if it was already handled); if the session still can't be created the app shows the error and returns to the previous screen.
- Android: photos added or deleted in the system gallery or another app didn't show up until the app was restarted. The library is now re-read when the app returns to the foreground (at most once every 2 seconds), and when several screens refresh at once an older result can no longer overwrite a newer one.
- Android: the app crashed when storage was full or its settings file was corrupted. Read/write failures are now handled like ordinary failures (in review the photo goes back in place with a message), and a corrupted settings file is reset instead of crashing on every launch.
- Android: leaving a day summary page before its intro finished and coming back left the numbers and bars frozen halfway.
- Android: opening a photo in the trash and going back scrolled the grid to the top, and the empty-trash dissolve always started from the top. Both now keep the scroll position.
- Android: after a short vertical drag in review that didn't pass the threshold, tapping or swiping sideways during the bounce-back could leave the top bar, date and bottom info invisible.
- Android: the two amber afterimages of the swipe-up favorite vanished abruptly one frame after the photo landed; they now finish their path and fade out (same look, opacity and delays).
- Android: the undo bar's 4-second countdown restarted whenever the bar reappeared after a vertical drag, so repeated drags kept it alive. It now runs for 4 seconds of real time.
- Android: with a right-to-left system language such as Arabic, the layout mirrored while the text stayed in English, throwing off swipe directions and where photos fly to. The app only ships Chinese and English, so it now always lays out left to right.
- Android: each swipe in review rewrote the whole local state file three or four times. The action, marking the next photo as seen and the swipe counter are now one write, paging back to an already-seen photo no longer writes at all, and with large libraries a swipe no longer rebuilds the whole page sequence on the main thread.
- Android: several empty-trash edge cases: on Android 8–10, when some photos couldn't be deleted, the ones that were deleted still showed in the trash; with partial photo access, emptying left stale trash/favorite/seen records behind; and if the app was killed while the system delete dialog was open, there was no result message on return.
- Android: dragging after a long press in Photos that didn't take effect (list still settling, batch in progress) still multi-selected from the previous anchor.
- Android: pressing during an unfinished page-flip animation in review and then dragging vertically made the photo jump back to center in one frame; the leftover horizontal offset now springs back.
- Android: with a very large system font, bottom-bar labels, page headers and day headers were clipped or pushed out. Text in these fixed-size spots now has a scaling cap (no change at the default size). "Move to trash" in the selection bar no longer wraps and gets cut off, and the selected size in Trash selection is no longer squeezed to "1.".
- Android: in landscape, the system navigation bar or display cutout on the left/right covered page content.
- Android: TalkBack accessibility: review offers custom actions (favorite/unfavorite, move to trash, previous, next); grid thumbnails can be double-tapped to open and double-tap-held to start multi-select; counters are read as one number; language options announce "selected".
- Android: when scrolling the grid quickly, cancelled thumbnail requests fell back to reading the full original image, wasting disk reads and memory.
- iOS: adding or deleting photos in the Photos app or another app, or changing the limited-access selection, didn't refresh the app, and changing photo permission in Settings needed a restart. Both now refresh automatically (while review is open the change is held until review closes).
- iOS: emptying the trash waited for the whole library to reload before the dissolve started (hundreds of ms to seconds on large libraries) and could flash an empty page; it failed when some photos had already been deleted in the Photos app; and every failure said "cancelled". The dissolve now starts right after confirmation, only photos that still exist are deleted, "cancelled" appears only when you tap Don't Allow, and other failures say the action failed.
- iOS: "can free" counted photos that were no longer in the library, and photos deleted outside the app stayed in the favorite/trash/seen records forever. Only existing photos are counted now, and stale records are cleaned up under full access (never under limited access).
- iOS: finishing the last photo in review replaced the stage with the done page before the exit animation and afterimages played. They now finish before returning, and undo still works meanwhile.
- iOS: when a system gesture (incoming call, Notification Center, etc.) interrupted a review drag, the photo stayed stuck midway, the top bar stayed hidden and the next swipe could be swallowed. The photo now springs back.
- iOS: tapping Undo after a favorite/trash action that didn't take effect could undo the wrong photo, and undoing after paging several photos away flew back a blank image. Undoing an unfavorite moved the photo to the top of Favorites; it now returns to its original place.
- iOS: the two swipe-up favorite afterimages vanished abruptly as the photo landed; they now finish their paths and fade out. When the undo bar reappeared after a vertical drag or a summary page, its countdown line restarted from full; it now continues from the real time left.
- iOS: the breathing glow on the progress bar's current cell never animated. It now breathes over 1.6 s as designed (steady with Reduce Motion), updated at 30 fps so it doesn't add dropped frames to vertical swipes. The day summary page also stops redrawing every frame once its intro has played.
- iOS: trash preview kept every viewed full-size image in memory (about 9 MB each) and looked up file names and sizes on the main thread repeatedly; moving a batch to the trash from the photo grid stalled while it computed each file size.
- iOS: in landscape, the grids, review top bar and bottom info went under the notch, and the trash preview square and tutorial text ran off screen. On small screens or with large text the permission page overlapped its buttons; it now scrolls when the content doesn't fit.
- iOS: fast flings on the Photos/Favorites grids could still open review by accident (taps are now ignored while scrolling and for about 300 ms after the grid settles), and opening a photo from Favorites had no expand animation.
- iOS: photos without a capture date were grouped into a day in year 1 with its own summary; they now go under "Unknown date". With a count of 1, the English UI showed a raw string key.

### Changed

- iOS: iPhone only; the app is no longer offered for iPad.
- iOS: text follows the system size up to xxxLarge (larger accessibility sizes stop growing) so text in fixed-height spots isn't clipped.

## [1.2.2] - 2026-10-17

### Added

- 首个 iOS 版（`ios/`，SwiftUI，iOS 17+）：照片 / 收藏 / 垃圾桶三个页面、全屏清理（左右翻页、上滑收藏、下滑移入 App 内垃圾桶、撤回、当天小结页）、长按多选与拖选、清空垃圾桶走系统删除确认、简体中文和英文，交互与「暗房」视觉对齐安卓版。目前需用 Xcode 从源码构建，Release 不附 iOS 安装包。

### Fixed

- 照片网格滚动时新格子先灰一下、很久才出图：显影错开只用于网格首屏，滚动进来的格子解码后直接显示（不再等最多 660ms 再花 520ms 从灰到彩）；缩略图改取系统缩略图（Android 10+），不再每格解码整张原图；网格格子去掉多余的淡入；首屏显影每次启动只播一次，切换 Tab 或从清理页返回时缩略图直接从内存显示，不再重新变灰显影。
- 照片 / 收藏网格快速上下甩动时，惯性抬手容易误点进清理页：滚动中及停稳后约 300ms 内忽略点按和长按。
- 启动时申请屏幕最高刷新率，高刷机上滚动不再被锁在约 60fps。
- 清空垃圾桶时最后一张照片停在半溶解、直到网格收起：溶解时钟少走了一个步长（60ms），现在时钟覆盖最后一个可见格子的起点再加完整的 380ms，每张都溶解完才收起；单格时长和 60ms 步长不变。

### Changed

- 清理页上滑收藏 / 下滑移到垃圾桶松手后（以及点撤回后），底部导航胶囊不再作为落点浮现约 1.6s；清理页全程不显示导航，离场动画、提示圆钮、琥珀光与下一张升起不变。
- 上滑收藏离场的两层余影改为照片本身的半透明副本（透明度 0.4 / 0.18，延迟 50 / 100ms），带 1px 琥珀描边与向下偏移的琥珀光晕（对应设计稿动效 04），不再是两块纯色琥珀方块；时长与路径不变。

---

### Added

- First iOS version (`ios/`, SwiftUI, iOS 17+): Photos, Favorites and Trash tabs, full-screen review (left/right paging, swipe up to favorite, swipe down to the in-app trash, undo, day summary pages), long-press multi-select with drag-select, emptying the trash through the system delete prompt, and Simplified Chinese and English, matching the Android app's interactions and darkroom design. For now it must be built from source with Xcode; releases do not include an iOS build.

### Fixed

- Scrolling the photo grid showed gray cells that took a long time to fill in: the staggered develop now only applies to the first screen, cells scrolled in show as soon as they decode (instead of waiting up to 660 ms and then fading from gray over 520 ms), thumbnails come from the system thumbnail cache on Android 10+ instead of decoding each full-size original, and the redundant crossfade on grid cells is gone. The first-screen develop now plays once per launch; switching tabs or coming back from review shows thumbnails straight from memory instead of graying them out again.
- Fast vertical flings on the Photos / Favorites grids no longer open review by accident: taps and long-presses are ignored while scrolling and for about 300 ms after the grid settles.
- On launch the app requests the display's highest refresh rate so scrolling is not capped near 60 fps on high-refresh phones.
- Emptying the trash left the last photo frozen half-dissolved until the grid cleared: the dissolve clock stopped one stagger step (60 ms) early. It now runs to the last visible tile's start plus the full 380 ms, so every tile finishes before the grid clears; per-tile duration and the 60 ms stagger are unchanged.

### Changed

- In review, releasing a swipe up (favorite) or down (trash), or tapping Undo, no longer floats the bottom nav capsule in as a landing cue for about 1.6 s; the nav stays hidden throughout review. The exit animation, release cue, amber glow and next-photo rise are unchanged.
- The two afterimages trailing a swipe-up favorite are now semi-transparent copies of the photo itself (opacity 0.4 / 0.18, delayed 50 / 100 ms) with a 1 px amber ring and a downward amber glow, matching motion mockup 04, instead of two solid amber blocks. Timing and path are unchanged.

## [1.2.1] - 2026-10-15

### Fixed

- 照片页顶栏张数很大时（如英文「12,655 photos · 12,655 unseen」）文字重叠、挤到右侧按钮下面：标题区占满按钮左侧剩余宽度，放不下时「未看 / 共」小字换到大数字下方一行。
- Android 13+ 点「⋯ → 语言」会跳到系统语言设置，部分 ROM 落到「添加语言」页并提示更改系统语言：现在所有版本都用 App 内语言弹层。
- 切到英文后无法切回中文：13+ 直接读写系统应用语言设置，弹层始终显示当前实际语言，跟随系统 / English / 简体中文可任意来回切，包括在系统设置或 adb 里改过之后。

### Changed

- 英文界面顶栏（照片 / 收藏 / 垃圾桶 / 多选）的大数字后不再写「photos」，小标题已说明；中文保留「张」。

---

### Fixed

- Large counts in the Photos header (e.g. "12,655 photos · 12,655 unseen") overlapped and slid under the header buttons: the title area now takes the remaining width and the unseen/total text moves to its own line when it doesn't fit.
- On Android 13+, "⋯ → Language" opened system language settings, which on some ROMs landed on the "Add language" list offering to change the system language: the in-app language sheet is now used on every version.
- After switching to English it was impossible to switch back to Chinese: on 13+ the app now reads and writes the system per-app locale directly, the sheet always shows the actual current language, and Follow system / English / 简体中文 round-trip freely, including after changes made in system settings or via adb.

### Changed

- In English, the big number in the Photos / Favorites / Trash / selection headers no longer repeats "photos" (the title already says it); Chinese keeps 张.

## [1.2.0] - 2026-10-15

### Added

- 界面支持简体中文和英文，默认跟随系统语言（中文系统显示简体中文，繁体中文系统也显示中文，其他语言显示英文）。
- 照片页顶栏新增「⋯」菜单，可切换语言：Android 13+ 跳到系统「应用语言」设置，Android 8–12 在 App 内选择「跟随系统 / 简体中文 / English」，切换后立即生效、不丢失当前页面。

### Changed

- 日期、数字和文件大小按界面语言格式化（如英文「Sep 21」「Mon · 07:42」）。

---

### Added

- Simplified Chinese and English UI, following the system language by default (Chinese systems, including Traditional Chinese, show Simplified Chinese; all others English).
- New "⋯" menu in the Photos header to switch language: on Android 13+ it opens the system per-app language settings; on Android 8–12 an in-app sheet offers Follow system / 简体中文 / English. Changes apply immediately without leaving the current screen.

### Changed

- Dates, numbers and file sizes are formatted for the UI language (e.g. "Sep 21", "Mon · 07:42" in English).

## [1.1.0] - 2026-10-14

### Added

- 照片页长按多选，支持拖动连选（靠近边缘自动滚动）和按天全选。
- 多选操作栏可批量收藏、批量移入 App 内垃圾桶，撤回胶囊可整批撤回。

---

### Added

- Long-press multi-select on the photo grid, with drag-select (auto-scrolls near the edges) and per-day select-all.
- Batch favorite and batch move to the in-app trash from the selection bar, with an undo capsule that reverts the whole batch.

## [1.0.0] - 2026-10-13

首个公开版本。First public release.

### Added

- 照片页按年、按天分组，带未看标记，支持最新 / 最早排序和「仅未看过」筛选。
- 全屏清理：跨天连续左右翻页，上滑收藏、下滑移入 App 内垃圾桶，按距离或快速甩动触发，过阈值有触感反馈。
- 每次操作后显示撤回条；快速连续滑动排队执行，不丢操作。
- 一天至少 6 张且全部看完后，在两天之间插入当天小结页。
- 收藏页；在收藏里上滑取消收藏。
- 垃圾桶页：可释放空间汇总、多选恢复、全屏预览，清空前二次确认并走系统删除授权。
- 双指和双击缩放，网格到清理页的共享元素过渡，Android 14+ 预测性返回。
- 首次授权页（Android 14+ 支持部分照片访问）和滑动教学。
- 「暗房」暗色设计系统，按 API 等级优雅降级，遵循系统动画缩放。
- 无网络权限，所有状态只存在本地 DataStore。

---

### Added

- Photo grid grouped by year and day, with unseen markers, newest/oldest sorting and an "unseen only" filter.
- Full-screen review: continuous left/right paging across days, swipe up to favorite, swipe down to move to the in-app trash, distance or fling to trigger, haptic feedback at the threshold.
- Undo bar after each action; rapid consecutive swipes are queued without dropping actions.
- Day summary page inserted between days once a day with at least 6 photos has been fully reviewed.
- Favorites tab; swiping up in favorites removes the favorite.
- Trash tab with free-space summary, multi-select restore, full-screen preview and empty-trash with confirmation and the system delete prompt.
- Pinch and double-tap zoom, shared-element transition from grid to review, predictive back on Android 14+.
- First-use permission screen (with partial photo access on Android 14+) and a swipe tutorial.
- Dark "darkroom" design system with graceful degradation by API level and respect for the system animation scale.
- No network permission; all state stored locally in DataStore.

[Unreleased]: https://github.com/winterszhangdong/cleanphotos/compare/v1.7.16...HEAD
[1.7.16]: https://github.com/winterszhangdong/cleanphotos/compare/v1.7.15...v1.7.16
[1.7.15]: https://github.com/winterszhangdong/cleanphotos/compare/v1.7.14...v1.7.15
[1.7.14]: https://github.com/winterszhangdong/cleanphotos/compare/v1.7.13...v1.7.14
[1.7.13]: https://github.com/winterszhangdong/cleanphotos/compare/v1.7.12...v1.7.13
[1.7.12]: https://github.com/winterszhangdong/cleanphotos/compare/v1.7.11...v1.7.12
[1.7.11]: https://github.com/winterszhangdong/cleanphotos/compare/v1.7.10...v1.7.11
[1.7.10]: https://github.com/winterszhangdong/cleanphotos/compare/v1.7.9...v1.7.10
[1.7.9]: https://github.com/winterszhangdong/cleanphotos/compare/v1.7.8...v1.7.9
[1.7.8]: https://github.com/winterszhangdong/cleanphotos/compare/v1.7.7...v1.7.8
[1.7.7]: https://github.com/winterszhangdong/cleanphotos/compare/v1.7.6...v1.7.7
[1.7.6]: https://github.com/winterszhangdong/cleanphotos/compare/v1.7.5...v1.7.6
[1.7.5]: https://github.com/winterszhangdong/cleanphotos/compare/v1.7.4...v1.7.5
[1.7.4]: https://github.com/winterszhangdong/cleanphotos/compare/v1.7.3...v1.7.4
[1.7.3]: https://github.com/winterszhangdong/cleanphotos/compare/v1.7.2...v1.7.3
[1.7.2]: https://github.com/winterszhangdong/cleanphotos/compare/v1.7.1...v1.7.2
[1.7.1]: https://github.com/winterszhangdong/cleanphotos/compare/v1.7.0...v1.7.1
[1.7.0]: https://github.com/winterszhangdong/cleanphotos/compare/v1.6.1...v1.7.0
[1.6.1]: https://github.com/winterszhangdong/cleanphotos/compare/v1.6.0...v1.6.1
[1.6.0]: https://github.com/winterszhangdong/cleanphotos/compare/v1.5.5...v1.6.0
[1.5.5]: https://github.com/winterszhangdong/cleanphotos/compare/v1.5.4...v1.5.5
[1.5.4]: https://github.com/winterszhangdong/cleanphotos/compare/v1.5.3...v1.5.4
[1.5.3]: https://github.com/winterszhangdong/cleanphotos/compare/v1.5.2...v1.5.3
[1.5.2]: https://github.com/winterszhangdong/cleanphotos/compare/v1.5.1...v1.5.2
[1.5.1]: https://github.com/winterszhangdong/cleanphotos/compare/v1.5.0...v1.5.1
[1.5.0]: https://github.com/winterszhangdong/cleanphotos/compare/v1.4.0...v1.5.0
[1.4.0]: https://github.com/winterszhangdong/cleanphotos/compare/v1.3.0...v1.4.0
[1.3.0]: https://github.com/winterszhangdong/cleanphotos/compare/v1.2.2...v1.3.0
[1.2.2]: https://github.com/winterszhangdong/cleanphotos/compare/v1.2.1...v1.2.2
[1.2.1]: https://github.com/winterszhangdong/cleanphotos/compare/v1.2.0...v1.2.1
[1.2.0]: https://github.com/winterszhangdong/cleanphotos/compare/v1.1.0...v1.2.0
[1.1.0]: https://github.com/winterszhangdong/cleanphotos/compare/v1.0.0...v1.1.0
[1.0.0]: https://github.com/winterszhangdong/cleanphotos/releases/tag/v1.0.0
