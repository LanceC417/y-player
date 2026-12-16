<script setup>
import YMark from './YMark.vue';

const phrases = [
  '无广告',
  '无账号',
  '无片源',
  '不改原片',
  '默认不联网',
  '不复制原文件',
  '零追踪',
  '本地优先',
  '不转码',
];
</script>

<template>
  <div class="ticker" role="note" aria-label="产品承诺：无广告、无账号、无片源、不改原片、默认不联网、不复制原文件、零追踪、本地优先、不转码">
    <div class="ticker__track" aria-hidden="true">
      <div v-for="group in 2" :key="group" class="ticker__group">
        <span v-for="phrase in phrases" :key="phrase" class="ticker__item">
          {{ phrase }}
          <YMark class="ticker__glyph" :weight="240" />
        </span>
      </div>
    </div>
  </div>
</template>

<style scoped>
.ticker {
  overflow: hidden;
  background: var(--amber);
  color: var(--ink);
  border-top: 1px solid var(--ink);
  border-bottom: 1px solid var(--ink);
}

.ticker__track {
  display: flex;
  width: max-content;
  animation: ticker 34s linear infinite;
}

.ticker:hover .ticker__track {
  animation-play-state: paused;
}

.ticker__group {
  display: flex;
  align-items: center;
}

.ticker__item {
  display: inline-flex;
  align-items: center;
  gap: 22px;
  padding: 14px 22px 14px 0;
  font-size: clamp(16px, 1.9vw, 21px);
  font-weight: 700;
  letter-spacing: 0.02em;
  white-space: nowrap;
}

.ticker__glyph {
  width: 18px;
  height: 18px;
  flex: none;
}

@keyframes ticker {
  from {
    transform: translateX(0);
  }
  to {
    transform: translateX(-50%);
  }
}

@media (prefers-reduced-motion: reduce) {
  .ticker__track {
    animation: none;
  }
}
</style>
