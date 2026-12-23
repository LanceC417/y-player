# YPlayer（Y播放器）

HarmonyOS 7（API 26）**原生本地视频播放器**：无服务端、无片源、无广告、无账号、不改原片；默认不联网。**不内置任何示例视频**——列表里出现的每个文件都来自你设备上的 Download / 导入目录。
V2.0 计划在用户主动授权后接入自己的 NAS / WebDAV / DLNA，v1 只做本地播放。

> 项目目录：`YPlayer`；bundle：`com.yopu.yplayer`（历史自动签名测试包为 `com.linksc.yvideo`；迁移前备份数据，新旧包不覆盖安装）。
> 默认片库目录：优先 `Download/YPlayer`。部分设备的 DOWNLOAD 模式只返回应用专属目录；若 `YPlayer` 为空且旧目录（如 `Download/com.linksc.yvideo`）已有片源，会沿用旧目录以避免片库突然变空。设置页显示规则与当前实际路径。

---

## 文档索引

| 编号 | 文档 | 内容 |
|---|---|---|
| 00 | [docs/00-文档索引.md](docs/00-文档索引.md) | 文档导航、阅读顺序、维护规则 |
| 01 | [docs/01-决策-决策与偏好总览.md](docs/01-决策-决策与偏好总览.md) | **先读**：命名/品牌、D1–D7 功能决策、UI 偏好、明确不做 |
| 02 | （已并入 15，编号退役不复用） | v1 功能基线原文存档见 15 §5 |
| 03 | [docs/03-方案-设备适配-v1.md](docs/03-方案-设备适配-v1.md) | 设备矩阵、断点、形态专项、OS7/API 26 能力 |
| 04 | （已拆分为 14/16/17/18，编号退役不复用） | 跨版本基线看 14；各版本需求与进度看 16/17/18 |
| 05 | [docs/05-调研-竞品功能调研-2026-11-13.md](docs/05-调研-竞品功能调研-2026-11-13.md) | 竞品拆解与功能矩阵 |
| 06 | [docs/06-研发-实现说明.md](docs/06-研发-实现说明.md) | **接手必读**：当前代码真实行为 |
| 07 | [docs/07-研发-踩坑记录.md](docs/07-研发-踩坑记录.md) | 构建、权限、沉浸光感、安全区等踩坑 |
| 08 | [docs/08-研发-导入方案-讨论稿.md](docs/08-研发-导入方案-讨论稿.md) | 导入方案与只读/移出索引的安全语义 |
| 09 | [docs/09-审核-代码审核报告.md](docs/09-审核-代码审核报告.md) | **代码审核累计台账**：三轮审核 + 第四轮修复记录、问题总状态索引（83 已修复/收口、3 外部条件） |
| 10 | [docs/10-用户-使用说明手册.md](docs/10-用户-使用说明手册.md) | 用户手册 |
| 11 | [docs/11-研发-SMB-WebDAV技术Spike计划.md](docs/11-研发-SMB-WebDAV技术Spike计划.md) | SMB/WebDAV 技术验证计划 |
| 12 | （已并入 09 审核台账，编号退役不复用） | 第二轮增量审核原文见 09「第二轮」章节 |
| 13 | [docs/13-调研-竞品功能调研-2026-11-15.md](docs/13-调研-竞品功能调研-2026-11-15.md) | 最新竞品补充调研、鸿蒙落地风险与差异化建议 |
| 14 | [docs/14-规划-版本路线总览.md](docs/14-规划-版本路线总览.md) | 跨版本基线：产品定义、版本节奏/门禁、信息架构、风险 + 各版本进度快照 |
| 15 | [docs/15-规划-V1.0需求与进度.md](docs/15-规划-V1.0需求与进度.md) | V1.0 需求基线（02 原文存档）+ 逐项实现进度 |
| 16 | [docs/16-规划-V1.1需求与进度.md](docs/16-规划-V1.1需求与进度.md) | V1.1 内测：需求规格与逐项实现进度 |
| 17 | [docs/17-规划-V1.2需求与进度.md](docs/17-规划-V1.2需求与进度.md) | V1.2 公测：网络位置/RDB/文件管理，需求与进度 |
| 18 | [docs/18-规划-V2.0需求与进度.md](docs/18-规划-V2.0需求与进度.md) | V2.0 正式：需求与进度、发布门禁 |
| — | [ui/阔直板-v4.html](ui/阔直板-v4.html) | UI 研究稿 |
| — | [ui/icon/](ui/icon/) | Logo 源文件（白底 / 黑底） |

