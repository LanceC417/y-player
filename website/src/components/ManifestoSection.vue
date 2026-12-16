<script setup>
const principles = [
  {
    title: '不投广告，不做账号',
    text: '没有开屏广告、信息流或会员解锁，也没有登录、手机号与用户画像。',
    tag: '0 广告 / 0 账号',
  },
  {
    title: '不转码，不改原片',
    text: '播放输出等于片源本身：不转码、不重封装、不改文件名、不做画面遮蔽。',
    tag: '原片直出',
  },
  {
    title: '不复制原文件',
    text: '系统选择器、系统分享、文件管理的「打开方式」只建立索引，文件留在原地。',
    tag: '索引，不是拷贝',
  },
  {
    title: '默认不联网',
    text: 'V1.0 不声明网络权限；只有你主动添加网络位置后，才连接自己配置的地址。',
    tag: '本地优先',
  },
  {
    title: '失败，也必须说清楚',
    text: '无法播放时说明原因并给出下一步：交给系统播放器，或等待后续版本，不静默黑屏。',
    tag: '不黑屏',
  },
];
</script>

<template>
  <section id="principles" class="section on-paper principles">
    <div class="container">
      <div class="sec-head" data-reveal>
        <p class="sec-head__note">产品原则 · 我们先决定不做什么</p>
        <h2 class="sec-head__title">没有内容平台，<br />只有一台播放器。</h2>
        <p class="sec-head__lead">
          Y播放器不靠内容留住你，也不靠广告养活自己。它只做一件事：把你自己的视频，完整、顺畅、不动分毫地播放出来。
        </p>
      </div>

      <div class="principles__grid">
        <article class="plead" data-reveal>
          <p class="plead__label">定位</p>
          <h3 class="plead__title serif">不提供片源，<br />不运营服务端。</h3>
          <p class="plead__text">
            Y播放器不是在线视频平台。它不内置任何影片、不做资源站、不帮你找片。
            首页出现的每一个文件，都来自你的设备，或你主动配置的私有网络位置。
          </p>
          <pre class="plead__tree mono" aria-label="默认片库目录结构示例"><span class="plead__root">Download/YPlayer/</span>
├─ 海边日落.mp4
├─ 山间延时.ts
└─ 剧集/
   ├─ 第1集 启程.mp4
   └─ 第2集 夜宿.mkv</pre>
          <div class="plead__foot">
            <span class="plead__tag mono">默认工作目录</span>
            <span class="plead__note">放进去，回到应用就能看到。</span>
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
