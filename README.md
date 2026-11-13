# YPlayer

HarmonyOS 7（API 26+）**原生本地 / 私有网络视频播放器**：无服务端、无片源、无广告、无账号、不改原片；默认不联网，用户可主动连接自己的 NAS / WebDAV / DLNA（V2.0）。

> 项目名：**YPlayer**（目录同名）；bundle 标识仍为 `com.linksc.yvideo`（改包名会导致升级/签名断链）；默认片库目录为 `Download/YPlayer`。
> 中文名：**Y播放器**。由来：用户 IP「有谱」拼音首字母 yp 易联想到「约炮」，故只取 Y。

---

## 文档索引（完整导航见 [`docs/00-文档索引.md`](docs/00-文档索引.md)）

| 编号 | 文档 | 内容 |
|---|---|---|
| 00 | [`docs/00-文档索引.md`](docs/00-文档索引.md) | **文档导航**：阅读顺序、命名规则、维护规则 |
| 01 | [`docs/01-决策-决策与偏好总览.md`](docs/01-决策-决策与偏好总览.md) | **先读这个**：命名/品牌、功能决策 D1–D7、UI 偏好、V2.0 决策补录、明确不做 |
| 02 | [`docs/02-方案-功能方案-v1.md`](docs/02-方案-功能方案-v1.md) | v1 功能基线（FR-01…FR-10、`[未验证]`、验收口径） |
| 03 | [`docs/03-方案-设备适配-v1.md`](docs/03-方案-设备适配-v1.md) | 设备矩阵、一多断点、形态专项、OS7/API 26 能力 |
| 04 | [`docs/04-规划-V2.0功能开发手册.md`](docs/04-规划-V2.0功能开发手册.md) | **V2.0 开发基线**：手势/字幕/音轨/网络位置/多端/商业化/验收 |
| 05 | [`docs/05-调研-竞品功能调研-2026-11-13.md`](docs/05-调研-竞品功能调研-2026-11-13.md) | iOS/Android 播放器拆解、功能矩阵、鸿蒙可行性、设计借鉴 |
| 06 | [`docs/06-研发-实现说明.md`](docs/06-研发-实现说明.md) | **接手必读**：当前代码真实行为、扫描/导入/删除、播放与隐私 |
| 07 | [`docs/07-研发-踩坑记录.md`](docs/07-研发-踩坑记录.md) | 构建、文件权限、沉浸光感、布局安全区、交互踩坑 |
| 08 | [`docs/08-研发-导入方案-讨论稿.md`](docs/08-研发-导入方案-讨论稿.md) | 导入三种方案与安全语义（外部目录只读/移出索引） |
| 09 | [`docs/09-审核-代码审核报告-2026-11-13.md`](docs/09-审核-代码审核报告-2026-11-13.md) | **代码审核**：8 个 P0、21 个 P1、文档漂移、修复顺序、真机清单 |
| 10 | [`docs/10-用户-使用说明手册.md`](docs/10-用户-使用说明手册.md) | **用户手册**：安装/片库/播放/字幕/网络位置/FAQ |
| 11 | [`docs/11-研发-SMB-WebDAV技术Spike计划.md`](docs/11-研发-SMB-WebDAV技术Spike计划.md) | **技术验证**：SMB/WebDAV/本地代理/4K seek 的 5 天 spike 与 go/no-go |
| — | [`ui/阔直板-v4.html`](ui/阔直板-v4.html) | UI 研究稿（阔直板 Pura X View，744×440 vp） |
| — | [`ui/icon/`](ui/icon/) | Logo 源文件（抽象 Y monogram：三边等长 120° 等分）。**仅两个源文件**：白底 `y-icon.svg`（＝App 图标）、黑底 `y-icon-dark.svg`；历史设计已全部废弃删除 |

---

## 功能范围（摘要，细节见功能方案）

- **D1** 默认 `Download/YPlayer` + 递归文件树；系统选择器 / 图库 / 系统分享三条导入入口统一进索引。
- **D2** MOV/AVI 必须硬保证：系统清单内格式走 `AVPlayer`；MOV/AVI 走**自研 demuxer + 系统硬解 + XComponent**（独立开源）。
- **D3** 纯 ArkTS `Intl.Collator` 自然排序；同一份排序结果同时驱动列表与连播。
- **D4** 最后一集停止、记录进度、支持小窗播放。
- **D5** 系统媒体音量（`AVVolumePanel`）+ 应用音量单独调节（双通道）。
- **D6** 已降级：先前「画面色块」源自片源本身，非播放器造成，**不必特意强调**；v1 播放永远等于片源清晰度，画质增强延后。
- **D7** 画中画、闪控窗、碰一碰、平行视界 v1 全接入。

---

## 技术栈与架构