---

## 当前能力（与代码一致）

| 能力 | 状态 | 说明 |
|---|---|---|
| 系统清单格式播放 | ✅ | mp4 / m4v / mkv / ts / flv → `AVPlayer` + XComponent |
| MOV / AVI | ❌ v1 不内置 | 明确错误页 + 「用系统播放器打开」兜底；自研内核列入 V2.0 FR-P-14（独立仓库，见 docs/18） |
| 默认片库 / 递归扫描 | ✅ | DOWNLOAD 模式零点击取目录；taskpool 后台扫描；目录树按 `parentUri` 组装 |
| 系统选择器导入（文件+文件夹） | ✅ | FILE/FOLDER 双入口（不再用 MIXED）；`FILE_ACCESS_PERSIST` 持久授权 |
| 系统分享 / 打开方式 | ✅ | `sendData` + `systemShare.getSharedData`（旧 `want.uri` 兼容）；`viewData` 使文件管理器可直接打开 |
| 应用接续（D7） | ⚠️ 单机可验证 | `continuable` + `onContinue` 携带 `continueUri/continuePos`；对端按文件名回退匹配；**双设备真机未验证** |
| 进度 / 收藏 / 最近 | ✅ | 唯一持久化通道 `Prefs`；高频状态合并 2s 落盘；`recentMap` 上限 200；删除目录按前缀清理后代 |
| 移除 / 删除文件 | ✅ | 默认「移出片库」只隐藏、不删文件；默认目录条目可显式「删除文件」；外部导入永不删原文件；部分选择/重启/手动恢复已验证 |
| 音量 | ✅ | 系统音量（设备按键 / 播控中心）。按用户反馈移除了应用内「应用音量」滑杆，不再自绘音量 UI |
| AVSession 播控 | ✅ | 命令监听（play/pause/stop/seek/setSpeed/next/prev）+ `AVPlaybackState`（含 duration）+ 封面 + `setLaunchAbility` |
| 画中画 PiP | ✅ 代码就绪 | `PiPWindow` 自动小窗 + 控件事件；`pipStarted` 兜底；设备不支持时如实提示；**真机未验证** |
| 倍速 / 长按 2x / 选集 / 自动连播 | ✅ | 最近/收藏进入也按兄弟集连播；选集切集续播，已看完从头 |
| 缩略图 | ✅ | LazyForEach + 并发闸门(3) + LRU(180 张/32MB，显示引用计数) + 磁盘缓存 600 张/256MB + 自适应抽帧 |
| 隐私合规 | ✅ | 同意前不挂载 Tab、不扫描、不建目录、不处理分享/接续；政策版本 1.1 会触发重新确认 |
| 多端 | ⚠️ | phone / tablet / 2in1；**tv 已从 deviceTypes 移除**（HdsTabs 在 tv 不可用，无焦点导航） |

### 格式支持

- 可播：**MP4 / M4V / MKV / TS / FLV**（以系统解码能力为准）。
- 不可播：**MOV / AVI**（v1 不内置自研内核）。错误页会说明原因并提供系统播放器入口，不会黑屏。

---

## 技术栈与结构

- ArkTS + ArkUI（Stage 模型），API 26。
- 状态入口：`AppStorage`（UI 响应）+ `Prefs`（唯一跨进程持久化；进度/片长等高频状态 2s 合并落盘）。`library` 只存内存，由扫描重建。
- 分层：

