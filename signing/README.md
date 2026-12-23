# 签名配置（本地）

本目录只提交说明文档；证书、Profile、口令与生成的 build-profile.json5 都不进仓库。

## 为什么不再把口令写进 build-profile.json5

旧版本把 DevEco 的本机 debug 证书路径与加密口令直接写在 build-profile.json5 并提交，已被审核台账记为 P1-13。
现在仓库只提交 build-profile.sample.json5（占位符）；本机配置由 signing.local.json（gitignore）生成，避免继续往历史里写入新口令。

## 首次配置

1. 在 DevEco Studio 里让 IDE 自动签名（Project Structure → Signing Configs → Automatically generate signing），或准备自己的 debug/release 证书。
2. 复制模板并填入真实值：

~~~bash
cp signing.local.example.json signing.local.json
# 编辑 signing.local.json：debug 七项材料 + 两个口令
node scripts/setup-signing.mjs
~~~

3. 构建（与 README 一致）：

~~~bash
DEVECO_SDK_HOME=/Applications/DevEco-Studio.app/Contents/sdk \
/Applications/DevEco-Studio.app/Contents/tools/hvigor/bin/hvigorw \
  assembleHap --mode module -p product=development -p buildMode=debug --no-daemon
~~~

## release 签名（上架前）

未配置 Release Profile 时 default 不签名，禁止上传；development 永远使用 Debug。

signing.local.json 增加 release 段（须包含获批 FILE_ACCESS_PERSIST ACL 的真实 Release Profile）：

~~~json
{
  "debug": { "...": "..." },
  "release": {
    "certpath": "/path/to/release.cer",
    "keyAlias": "releaseKey",
    "keyPassword": "<CI secret>",
    "profile": "/path/to/release.p7b",
    "signAlg": "SHA256withECDSA",
    "storeFile": "/path/to/release.p12",
    "storePassword": "<CI secret>"
  }
}
~~~

然后运行 node scripts/setup-signing.mjs 并执行 product=default、buildMode=release、assembleApp。2026-12-23 YPlayer 的 FILE_ACCESS_PERSIST ACL 已获批，真实发布 Profile 已配置并通过验签；其他开发者需自行申请本人的 APP ID/ACL/Profile。release 证书与 Profile 必须从 AppGallery Connect 申请，仓库无法代生成；CI 中把口令放 secret，不要提交 signing.local.json。

## 历史泄露说明

本机 debug 证书口令已存在于旧提交（初始提交起）。由于 debug 证书只在本机调试使用，风险低；上架前请使用独立 release 证书，并视需要重写/重建仓库历史。不要继续把新口令写进可提交文件。
