# YPlayer · Y播放器

HarmonyOS 7（API 26）原生本地视频播放器。可导入文件和文件夹、浏览片库、收藏视频并续播。无需账号，不提供片源或示例视频。

**v1.0.0 为可运行原型**，未正式发布。[官网交互演示](https://yplayer.yopu.dev/) · [使用说明](docs/10-用户-使用说明手册.md) · [问题反馈](https://github.com/LanceC417/y-player/issues)

## 开始使用

通过系统选择器导入视频，或使用设置中显示的默认片库目录。移出片库与删除文件是两个操作。当前版本仅支持本机媒体。

## 从源码构建

使用 DevEco Studio 和 SDK 26 打开根目录。首次配置见[本机签名指南](signing/README.md)。请将密钥库和本机签名配置留在本地。使用 development 产品构建调试 HAP。

无需连接设备即可运行以下检查，建议使用 Node.js 24。

```sh
node scripts/run-pure-tests.mjs
node scripts/check-appearance.mjs
```

这些检查覆盖排序、格式化、布局常量和外观偏好。解码、目录授权、后台播放与设备接续需在目标设备上验证。

## 许可与署名

自研代码沿用两个模块清单声明的 [Apache-2.0](LICENSE)。再分发时请随附许可证，保留适用的版权与 [NOTICE](NOTICE) 声明，并注明文件修改。项目来源为 [LanceC417/y-player](https://github.com/LanceC417/y-player)。商标和第三方素材按原授权使用。

学习、自用安装、协作 Fork 和推广原项目时可保留原标识。发布独立项目或应用时，请按许可证保留署名并注明代码来源。未经授权，不得将本项目的图标、Logo 或原创核心视觉用作自己的品牌。详见[品牌与署名说明](BRAND.md)及[视觉素材清单](ASSETS.md)。

## 代码导读

| 需求 | 入口 |
| --- | --- |
| 导入目录和扫描片库 | [ImportManager](entry/src/main/ets/service/ImportManager.ets)、[MediaScanner](entry/src/main/ets/model/MediaScanner.ets) |
| 处理播放与手势 | [PlayerPage](entry/src/main/ets/pages/PlayerPage.ets)、[PlayerController](entry/src/main/ets/service/PlayerController.ets) |
| 检查文件删除行为 | [FileOps](entry/src/main/ets/service/FileOps.ets)、[已移除项目](entry/src/main/ets/components/RemovedItemsPanel.ets) |
| 调整首启隐私说明 | [PrivacyGate](entry/src/main/ets/components/PrivacyGate.ets)、[Legal](entry/src/main/ets/common/Legal.ets) |
