# Y-Player 官网

主仓库 `website/` 下的 Y播放器产品官网（Vue 3 + Vite）。单页结构，包含可交互的界面预览、产品原则、核心能力、格式支持、隐私说明、版本路线与常见问答；纯 CSS/SVG 实现，无外部运行时依赖。

## 本地开发

```bash
npm install
npm run dev
```

开发服务器默认地址为 `http://127.0.0.1:5173/`。

## 构建

```bash
npm run build
npm run preview
```

构建产物输出到 `dist/`。

## 目录

```text
website/
├── index.html
├── vite.config.js
├── public/
│   ├── y-icon.svg
│   └── y-icon-dark.svg
└── src/
    ├── main.js
    ├── pages/HomePage.vue
    ├── styles/site.css
    └── components/
        ├── SiteHeader.vue      # 固定导航、滚动进度、移动端菜单
        ├── HeroSection.vue     # 首屏文案 + 界面预览
        ├── AppDemo.vue         # 可交互的 Y播放器界面预览
        ├── SceneArt.vue        # 播放示例用的 SVG 画面
        ├── TickerBand.vue      # 产品承诺滚动条
        ├── ManifestoSection.vue
        ├── FeatureBento.vue    # 能力卡片（排序演示、长按 2×、小窗）
        ├── FormatsSection.vue  # 格式支持矩阵
        ├── PrivacySection.vue
        ├── RoadmapSection.vue  # 版本路线与收费说明
        ├── FaqSection.vue
        ├── SiteFooter.vue
        └── YMark.vue           # 品牌 Y monogram
```

公开图片等静态资源放在 `public/` 下，通过 `/文件名` 引用；新增多页入口时在 `vite.config.js` 的 `rollupOptions.input` 和 `src/main.js` 的 `pages` 中登记。

## 部署

Cloudflare Pages 直接连接主仓库：

- Root directory：`website`
- Build command：`npm ci && npm run build`
- Build output directory：`dist`