- 语言/框架：ArkTS + ArkUI（Stage 模型），`minAPIVersion = 26`，不做低版本分支。
- **双路径播放内核**：
  - 系统清单内格式（mp4/m4v/mkv/ts/flv）→ `AVPlayer`（见 `service/PlayerController.ets`）。
  - MOV/AVI → **自研 demuxer（容器层）+ `OH_VideoDecoder` Surface 硬解 + XComponent**（见 `service/DemuxPlayer.ets`，Native 层独立仓库）。
- 模块划分：
  - `model/`：媒体项结构、自然排序、递归扫描。
  - `service/`：播放控制、双音量、导入、小窗状态机（None/PiP/FloatView，平台互斥）。
  - `common/`：主题、断点、常量、`Glass`（API 26 沉浸光感材质实例）。
  - `components/`：胶囊 Dock、列表/宫格项、矢量图标集 `YIcon`、选集面板。
  - `pages/`：外壳页 `Index`（四个 Tab 常驻）、首页/收藏/最近/设置、播放页。

> 全部为**可运行实现**，已用本机 DevEco 26.0.0（hvigor 7.26.8 / SDK 26.0.0）编译通过；真机行为按 §真机验证清单核对。

---

## 项目结构

> 项目目录名为 `YPlayer`；默认片库目录为 `Download/YPlayer`。

```
YPlayer/
├── AppScope/
│   ├── app.json5
│   └── resources/base/
│       ├── element/string.json          # app_name = Y播放器
│       ├── media/                       # app_icon / foreground / background（Logo）
│       └── profile/
├── entry/
│   ├── oh-package.json5  build-profile.json5  hvigorfile.ts  obfuscation-rules.txt
│   └── src/main/
│       ├── module.json5
│       ├── ets/
│       │   ├── entryability/EntryAbility.ets
│       │   ├── common/{YLogger,Constants,Theme,Breakpoint,Glass}.ets
│       │   ├── model/{MediaItem,Sort,MediaScanner}.ets
│       │   ├── service/{PlayerController,DemuxPlayer,ImportManager,WindowManager}.ets
│       │   ├── viewmodel/LibraryVM.ets
│       │   ├── components/{CapsuleDock,MediaRow,MediaGrid,YIcon,EpisodePanel,ImmersiveButton,ContinueBar}.ets
│       │   └── pages/{Index,HomePage,PlayerPage,SettingsPage,FavoritesPage,RecentPage}.ets
│       └── resources/base/{element,color,media,profile}/
├── docs/                                # 功能方案 / 设备适配 / 决策与偏好
├── ui/                                  # UI 研究稿 + Logo
├── build-profile.json5  oh-package.json5  hvigorfile.ts  code-linter.json5  .gitignore
└── README.md
```

---

## 开发环境与构建

- DevEco Studio 26.0.0+（对应 SDK 26.0.0 / HarmonyOS 7）。
- 真机/模拟器：API 26 及以上（手机、平板、2in1、智慧屏）。
- 构建：
  ```bash
  # 使用 hvigor（需 Node + DevEco 命令行或 IDE）
  hvigorw assembleHap --mode debug
  ```
- 首次运行需在 DevEco 中配置签名（`build-profile.json5` 的 `signingConfigs` 当前为空，需补）。

---

## 设计约束速览（「要啥样 / 不想要啥样」）

- ✅ 符合直觉优先：点击呼出上下栏、5s 自动隐藏、进度条可拖、长按 2x 不做特殊颜色标识、选集用列表、返回/功能按钮用沉浸光感圆按钮。
- ✅ HMTrans 只参考「设置页排列与分块」，不参考其配色/整体风格。
- ✅ 沉浸光感只作用于 UI 组件，播放 Surface 不施加材质。
- ✅ 底部悬浮胶囊 Dock：首页 / 收藏 / 最近 / 设置。
- ❌ 不为「不雷同」改掉主流视频 App 通用范式；❌ 不倒推 UI、不复用旧 UI 版本、不用暖橙（amber 图标底色已弃用）；❌ 阔折叠形态已作废，首版锁定阔直板 Pura X View。

---

## 实施状态（v1 首版代码，待真机验证）

