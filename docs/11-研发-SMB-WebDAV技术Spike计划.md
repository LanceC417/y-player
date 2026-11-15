# YPlayer SMB / WebDAV 技术 Spike 计划

| 项 | 内容 |
|---|---|
| 文档编号 | 11 |
| 文档版本 | v0.1 |
| 文档状态 | 待执行 |
| 文档密级 | 内部 |
| 编制日期 | 2026-11-13 |
| 适用版本 | V1.2 公测（SMB/WebDAV） |
| 目标 | 用 5 个工作日验证「只读 SMB / WebDAV + 本地 Range 代理 + AVPlayer」是否可行，给出 go/no-go |
| 关联文档 | `17-规划-V1.2需求与进度.md` §6.3 / §8.2、`14-规划-版本路线总览.md` §11、`01-决策-决策与偏好总览.md` §6 |

> 本计划只做**技术验证**，不做完整 UI、不做写入、不做 DLNA、不做 RDB。产出是「测量数据 + 结论 + 风险清单」，不是可发布功能。

---

## 1. 目的与范围

### 1.1 要验证什么

V1.2 要支持**只读**的 SMB2/3 与 WebDAV 网络位置。鸿蒙没有官方 SMB API，`@ohos.net.http` 也不支持 WebDAV 的 `PROPFIND`；同时 AVPlayer 不能直接播放 `smb://`。因此必须验证：

1. **SMB**：能否在鸿蒙上稳定地列目录、读文件、认证，性能是否够播 1080p/4K。
2. **WebDAV**：能否用 `TCPSocket` 或 native 库实现 `PROPFIND` / `GET` / `Range` / Basic/Digest/TLS。
3. **本地 HTTP Range 代理**：把远端文件变成 `http://127.0.0.1:<port>/...`，AVPlayer 能正常起播、seek、拖动。
4. **AVPlayer 集成**：`url` / `MediaSource` 对本地代理的兼容性、缓冲、seek 行为。
5. **凭据安全**：`@ohos.security.asset` 存凭据，日志不泄露。
6. **设备一致性**：手机 / 平板 / 2in1 在同一 NAS 上的表现。

### 1.2 不在本次范围

- SMB 写入、删除、重命名（已拍板：只读）。
- DLNA/UPnP（V2.0）。
- 完整网络位置 UI、收藏、搜索、断点续传。
- RDB 迁移、播放列表、字幕。
- 公网穿透 / 端口映射 / 云盘 OAuth。

### 1.3 成功定义

Spike 结束时能回答：

- 选哪个 SMB 库？许可证是否可接受？包体/ABI 是否可控？
- WebDAV 走 `TCPSocket` 还是 native `libcurl`？
- 本地代理能否满足 4K 起播/seek？瓶颈在哪？
- 哪些设备/协议组合不支持？如何降级？
- 是否可以进入 V1.2 正式开发？需要多少工作量？

---

## 2. 待验证假设

| ID | 假设 | 验证方式 | 失败后的备选 |
|---|---|---|---|
| H1 | libsmb2（NAPI）或成熟 JS 库可在鸿蒙上完成 SMB2/3 列目录/读取 | 最小 demo：连接 Samba/群晖，列 100 项，读 1GB 文件 | 换 JS 库；只支持 SMB3；限制 1080p |
| H2 | WebDAV `PROPFIND` 可用 `TCPSocket` 自建客户端实现 | 对 Nextcloud/群晖发 PROPFIND，解析 XML | native libcurl；或只支持无鉴权 HTTP |
| H3 | `TCPSocketServer` 可绑定 127.0.0.1 并提供 Range/206 | 本地代理 + `curl -r` 测试 | 绑定 0.0.0.0 + token（不推荐）；native socket |
| H4 | AVPlayer 可播放本地代理 URL，并正确 seek | 1080p/4K 起播、拖动、暂停、倍速 | 调整缓冲/预取；WebDAV 直连 HTTP |
| H5 | Asset Store Kit 可安全保存/读取凭据 | 存取、卸载清理、日志检查 | HUKS 加密 + Preferences（备选） |
| H6 | 手机/平板/2in1 行为一致 | 同 NAS、同片源、同指标 | 按设备降级/收窄 deviceTypes |

---

## 3. 候选技术方案

### 3.1 SMB

