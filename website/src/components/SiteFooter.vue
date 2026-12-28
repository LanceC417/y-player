<script setup>
import YMark from './YMark.vue';

const pages = [
  { href: '#principles', label: '产品原则' },
  { href: '#features', label: '核心能力' },
  { href: '#formats', label: '格式支持' },
  { href: '#privacy', label: '隐私与数据' },
  { href: '#roadmap', label: '版本路线' },
  { href: '#faq', label: '常见问答' },
];

const versions = [
  'V1.0 可运行原型 · 当前',
  'V1.1 内测 · 准备中',
  'V1.2 公测 · 规划中',
  'V2.0 正式版 · 规划中',
];

const facts = [
  '平台：HarmonyOS 7 · API 26+',
  '设备：手机 / 平板 / 2in1',
  '发布与反馈入口以正式公告为准',
  '说明：项目开发中，页面内容仅供参考',
];
</script>

<template>
  <footer class="ftr">
    <div class="container">
      <div class="ftr__top">
        <div class="ftr__pitch">
          <YMark class="ftr__mark" :weight="140" />
          <h2 class="ftr__title serif">自己的视频，<br />打开接着看。</h2>
          <p class="ftr__lead">Y播放器（YPlayer）· 鸿蒙本地视频播放器，目前为可运行原型。</p>
          <div class="ftr__actions">
            <a href="#preview" class="btn btn--amber">回到界面预览</a>
            <a href="#roadmap" class="btn btn--ghost">查看版本路线</a>
          </div>
        </div>

        <div class="ftr__cols">
          <div class="ftr__col">
            <h3>页面</h3>
            <ul>
              <li v-for="page in pages" :key="page.href">
                <a :href="page.href">{{ page.label }}</a>
              </li>
            </ul>
          </div>
          <div class="ftr__col">
            <h3>版本</h3>
            <ul>
              <li v-for="version in versions" :key="version" class="ftr__plain">{{ version }}</li>
            </ul>
          </div>
          <div class="ftr__col">
            <h3>说明</h3>
            <ul>
              <li><a href="https://github.com/LanceC417/y-player">GitHub 源码 · Apache-2.0</a></li>
              <li v-for="fact in facts" :key="fact" class="ftr__plain">{{ fact }}</li>
            </ul>
          </div>
        </div>
      </div>

      <div class="ftr__bottom">
        <div class="ftr__brand">
          <img src="/y-icon.svg" width="24" height="24" alt="" />
          <span>Y播放器</span>
          <span class="mono">YPlayer</span>
        </div>
        <p>© 2026 Y播放器 · 仅限 HarmonyOS。页面内容仅供参考；V1.0 为可运行原型，非商店发布版本。</p>
      </div>
    </div>
  </footer>
</template>

<style scoped>
.ftr {
  background: #0a0b0d;
  border-top: 1px solid var(--line);
  color: var(--text);
  padding-top: clamp(56px, 7vw, 96px);
  padding-bottom: 28px;
  overflow: hidden;
}

.ftr__top {
  display: grid;
  grid-template-columns: minmax(0, 1fr) minmax(0, 1.05fr);
  gap: clamp(32px, 5vw, 72px);
  padding-bottom: clamp(40px, 5vw, 64px);
  border-bottom: 1px solid var(--line);
}

.ftr__pitch {
  position: relative;
}

.ftr__mark {
  position: absolute;
  left: -18px;
  top: -34px;
  width: 190px;
  height: 190px;
  color: var(--amber);
  opacity: 0.1;
  pointer-events: none;
}

.ftr__title {
  position: relative;
  font-size: clamp(2.3rem, 4.8vw, 4.2rem);
  line-height: 1.1;
  letter-spacing: -0.015em;
}

.ftr__lead {
  margin-top: 16px;
  max-width: 26em;
  font-size: 14.5px;
  line-height: 1.8;
  color: var(--text-soft);
}

.ftr__actions {
  display: flex;
  flex-wrap: wrap;
  gap: 10px;
  margin-top: 26px;
}

.ftr__cols {
  display: grid;
  grid-template-columns: repeat(3, minmax(0, 1fr));
  gap: 24px;
  align-content: start;
}

.ftr__col h3 {
  font-size: 12px;
  font-weight: 600;
  color: var(--muted);
  margin-bottom: 14px;
}

.ftr__col li {
  font-size: 13.5px;
  line-height: 1.6;
  padding: 5px 0;
  color: var(--text-soft);
}

.ftr__col a {
  transition: color 0.2s var(--ease);
}

.ftr__col a:hover {
  color: var(--amber);
}

.ftr__plain {
  color: var(--text-soft);
}

.ftr__bottom {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  justify-content: space-between;
  gap: 12px 24px;
  padding-top: 24px;
}

.ftr__brand {
  display: inline-flex;
  align-items: center;
  gap: 9px;
  font-size: 14px;
  font-weight: 700;
}

.ftr__brand img {
  width: 24px;
  height: 24px;
  border-radius: 6px;
}

.ftr__brand .mono {
  font-size: 10.5px;
  font-weight: 400;
  color: var(--muted);
}

.ftr__bottom p {
  font-size: 12px;
  color: var(--muted);
  line-height: 1.7;
}

@media (max-width: 899px) {
  .ftr__top {
    grid-template-columns: minmax(0, 1fr);
  }
}

@media (max-width: 560px) {
  .ftr__cols {
    grid-template-columns: minmax(0, 1fr);
    gap: 26px;
  }

  .ftr__actions .btn {
    flex: 1 1 auto;
  }
}
</style>
