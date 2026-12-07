# AGENTS.md

## 原则

- 任何时候，先讲重点，其次才是细节。
- 你是这个代码库的主人，要对你写的代码负责，而不是每次只为了解决问题而解决问题。
- 我不太关心代码细节，跟我沟通不需要讲大量代码细节，我更关心方向和功能表现（设计）。

## 项目

「理照 CleanPhotos」，开源的相册清理 App，一次只看一张：上滑移进 App 内垃圾桶，下滑收藏或放进相册（底片袋），操作后可以撤回，操作前不弹确认框。

仓库里有两个平台：

- 安卓：`app/`，Kotlin + Jetpack Compose，已发布。
- iOS：`ios/`，SwiftUI，功能与安卓对齐。结构和命令见 `ios/README.md`。

`docs/` 是两个平台共用的规格，平台差异写在同一段里（「iOS ……」）：

```text
docs/product.md       产品目标、页面和用户可见规则
docs/interaction.md   交互逻辑
docs/ui-design.md     视觉、动效和逐屏 UI 规格（「暗房」）
docs/architecture.md  工程架构
docs/data-model.md    数据结构和接口
docs/test-plan.md     测试设计
```

- 业务行为以 `docs/*.md` 为准。视觉和动效以 `docs/ui-design.md` 和 token 为准（安卓 `core/design`，iOS `ios/CleanPhotos/Design`）。文档和代码不一致时先按代码，再回头修文档。
- 原始设计稿 `docs/design-draft-v2/` 只在本机，不提交，不复制进 worktree。
- 用户没说是哪个平台时，先从上下文判断（最近在改哪一端、提到的页面在哪一端）。判断不了就问，不要默认安卓。

## 协作

- 用户在提问、追问可行性或问「你打算直接开干？」时，先回答问题，等用户明确同意再动手改代码。用户说「只写文档」时，不碰代码。
- 用户提出疑问不等于否定。带着自己的判断讨论利弊，不要对方问一句就改一版。
- 设计讨论直接给出一个最推荐的方案和理由，不要平铺多个方案让用户做选择题（真有绕不开的取舍才简短提一句备选）；用户确认方向、明确要图时再画。
- 用户说「不满意」「点太多」时，先从整体想清楚信息架构和每种使用意图的路径，再给方案，不要一轮轮打补丁。
- 极简是去掉重复和噪音，不是把功能入口藏起来或做成会消失的推荐位。用户主动要去的地方必须常驻、位置固定。
- 用户说某处「没有动画」「不好看」时，先看用户实际盯着的那个画面（往往是等待态、中间态），不要只改结果出现的那一刻。

## 架构（安卓）

调用链：

```text
Compose → ViewModel → UseCase → Repository → DataSource（MediaStore / DataStore / 文件）
```

- Compose 只负责界面渲染和事件回调，不访问 Repository 或 MediaStore，不写业务逻辑。
- ViewModel 负责页面状态和业务调度；UseCase 负责单一业务动作；Repository 负责数据抽象。
- MediaStore 和 DataStore 只在 data 层访问。
- 技术栈见 `docs/architecture.md`。引入新的库先问。

## 架构（iOS）

- 分层见 `ios/README.md`「目录」：系统相册读写和本地存储在 `Data`，与 UI 无关的规则放 `Domain` 并写单元测试，页面在 `Features`。
- 高频手势的位移不要写在页面自己的 `@State` 上，也不要用包住整页的 `withAnimation`

## 设计与动效（两个平台都适用）

- 颜色语义：琥珀只表示收藏；移到垃圾桶及相关状态只用中性的退影灰；删除红只用于不可逆操作（清空、永久删除确认）。高频操作（左右切换、上滑移到垃圾桶、下滑收入底片袋）不能出现红色或警示色。「取消收藏」「更多」不是收藏，也不用琥珀。
- 颜色、字体、间距、圆角、动效参数（时长、曲线、弹簧）集中在 token 里，数值与 `docs/ui-design.md` 一致；业务代码里不写魔法数字。
- 遵守系统「移除动画」/「减弱动态效果」设置。安卓按 API 等级降级只按 `docs/ui-design.md` 2.6 的分级来做（`core/design/ApiTier.kt`）。
- 安卓额外：
  - 动画值只在 `graphicsLayer {}` lambda、绘制或 layout 阶段读取，不能触发重组。
  - 清理页所有手势（上下滑、左右滑、缩放、双击）放在同一个 `pointerInput` 里统一判定。
  - 清理页禁止使用 `SubcomposeAsyncImage + crossfade`。