| 方案 | 优点 | 风险 | 结论 |
|---|---|---|---|
| **libsmb2 + NAPI** | C 库成熟、SMB2/3、性能可控 | LGPL-2.1 合规、NAPI 构建/ABI、包体 | **首选，先 spike** |
| 纯 JS SMB 库 | 无 Native 构建 | 功能/性能/维护性参差 | 备选 |
| 系统无 SMB API | — | — | 不可用 |

**Spike 内容**

- 编译 libsmb2（arm64-v8a / x86_64 模拟器），封装最小 NAPI：`connect`、`list`、`open`、`read`、`seek`、`close`。
- 认证：匿名、NTLMv2、错误密码；SMB2/SMB3。
- 只读：不实现写入接口。
- 测量：列目录 100/1000 项、读 1GB、4K 文件、Unicode 文件名、断线重连。

### 3.2 WebDAV

| 方案 | 优点 | 风险 | 结论 |
|---|---|---|---|
| `TCPSocket` 自建 WebDAV 客户端 | 无第三方、可控 | 需实现 HTTP/1.1、TLS、XML、认证 | **首选，先 spike** |
| native libcurl | 成熟、TLS/认证全 | NAPI、包体、许可证 | 备选 |
| `@ohos.net.http` | 简单 | **不支持 PROPFIND** | 只能做无鉴权 GET，不够 |

**Spike 内容**

- 实现 `PROPFIND`（Depth: 1）→ 解析 `multistatus` / `response` / `href` / `getcontentlength` / `getlastmodified`。
- 认证：Basic；Digest 视时间评估。
- TLS：系统信任证书；自签名证书的失败路径与提示。
- `GET` + `Range` 读取；`HEAD` 拿长度。
- 测量：列目录、Unicode、特殊字符、大目录、4K。

### 3.3 本地 HTTP Range 代理

**架构**

```
AVPlayer → http://127.0.0.1:<port>/<token>/<path>
              ↓
        TCPSocketServer（仅本机）
              ↓
        SMB / WebDAV 读取（Range）
```

**要求**

- 只绑定 `127.0.0.1`（若 `listen` 不支持指定地址，则绑定 0.0.0.0 + 随机 token + 拒绝非本机来源）。
- 支持 `GET` / `HEAD` / `Range: bytes=...`；返回 `206` / `Content-Range` / `Accept-Ranges`。
- 路径/凭据不出现在 URL；token 每次会话随机。
- 缓冲 1–4MB；并发连接上限；超时断开。
- 日志脱敏。

**Spike 内容**

- 用 `curl -I`、`curl -r 0-1023` 验证响应。
- AVPlayer 播放 1080p/4K，拖动 10 次，记录起播/seek/卡顿。
- 断网/服务端重启/文件被删的恢复路径。

### 3.4 AVPlayer 集成

- 先试 `player.url = 'http://127.0.0.1:port/...'`。
- 若需要自定义 header，试 `media.createMediaSourceWithUrl(url, headers)` + `setMediaSource`（API 20+，需验证与普通 `url` 的差异）。
- 记录：起播时间、缓冲、seek 精度、倍速、后台/PiP 行为。
- 失败路径：`on('error')` 错误码与用户提示映射。

### 3.5 凭据

- `@ohos.security.asset` 保存用户名/密码/令牌，key 与 `sourceId` 关联。
- 不写 Preferences 明文、不写日志、不导出。
- 验证卸载清理、错误密码、空密码。

---

## 4. 测试环境

### 4.1 设备

| 设备 | 用途 |
|---|---|
| Phone（HarmonyOS 7 / API 26） | 主验证：SMB/WebDAV、4K、Wi-Fi |
| Tablet | 大屏/横屏、同网络 |
| 2in1 | 窗口/鼠标、API 降级 |
| （可选）TV | 仅记录，不在本 spike 承诺 |

### 4.2 服务端

| 类型 | 建议 |
|---|---|
| SMB | macOS/Linux Samba；群晖/威联通/TrueNAS（如有） |
| WebDAV | Nextcloud（Docker）；群晖 WebDAV；Apache mod_dav |
| 认证 | 匿名、账号密码、错误密码、只读账号 |
| TLS | 有效证书 + 自签名证书各一组 |

### 4.3 片源