```
entry/src/main/ets/
├── entryability/EntryAbility.ets     # 生命周期、全屏/安全区、启动编排（AppSession.ready）
├── common/                           # Constants / Format / Theme / Breakpoint / Glass / Legal / YLogger
├── model/                            # MediaItem / Sort / MediaScanner / ScanTask(taskpool) / MediaDataSource
├── service/                          # PlayerController / DemuxPlayer / ImportManager / FileOps
│                                     # Prefs / ThumbnailService / AppSession
├── viewmodel/LibraryVM.ets           # 片库/收藏/最近/进度 + rescan 合并 + byUri/byParent 索引
├── components/                       # MediaRow / MediaGrid / SelectionDock / EpisodePanel
│                                     # PrivacyGate / PrivacyPolicyPanel / SplashOverlay / ImmersiveButton
│                                     # RemovedItemsPanel（已移除条目恢复）
└── pages/                            # Index（外壳）/ HomePage / PlayerPage / Favorites / Recent / Settings
```

> 已删除死代码：`ContinueBar`、`WindowManager`、`DemuxPlayer.nativeLibName`、`LibraryVM.searchIn/rootName/continueRecord` 等。

---

## 开发环境与构建

- DevEco Studio 26.0.0+（SDK 26.0.0 / HarmonyOS 7），Node 使用 DevEco 自带版本。
- 命令行构建（本机验证过）：

```bash
export DEVECO_SDK_HOME=/Applications/DevEco-Studio.app/Contents/sdk
NODE=/Applications/DevEco-Studio.app/Contents/tools/node/bin/node
HVIGOR=/Applications/DevEco-Studio.app/Contents/tools/hvigor/bin/hvigorw.js
"$NODE" "$HVIGOR" --mode module -p product=development -p buildMode=debug -p module=entry@default assembleHap --no-daemon
```

产物：`entry/build/development/outputs/default/entry-default-signed.hap`；安装（仅 Debug）：

```bash
hdc install -r entry/build/development/outputs/default/entry-default-signed.hap
```

### 测试

```bash
node scripts/run-pure-tests.mjs   # 22 条纯逻辑断言：排序/时间格式/后缀/Dock 让位
```

### 签名说明（2026-11-15 起）

- 仓库不再跟踪 `build-profile.json5`；本机配置由 `signing.local.json`（gitignore）+ `scripts/setup-signing.mjs` 生成。
- 首次配置看 [signing/README.md](signing/README.md)；模板是 `build-profile.sample.json5`。
- 调试产品 `development` 绑定 `deviceDebug`，发布产品 `default` 绑定 `marketRelease`。本机配置 `release` 段并重新运行生成脚本后，使用 `default + release` 构建正式 APP；发布 Profile 必须包含获批的 `ohos.permission.FILE_ACCESS_PERSIST`。
- 正式发布包：`"$NODE" "$HVIGOR" --mode project -p product=default -p buildMode=release assembleApp --no-daemon`，产物位于 `build/outputs/default/y-player-default-signed.app`；验签确认实际 release Profile 与 ACL 后才上传。
- 旧提交中的本机 debug 加密口令仍在 git 历史（P1-13 残留）；不要继续往可提交文件写新口令。
- `entry/obfuscation-rules.txt` 已改为 ArkGuard 正确的 `-keep-global-name` 语法，只保留真实符号。

---

## 2026-11-13 审核修复结果（历史摘要）

完整对照见 [docs/09](docs/09-审核-代码审核报告.md) 的「第一轮 · 修复记录」章节。

- **8 个 P0 全部处理**：持久授权权限、分享 action/uris + getSharedData + 导入后刷新、返回键退子目录、`continuable` + 对端消费、MOV/AVI 明确报因 + 系统播放器兜底、缩略图风暴（LazyForEach/并发/LRU/落盘）、隐私同意前不扫描、音量按用户反馈回退为系统音量（移除误导性的应用音量滑杆，P0-8 以「不再展示无效控制」收口）。
- **P1 处理（P1-14 未完成、P1-13 部分完成）**：AVSession 命令与状态、加载 generation/切集竞态、stateChange 异常捕获、scanError 保留、taskpool 扫描、条目 stat、浮层命中、PiP 兜底/尺寸、音量恢复、能力降级（移除 tv / 2in1 隐藏全屏）、初始化 ready、删除后回扫/前缀清理、外部导入默认软删除、进度不被 0 覆盖、rescan 合并/失败保留、前台限流 rescan、Surface 重绑、混淆规则。
- **P2 处理**：文档漂移、死代码、日志脱敏、深色启动背景、热区、选集自动滚动、全选按可见项、删除确认显示文件名、placeholder 清理、深度提示、dockInset 安全区、稳定 key、隐私版本校验、关于页文案等。
- **按用户偏好回退**：浅色主题保持原品牌琥珀 `#F0A000`，不为 WCAG 对比度改成深棕；该项作为已知取舍保留。