## 代码

- 不为想象出来的情况写兜底代码，预想之外的问题直接出错，趁早暴露。
- 已知的系统不稳定要处理，并且不能悄悄吞成默认值。例子：MediaStore 卷刚启动时还没挂上，查询返回 null 不等于空图库。
- 代码里有原因不明显的写法时（为什么不能换成看起来更简单的做法），在那一行写一两句注释：不能怎么做，否则会出什么问题。不写日期和排查经过。能写成单元测试的约束优先写测试。
- 改代码时顺带看一眼改动范围里的注释。和新代码不符的要改掉或删掉，过时的注释比没有注释更糟。
- Kotlin 里 `catch (e: Exception)` 之前先单独 `catch (e: CancellationException) { throw e }`。
- 开源仓库里不写本机信息：手机 UDID、模拟器编号、Team ID、个人路径。设备默认用当前连上的那一台。`make android-install-release` 连着多台时在终端里选，也可以 `ANDROID_SERIAL=` 指定。iOS 多台时用 `IOS_DEVICE=`、`IOS_SIMULATOR=` 指定。

## 命令

全部命令用 `make help` 查看。常用的：

```bash
make test                     # 安卓单元测试
make lint                     # 安卓 Lint
make android-install-release  # 装安卓 release 包
make ios-install-release      # 装 iOS release 包到连着的 iPhone
make ios-install-sim          # 装 iOS debug 包到模拟器
```

判断动效是否流畅只看 release 包，debug 包同样的动画会明显更卡。装真机前先让用户解锁手机。验收和排查卡顿的做法见 `docs/test-plan.md` 0.1.1。

## 完成任务后

- 改了动效、手势、滑动或画面，交差前要在真机或模拟器上实际操作一遍，必要时录屏取帧。单元测试通过不等于动效对了。
- 验收界面按真人手指和视觉层级看：主操作热区至少 48dp，和已有控件同一体系，在亮画面上看得清。叠在列表上的顶栏要滚到中间再拨回来看。
- 同步文档：
  - 业务行为改了，改 `docs/product.md`、`docs/interaction.md`、`docs/data-model.md`、`docs/test-plan.md` 里相关的部分。
  - 画面、组件或颜色改了，改 `docs/ui-design.md`。
  - 新增 DataSource / Repository / 权限 / feature 目录，改 `docs/architecture.md`。
  - 对外的权限变化，同步 `README.md`、`README.zh-CN.md`、`PRIVACY.md`。
  - 给子代理或 worker 写任务说明时，也按这张清单列出要同步的文档。
  - 公开 README 只写使用者要知道的事（这是什么、怎么装、权限和删除边界、怎么构建）。宣传片和官网的事写在 `promo/README.md`、`site/README.md`。
- 做完的计划、进度记录不留在仓库里，规格以 `docs/*.md` 为准。
- 检查是否误改无关文件，不要提交与当前任务无关的变更。
- 收到用户纠正后，把它落到以后真正会被看到的地方，不另外记一份：
  - 产品或设计决定：改 `docs/*.md`，被推翻的旧说法一起改掉。
  - 某段代码必须这样写：在那段代码上写注释，能测的写测试。
  - 协作方式：改本文件。
  - 环境或工具的坑：修脚本或 Makefile，修不了就写在对应的 README 或 `docs/test-plan.md` 0.1.1。

## git

1. 没有用户允许，不要自己 git commit。
2. 发布 APK 只由 GitHub Actions 在 `v*` 标签上签名，不在本机签名后上传。
3. 提交说明用中文，写清这次改动的来源（哪份文档、哪次需求或问题）、背景和修改内容。
4. 格式：

   ```text
   修改内容概要

   - 修改点1
   - 修改点2
   - 修改点3
   ```