| 片源 | 规格 | 用途 |
|---|---|---|
| A | 1080p H.264/AAC，2GB | 基础起播/seek |
| B | 4K HEVC，20GB | 4K/高码率 |
| C | 4K H.264，10GB | 兼容性 |
| D | 含中文/空格/特殊字符文件名 | 路径编码 |
| E | 大目录（1000 个文件） | 列目录性能 |

### 4.4 网络

- 千兆有线（基准）、Wi-Fi 5/6、弱信号、断网/恢复。
- 记录路由器/NAS 型号，避免把环境问题当代码问题。

---

## 5. 排期（5 个工作日）

| 天 | 任务 | 产出 |
|---|---|---|
| D1 | 搭环境（Samba/Nextcloud）；libsmb2 编译 + NAPI hello world；连接/列目录 | 可运行的 SMB demo、环境记录 |
| D2 | SMB 认证/Unicode/大目录/读文件；WebDAV `PROPFIND` + Basic + XML 解析 | 两组 demo、初步数据 |
| D3 | 本地 Range 代理；`curl` 验证；AVPlayer 播 1080p | 代理 demo、起播/seek 数据 |
| D4 | 4K/高码率/并发/断线；WebDAV Range；2in1/平板 | 性能表、失败路径 |
| D5 | 凭据 Asset；安全/日志检查；整理报告；go/no-go | Spike 报告 |

> 如果 D1 的 libsmb2 构建失败，D2 立即切 JS 备选；不要在一棵树上吊死。

---

## 6. 验收指标

> 指标是「局域网、正常信号」下的目标；未达标不等于不可做，但要记录瓶颈与降级方案。

| 指标 | 目标 | 说明 |
|---|---|---|
| SMB 列目录 100 项 | ≤ 2s | 含连接/认证 |
| SMB 列目录 1000 项 | ≤ 10s | 分页/懒加载可改善 |
| 1080p 起播 | ≤ 3s | 从点击到首帧 |
| 4K 起播 | ≤ 6s | 20GB HEVC |
| seek（1080p） | ≤ 1.5s | 拖动到任意位置 |
| seek（4K） | ≤ 3s | 目标，允许更高 |
| 连续播放 30 分钟 | 无崩溃/无持续卡顿 | 记录 CPU/内存 |
| 吞吐 | ≥ 2× 片源码率 | 4K 高码率尤其重要 |
| 代理端口 | 仅本机可访问 | 局域网其他设备不可连 |
| 凭据 | 无明文/无日志 | 代码审查 + 日志扫描 |
| WebDAV 列目录 | ≤ 2s（100 项） | 含 PROPFIND |
| 断网恢复 | 10s 内提示，可重试 | 不崩溃 |

---

## 7. 测试用例

### 7.1 SMB

| 用例 | 预期 |
|---|---|
| 匿名连接只读共享 | 成功列目录/播放 |
| 正确账号密码 | 成功 |
| 错误密码 | 明确 401/认证失败，不泄露密码 |
| 共享不存在 | 明确 404/路径错误 |
| 中文/空格/特殊字符文件 | 正确显示/播放 |
| 1000 项目录 | 不卡死；分页/懒加载 |
| 4K 文件 seek | 可拖动；记录延迟 |
| 播放中断网 | 暂停 + 错误提示 + 重试 |
| 服务端重启 | 可重连 |

### 7.2 WebDAV

| 用例 | 预期 |
|---|---|
| PROPFIND Depth 1 | 正确解析列表 |
| Basic 认证 | 成功 |
| 错误密码 | 401，提示重输 |
| HTTPS 有效证书 | 成功 |
| HTTPS 自签名 | 明确提示；高级开关可继续 |
| 中文/特殊字符 | 正确 |
| Range GET | 206，AVPlayer 可 seek |
| 大目录 | 分页/懒加载，不阻塞 UI |

### 7.3 本地代理

| 用例 | 预期 |
|---|---|
| `HEAD` | 200 + Content-Length |
| `GET` 全量 | 200 |
| `Range: bytes=0-1023` | 206 + Content-Range |
| `Range` 中段/后缀/非法 | 正确/400 |
| 并发 2 个连接 | 不串数据 |
| 非本机访问 | 拒绝 |
| 断网/文件删除 | 连接关闭，AVPlayer 报错 |

### 7.4 AVPlayer