### 用户复核回归修复（2026-11-13 晚）

1. **开屏顺序**：首帧只渲染 logo（静态、无淡入），业务页面在「开屏 600ms + 隐私状态就绪」后才挂载；不再出现「先进页面、再弹 logo」。
2. **授权失效的幽灵目录**：清数据/撤销授权后，`importFolders` / `externals` 中已不可访问的条目直接从索引移除（toast 说明已移出），不再显示点进去为空的目录。
3. **播放页 UI**：选集面板恢复为原本验证过的「整屏容器 + 右对齐」布局；移除应用音量滑杆与相关音频覆盖，音量交回系统（设备按键 / 播控中心）。

### 用户复核第二轮修复（2026-11-13 深夜）

1. **开屏双 logo**：系统启动窗口图标置为透明（只露背景），logo 只由应用首帧 `SplashOverlay` 绘制；启动窗口背景与页面一致（`#F2F3F6 / #0B0C0F`），不再出现两个 logo 重叠错位。
2. **设置页重复分组**：删除「数据与存储」卡片，隐私入口并入「关于」；「关于」保留数据与网络。
3. **默认目录**：优先 `Download/YPlayer`；若 YPlayer 为空而旧目录有片源，沿用旧目录避免片库突然变空；设置页显示规则与当前实际路径。
4. **重新扫描索引**：增加副标题说明用途，扫描后 toast 显示总数与新增/减少数量。
5. **导入目录消失**：授权失效不再删除条目，改为标记「授权已失效 · 点按重新导入」，重导后进度/收藏保留。
6. **目录 Dock（保留原设计）**：子目录仍隐藏主 Dock，底部三件套（多选/排序/显示）位置与样式不变；只把它从「满屏浮层」改成布局内兄弟并归零 Dock 渐变遮罩，解决遮挡。踩坑记录见 `docs/07 §25`。
7. **播放页**：底部按钮字号加大、左右内缩避开圆角；选集面板改为近不透明、竖屏 62%、打开时隐藏播控栏；已看完只在选集面板灰化，文件列表不再灰化。
8. **完成态**： `MediaRow/MediaGrid` 移除「已看完」置灰；选集面板按 `finishedMap` 显示灰字 + 「已看完」。

### 2026-11-14 收口轮次

- **导入**：父目录优先，同一份内容只保留一份；导入后立即落盘；rescan 会清理历史「父目录 + 子目录 + 同文件 externals」重复状态。
- **历史/收藏**：记录保留，点击前校验可达性与文件访问；已清除提示「文件已清除，无法播放」。
- **缩略图**：16:10 框 + `Contain`，竖屏不拉伸；抽帧只传宽度；缓存 key 升 v3（本轮再加入显示引用计数、磁盘上限与自适应抽帧）。
- **首页顶部**：仅根目录启用原生 `GRADUAL_BLUR`，静止清晰、上滑渐模糊；不加分割线。
- **目录底栏**：外壳层三个独立悬浮控件 + 原生背景模糊/渐变高光；不再使用 HdsActionBar（试接闪退已回退）。
- **播放页**：错误页左上角返回可点；PiP 仅播放中自动小窗，退出不再留空窗。
- **清理**：移除 `MediaRow.finished`、`ThumbnailService.releaseAll` 等死代码。

## 2026-12-23 云测复验修订（v1.0.0 / 1000000）

