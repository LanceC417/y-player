<script setup>
const principles = [
  {
    title: '打开就能看',
    text: '没有开屏广告、信息流或会员解锁，也没有登录、手机号与用户画像。',
    tag: '0 广告 / 0 账号',
  },
  {
    title: '不转码，不改原片',
    text: '播放时不转码、不改名、不改动原文件。',
    tag: '原片直出',
  },
  {
    title: '不复制原文件',
    text: '从系统选择、分享或打开的视频，直接加入片库，原文件留在原来的位置。',
    tag: '索引，不是拷贝',
  },
  {
    title: '默认不联网',
    text: 'V1.0 不发起网络请求。添加自己的网络位置，是后续版本才考虑的能力。',
    tag: '本地优先',
  },
  {
    title: '失败，也必须说清楚',
    text: '遇到 MOV 或 AVI 等不支持的格式时，会提示原因，并提供用系统播放器打开的入口。',
    tag: '不黑屏',
  },
];
</script>

<template>
  <section id="principles" class="section on-paper principles">
    <div class="container">
      <div class="sec-head" data-reveal>
        <p class="sec-head__note">使用方式</p>
        <h2 class="sec-head__title">片库里放的，<br />都是你自己的视频。</h2>
        <p class="sec-head__lead">
          从下载文件夹、系统文件选择器或分享菜单打开自己的视频。应用不内置影片，不推荐在线内容。
        </p>
      </div>

      <div class="principles__grid">
        <article class="plead" data-reveal>
          <p class="plead__label">定位</p>
          <h3 class="plead__title serif">不提供片源，<br />不运营服务端。</h3>
          <p class="plead__text">
            当前片库只显示本机视频，不会出现示例影片或在线推荐。你可以选单个文件，也可以导入一整个文件夹。
          </p>
          <pre class="plead__tree mono" aria-label="默认片库目录结构示例"><span class="plead__root">Download/YPlayer/</span>
├─ 海边日落.mp4
├─ 山间延时.ts
└─ 剧集/
   ├─ 第1集 启程.mp4
   └─ 第2集 夜宿.mkv</pre>
          <div class="plead__foot">
            <span class="plead__tag mono">默认工作目录</span>
            <span class="plead__note">通常放进这个目录即可，实际路径见应用设置。</span>
          </div>
        </article>

        <ul class="plist">
          <li
            v-for="(item, index) in principles"
            :key="item.title"
            class="pitem"
            data-reveal
            :style="{ '--reveal-delay': `${index * 70}ms` }"
          >
            <div class="pitem__head">
              <h3 class="pitem__title">{{ item.title }}</h3>
              <span class="pitem__tag mono">{{ item.tag }}</span>
            </div>
            <p class="pitem__text">{{ item.text }}</p>
          </li>
        </ul>
      </div>
    </div>
  </section>
</template>

<style scoped>
.principles {
  background: var(--paper);
  color: var(--ink);
}

.principles__grid {
  display: grid;
  grid-template-columns: minmax(0, 0.92fr) minmax(0, 1.08fr);
  gap: clamp(32px, 5vw, 72px);
  align-items: start;
}

.plead {
  background: var(--ink);
  color: var(--text);
  padding: clamp(28px, 3.6vw, 44px);
  border-radius: 20px;
}

.plead__label {
  font-family: var(--font-mono);
  font-size: 11.5px;
  color: var(--amber);
  letter-spacing: 0.06em;
  margin-bottom: 16px;
}

.plead__title {
  font-size: clamp(1.8rem, 3.2vw, 2.6rem);
  line-height: 1.18;
  color: var(--text);
  margin-bottom: 16px;
}

.plead__text {
  font-size: 14.5px;
  line-height: 1.85;
  color: var(--text-soft);
  max-width: 30em;
}

.plead__tree {
  margin: 26px 0 0;
  padding: 18px 20px;
  background: var(--ink-2);
  border: 1px solid var(--line);
  border-radius: 12px;
  font-size: 12.5px;
  line-height: 1.9;
  color: var(--text-soft);
  overflow-x: auto;
}

.plead__root {
  color: var(--amber);
}

.plead__foot {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 10px 14px;
  margin-top: 18px;
}

.plead__tag {
  font-size: 11px;
  color: var(--ink);
  background: var(--amber);
  padding: 3px 9px;
  border-radius: 999px;
}

.plead__note {
  font-size: 13px;
  color: var(--muted);
}

.plist {
  border-top: 1.5px solid var(--ink);
}

.pitem {
  padding: clamp(20px, 2.2vw, 26px) 0;
  border-bottom: 1px solid var(--line-dark);
  transition: padding-left 0.3s var(--ease);
}

.pitem:hover {
  padding-left: 10px;
}

.pitem__head {
  display: flex;
  align-items: baseline;
  justify-content: space-between;
  gap: 16px;
  margin-bottom: 8px;
}

.pitem__title {
  font-family: var(--font-display);
  font-weight: 900;
  font-size: clamp(1.3rem, 2.2vw, 1.75rem);
  line-height: 1.3;
  color: var(--ink);
}

.pitem__tag {
  flex: none;
  font-size: 11px;
  color: rgba(14, 15, 18, 0.62);
  white-space: nowrap;
}

.pitem__text {
  max-width: 38em;
  font-size: 14.5px;
  line-height: 1.85;
  color: rgba(14, 15, 18, 0.74);
}

@media (max-width: 899px) {
  .principles__grid {
    grid-template-columns: minmax(0, 1fr);
  }
}

@media (max-width: 520px) {
  .pitem__head {
    flex-direction: column;
    align-items: flex-start;
    gap: 4px;
  }
}
</style>