| 用例 | 预期 |
|---|---|
| 1080p 起播 | 首帧 ≤ 3s |
| 4K 起播 | 首帧 ≤ 6s |
| 拖动 10 次 | 不黑屏/不崩溃 |
| 暂停/继续/倍速 | 正常 |
| 后台/PiP | 按设备能力 |
| 代理断开 | 明确错误，不静默 |

---

## 8. 产出物

1. **Spike 分支**：最小 demo（SMB/WebDAV/代理/AVPlayer），不合并到主线。
2. **测量表**：设备 × 协议 × 片源 × 指标。
3. **结论**：go / no-go / 有条件 go。
4. **选型建议**：SMB 库、WebDAV 方案、代理实现、许可证结论。
5. **风险清单**：未达标项、设备差异、需要产品降级的点。
6. **工作量估算**：V1.2 正式开发的拆分（协议层/代理/UI/凭据/测试）。

---

## 9. 决策门

| 情况 | 决策 |
|---|---|
| SMB 库可用、4K 达标 | 进入 V1.2，按计划实现 |
| SMB 库可用、4K 不达标 | 先承诺 1080p；4K 作为 V2.0 优化项 |
| SMB 库不可用/许可证不可接受 | 换 JS 库；仍不行则 SMB 延后，先上 WebDAV |
| WebDAV PROPFIND 太复杂 | 用 native libcurl；或只支持「手动输入文件 URL」 |
| 本地代理 4K seek 不可接受 | 预取/缓存；WebDAV 直连；SMB 限 1080p |
| 凭据/日志不安全 | 停止，先修安全再继续 |

---

## 10. 风险

| 风险 | 影响 | 应对 |
|---|---|---|
| libsmb2 LGPL 合规 | 分发/法务 | 动态链接、许可证声明、法务确认 |
| NAPI 构建/ABI | 无法集成 | 先做最小 demo；arm64/x86_64 都过 |
| WebDAV TLS/认证复杂 | 延期 | 先 Basic + 有效证书；Digest/自签名后置 |
| 4K 代理性能 | 体验差 | 缓冲/预取/并发；限 1080p |
| 大目录 | 卡顿 | 分页/懒加载/缓存 |
| Unicode/特殊字符 | 打不开 | 统一 URL 编码；样片覆盖 |
| 断线/重连 | 播放中断 | 明确提示 + 重试；不自动跳过 |
| 端口暴露 | 安全 | 只绑 127.0.0.1 + token；拒绝非本机 |
| 设备差异（2in1/TV） | 功能缺失 | canIUse 降级；先手机/平板 |

---

## 11. 参考 API（API 26 SDK）

| 能力 | API | 备注 |
|---|---|---|
| TCP 服务端 | `socket.constructTCPSocketServerInstance()` + `listen(NetAddress)` | 需 `ohos.permission.INTERNET`；可指定地址/端口 |
| TCP 客户端 | `socket.constructTCPSocketInstance()` | WebDAV 自建客户端 |
| HTTP | `@ohos.net.http` | **无 PROPFIND**，仅标准方法 |
| 凭据 | `@ohos.security.asset` | 加密存储 |
| 播放 | `AVPlayer.url` / `media.createMediaSourceWithUrl(url, headers?)` | 本地代理 URL；header 支持需验证 |
| 文件 | `@ohos.file.fs` | 代理读缓存/日志 |
| 网络状态 | `@ohos.net.connection` | 断网/恢复监听 |

---

## 12. 附录：环境搭建建议

### 12.1 Samba（macOS / Linux）

- 建只读共享，账号密码；开启 SMB2/3。
- 放 1080p/4K 样片；记录共享路径与权限。

### 12.2 Nextcloud（Docker）

- 起一个本地 Nextcloud，开 WebDAV；建只读账号。
- 用 `curl -X PROPFIND -u user:pass -H 'Depth: 1' https://host/remote.php/dav/files/user/` 先验证服务端。

### 12.3 样片

- 用 ffmpeg 生成/转码测试片（H.264/H.265、不同码率）；准备中文/空格/特殊字符文件名。
- 记录文件大小、码率、时长，便于对比。

### 12.4 记录模板

| 日期 | 设备 | 协议 | 服务端 | 片源 | 起播 | seek | 吞吐 | 结果 |
|---|---|---|---|---|---|---|---|---|
|  |  |  |  |  |  |  |  |  |

---

**文档结束**