**已实现（可用）**
- 应用外壳：`pages/Index.ets` 单页承载四个 Tab（首页/收藏/最近/设置），**Dock 只渲染一次**，切页不重建、不丢 Dock；`router.replaceUrl` 换页方案已废弃。
- 真全屏：`setWindowLayoutFullScreen(true)` + 系统栏透明 + `safeTop/safeBottom`（由 `getWindowAvoidArea` 换算 vp）让位，页面背景直铺到屏幕边缘，无顶部/底部分割带。
- 沉浸光感：**底部胶囊 = 一级 `HdsTabs` + `barFloatingStyle`**，参数逐项对齐本地 HMTrans（宿主 88 / barHeight 52 / barBottomMargin 24 / 菜单项 66×44 / 图标 21 / 文字 10 / 透明 gradientMask / **IMMERSIVE + EXQUISITE** / thermoCtrl）；真实页面直接作为 `TabContent`（整页即材质采样宿主），选中态只做颜色高亮、无背景色/光晕；**不做模拟器材质降级**（EXQUISITE 才有折射、边缘光与点击点光源）。页面切换动效 280ms。首页「导入｜排序｜显示」放进 **Navigation 自定义标题栏**（标题栏透明 + `Material.empty`），三个胶囊挂 `ImmersiveMaterial(THIN + interactive + lightEffect)` —— 官方文档规定普通内容区的 `systemMaterial` 不生效，只有 Navigation 标题栏 / Tabs 底部 TabBar 内的组件才生效；同时**不设置** `backgroundColor`/`backgroundBlurStyle`（会盖住材质层）。`module.json5` 保持应用级 `ohos.arkui.UIMaterial.state = enable`。
- 片库首页：`DocumentPickerMode.DOWNLOAD` 零点击建 `Download/YPlayer` + `fs.listFile` 递归扫描；文件夹钻取；内容区只放文件/文件夹；空目录显示空状态图标 + 「当前没有内容」；顶部悬浮功能栏 = 导入 / 排序方式（176vp 窄胶囊）/ 显示方式（列表·宫格）；排序下拉用**原生 `Menu/MenuItem`**（`Placement.Bottom`，与胶囊左右对称）。
- 排序三档：名称 / 导入时间 / 类型；后两者以自然排序为次序条件（`Intl.Collator`）。
- 播放页：AVPlayer（mp4/m4v/mkv/ts/flv）+ XComponent Surface；点击呼出 / 5s 自动隐藏；可拖进度条；0.5/1/1.5/2 倍速 ＋ 长按 2x（下滑锁定、再下滑取消，中性提示）；选集悬浮半透明面板；自动连播（最后一集停止）；进度持久化；AVVolumePanel ＋ 应用音量双通道；AVSession 播控中心；MOV/AVI 明确报因（绝不静默失败）。
- 设置页：分类小标题左对齐在卡片上方，卡片行高 56、无分隔线；可修改项（主题 / 默认倍速）用**原生 `Select`**（菜单跟随选择框、选中项主题色，不再点一下切下一项）；动作行用按钮（立即执行 / 待接入）而不是箭头；内容滚到底与胶囊上沿只隔 12vp。
- 收藏 / 最近：本地星标、播放记录（零账号）。
- 一多：窗口宽度断点（xs–xl）驱动宫格列数 / 面板宽度 / Dock 宽度 / 留白；`deviceTypes` phone/tablet/2in1/tv；一次开发多端部署。
- 应用接续：`onContinue` 携带播放状态（对端需装本 App）。

**桩位（接口就位，真机验证后替换）**
- 画中画 / 闪控窗：互斥状态机已就位，`PiPWindow` / `floatView` 待真机 SDK 接入（`service/WindowManager.ets`）。
- 投播 AVCast：入口未挂接；服务卡片未实现；平行视界 easyGo schema 待真机确认。
- MOV/AVI 自研 Native demuxer：独立仓库，对接接口见 `service/DemuxPlayer.ets`。
- 图库导入：P1。

---

## 真机验证清单（P0，`[未验证]`）

1. `DocumentPickerMode.DOWNLOAD` 在 Phone 零点击创建 `Download/YPlayer` 并递归遍历（§0.1-①）。
2. MOV/AVI 自研 demuxer 在真机的容器解析 + 系统硬解性能（§0.1-②）。
3. 应用音量 `setAppVolumePercentage` 的 `APP_INDIVIDUAL` 模式可用性（§0.1-③）。
4. 本地文件投播到电视的 `file://` URI 远端可达性（§5.3）。
5. 碰一碰接收端 Phone 无响应 → `getSharedData` 兜底的完整性（§0.1-⑤）。

---

## V2.0 规划（详见 `docs/04-规划-V2.0功能开发手册.md`）

**V1.1 内测**：审核 P0 修复、手势、字幕、音轨、画面比例、队列/续播、AVSession/PiP。
**V1.2 公测**：SMB / WebDAV、文件管理、搜索筛选、继续观看、多端适配。
**V2.0 正式**：DLNA、接续、投播、离线缓存、TV 完整适配；内测/公测免费，正式版低价付费下载（1–3 元待定）+ 捐赠为主。

**不做**：官方内容/在线影视、账号与云同步、广告/追踪、`AVTranscoder` 转码（改写片源）、内容遮蔽、AI 自动倍速、AI 画质增强（后续版本）、3DGS。