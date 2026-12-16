<script setup>
import YMark from './YMark.vue';
import AppDemo from './AppDemo.vue';
</script>

<template>
  <section id="top" class="hero">
    <div class="hero__bg" aria-hidden="true">
      <YMark class="hero__mark" :weight="78" />
    </div>

    <div class="container hero__grid">
      <div class="hero__copy">
        <p class="hero__meta">
          <span class="hero__dot"></span>
          HarmonyOS 7 · API 26+ 原生应用
          <span class="hero__sep">/</span>
          <span class="mono">V1.0 可运行原型</span>
        </p>

        <h1 class="hero__title serif">
          <span class="hero__line">片是你的，</span>
          <span class="hero__line">播放器也是你的。</span>
        </h1>

        <p class="hero__lead">
          Y播放器（YPlayer）是一款 HarmonyOS 原生本地 / 私有网络视频播放器。不提供片源、不运营服务端，
          没有广告、账号和追踪；默认不联网，也绝不改动你的原片。
        </p>

        <div class="hero__actions">
          <a href="#preview" class="btn btn--amber">上手体验界面</a>
          <a href="#roadmap" class="btn btn--ghost">看版本路线</a>
        </div>

        <dl class="hero__spec">
          <div>
            <dt>平台</dt>
            <dd>HarmonyOS 7 · API 26+</dd>
          </div>
          <div>
            <dt>设备</dt>
            <dd>手机 / 平板 / 2in1</dd>
          </div>
          <div>
            <dt>当前</dt>
            <dd>V1.0 可运行原型（非发布版）</dd>
          </div>
        </dl>
      </div>

      <div id="preview" class="hero__stage">
        <AppDemo />
      </div>
    </div>
  </section>
</template>

<style scoped>
.hero {
  position: relative;
  overflow: hidden;
  padding-top: calc(var(--header-h) + clamp(36px, 5vw, 72px));
  padding-bottom: clamp(48px, 6vw, 84px);
  background: var(--ink);
}

.hero__bg {
  position: absolute;
  inset: 0;
  pointer-events: none;
  z-index: 0;
}

.hero__mark {
  position: absolute;
  top: -6%;
  right: -10%;
  width: min(62vw, 780px);
  height: auto;
  color: var(--amber);
  opacity: 0.08;
}

.hero__grid {
  position: relative;
  z-index: 1;
  display: grid;
  grid-template-columns: minmax(0, 1fr) minmax(0, 1fr);
  gap: clamp(32px, 4.2vw, 60px);
  align-items: center;
}

.hero__copy {
  min-width: 0;
}

.hero__meta {
  display: flex;
  align-items: center;
  flex-wrap: wrap;
  gap: 8px;
  font-size: 12.5px;
  letter-spacing: 0.02em;
  color: var(--text-soft);
  margin-bottom: clamp(20px, 2.6vw, 32px);
  animation: heroUp 0.7s var(--ease) both;
}

.hero__dot {
  width: 8px;
  height: 8px;
  background: var(--amber);
  border-radius: 50%;
  flex: none;
}

.hero__sep {
  color: var(--muted);
}

.hero__meta .mono {
  color: var(--muted);
  font-size: 11.5px;
}

.hero__title {
  font-size: clamp(2.3rem, 4.5vw, 4.15rem);
  line-height: 1.1;
  letter-spacing: -0.025em;
  color: var(--text);
  margin-bottom: clamp(20px, 2.4vw, 30px);
}

.hero__line {
  display: block;
  white-space: nowrap;
  animation: heroUp 0.85s var(--ease) both;
}

@media (max-width: 359px) {
  .hero__line {
    white-space: normal;
  }
}

.hero__line:nth-child(1) {
  animation-delay: 0.06s;
}

.hero__line:nth-child(2) {
  animation-delay: 0.16s;
}

.hero__lead {
  max-width: 34em;
  font-size: clamp(1rem, 1.25vw, 1.1rem);
  line-height: 1.85;
  color: var(--text-soft);
  animation: heroUp 0.85s var(--ease) 0.26s both;
}

.hero__actions {
  display: flex;
  flex-wrap: wrap;
  gap: 12px;
  margin-top: clamp(24px, 3vw, 34px);
  animation: heroUp 0.85s var(--ease) 0.34s both;
}

.hero__spec {
  margin-top: clamp(28px, 4vw, 44px);
  border-top: 1px solid var(--line);
  max-width: 30em;
  animation: heroUp 0.85s var(--ease) 0.42s both;
}

.hero__spec div {
  display: flex;
  align-items: baseline;
  gap: 18px;
  padding: 10px 0;
  border-bottom: 1px solid var(--line);
}

.hero__spec dt {
  flex: none;
  width: 40px;
  font-family: var(--font-mono);
  font-size: 11.5px;
  color: var(--muted);
}

.hero__spec dd {
  font-size: 13.5px;
  color: var(--text-soft);
}

.hero__stage {
  min-width: 0;
  animation: heroUp 0.95s var(--ease) 0.2s both;
  scroll-margin-top: calc(var(--header-h) + 24px);
}

@keyframes heroUp {
  from {
    opacity: 0;
    transform: translateY(22px);
  }
  to {
    opacity: 1;
    transform: none;
  }
}

@media (max-width: 959px) {
  .hero__grid {
    grid-template-columns: minmax(0, 1fr);
    gap: 40px;
  }

  .hero__mark {
    top: -2%;
    right: -22%;
    width: min(88vw, 560px);
    opacity: 0.06;
  }

  .hero__lead {
    max-width: 38em;
  }

  .hero__spec {
    max-width: 100%;
  }
}

@media (max-width: 520px) {
  .hero {
    padding-top: calc(var(--header-h) + 28px);
  }

  .hero__actions .btn {
    flex: 1 1 auto;
  }
}

@media (prefers-reduced-motion: reduce) {
  .hero__meta,
  .hero__line,
  .hero__lead,
  .hero__actions,
  .hero__spec,
  .hero__stage {
    animation: none;
  }
}
</style>