- 外观卡片主题、语言触发区统一使用当前品牌强调色；浅色对比度为已知设计取舍。
- 各一级页面及子目录悬浮控件内容预留从 12vp 调整为 20vp，对齐其他有谱应用；Dock 自身高度、底距、材质与小箭头保留。
- 设置页 Scroll 启用系统 Spring 过界反馈。
- 25 条纯逻辑/布局断言、Debug HAP、Release APP 构建通过，APP 外层签名与正式 Profile（含 FILE_ACCESS_PERSIST）已核验；云测和真机尚未确认，不升版本。

## 2026-11-15 审核修复轮（摘要）

完整逐项见 [docs/09](docs/09-审核-代码审核报告.md)「第四轮 · 修复记录」。

- **连播/续播**：`LibraryVM.playlistOf` 统一入口；最近/收藏进入可上/下集；选集切集续播，已看完从头。
- **删除语义**：默认所有条目「移出片库」（只隐藏，外部额外撤销授权，保留收藏/进度）；仅默认目录条目提供显式「删除文件」。移出项重启后不自动出现，必须在设置页手动恢复。
- **隐藏过滤**：首页/收藏/最近/rescan 全链路过滤 `hiddenUris`（含目录前缀），重扫不复活。
- **播放器**：切到不支持格式先释放旧播放器；错误暂停/释放；AVSession duration/封面；切集重置片长/保存节流；播完清 continue；Open-with 带读授权。
- **PiP**：`pipStarted` STARTED 跟踪 + 退后台 900ms 兜底；180ms 定时器保存/清理；回前台取消。
- **性能/持久化**：移除 PersistentStorage；library 不持久化；小状态 2s 合并落盘；recentMap 上限 200；byUri/byParent 索引；导入不再双扫；缩略图引用计数 + 磁盘上限 + 自适应抽帧；选集 LazyForEach。
- **导入/分享**：FILE/FOLDER 双入口；分享 rescan(true)；连续分享数组队列；viewData 打开方式。
- **工程化**：22 条纯逻辑单测通过；签名配置外置（`scripts/setup-signing.mjs`）；混淆/字符串/注释漂移清理。

### 2026-11-25 用户回归修复

- **软删除重启复活**：旧 migrateHidden 在版本号缺失时会清空 hiddenUris；已改为只升级版本号。新增 flushHidden()，软删除/恢复/重导入在提示前等待落盘，避免强杀丢记录。
- **真实删除失败**：默认 Download/YPlayer 目录的真删若失败（权限/占用），现在弹窗说明「文件仍在磁盘上」并提供「仅移出片库」，不再只弹一条会消失的 toast。
- **删除计数**：按勾选条目计（文件夹算 1 项），结果分别统计移出/真删/失败；外部导入只移出，仍可在设置页恢复。

### 2026-11-27 删除交互统一（A 方案）

- 多选底栏「删除」改为「移除」，默认动作是移出片库（只隐藏，不删文件）；外部导入额外撤销授权。
- 默认 YPlayer 条目在弹窗里额外提供红色「删除文件」次级操作；外部导入不提供；混合选择只允许移出全部。
- **部分选择**只处理选中项：移出的默认目录文件重启后仍由 hiddenUris 过滤，不会自动回到列表，必须在设置页手动恢复；真删的文件直接消失。
- 模拟器验证：3 个默认目录视频，A 仅移出（重启仍隐藏、文件仍在、可恢复），C 删除文件（重启不出现），外部文件移除（文件仍在、重启隐藏、设置页可恢复）。

### 剩余 / 未验证

1. **真机**：双设备接续、真实系统分享面板、PiP 自动小窗、2in1 降级、缩略图快速滚动、连续 3 次分享未覆盖（当前 `hdc list targets` 无设备）。
2. **P1-13**：旧提交中的本机 debug 加密口令仍在 git 历史；上架前用独立 release 证书，视需要重写历史。
3. **P1-14**：release 证书/Profile 需从 AGC 申请；`signing.local.json` 增加 release 段即可生成配置。
4. **hypium/设备侧测试**仍未建立；当前只有 Node 纯逻辑测试。
5. tv 从 `deviceTypes` 移除；2in1 上 PiP/强制横屏入口已隐藏或给出说明。
6. 扫描的「超过 8 层」计数已由 `ScanResult.truncated` 在 taskpool 路径返回。
