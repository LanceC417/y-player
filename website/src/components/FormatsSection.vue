<script setup>
import { ref, computed } from 'vue';

const formats = [
  {
    id: 'MP4', status: 'ok', short: '可播放',
    v1: '可直接播放（系统硬解）', v2: '持续支持',
    note: '最常见的视频容器，手机与相机拍摄的主流选择。',
  },
  {
    id: 'M4V', status: 'ok', short: '可播放',
    v1: '可直接播放（系统硬解）', v2: '持续支持',
    note: 'Apple 生态常见的 MP4 变体，系统解码支持即可播放。',
  },
  {
    id: 'MKV', status: 'ok', short: '可播放',
    v1: '可直接播放（系统硬解）', v2: '字幕与音轨切换（V1.1 规划）',
    note: '剧集与动漫常见的多轨容器；播放能力以系统硬解与片源编码为准。',
  },
  {
    id: 'TS', status: 'ok', short: '可播放',
    v1: '可直接播放（系统硬解）', v2: '持续支持',
    note: '录播与传输流常见容器，按系统解码能力播放。',
  },
  {
    id: 'FLV', status: 'ok', short: '可播放',
    v1: '可直接播放（系统硬解）', v2: '持续支持',
    note: '老牌网络视频格式，系统支持即可直接播放。',
  },
  {
    id: 'MOV', status: 'no', short: '暂不支持',
    v1: '明确说明原因，不黑屏', v2: '自研 demuxer + 系统硬解（V2.0 规划）',
    note: 'iPhone 与相机拍摄常见格式。V1.0 会给出说明，并提供「用系统播放器打开」的出口，原文件不动。',
  },
  {
    id: 'AVI', status: 'no', short: '暂不支持',
    v1: '明确说明原因，不黑屏', v2: '自研 demuxer + 系统硬解（V2.0 规划）',
    note: '老设备与本地收藏常见容器。同样提供系统播放器入口作为兜底。',
  },
  {
    id: 'WebM', status: 'eval', short: '待评估',
    v1: '暂不支持', v2: '按用户真实持有量评估',
    note: '只在有明确需求与合规评估通过后才会纳入，不提前承诺。',
  },
  {
    id: 'WMV', status: 'eval', short: '待评估',
    v1: '暂不支持', v2: '按用户真实持有量评估',
    note: '更多容器依赖解码内核与授权评估，不盲目堆格式。',
  },
];

const activeId = ref('MP4');
const active = computed(() => formats.find((f) => f.id === activeId.value) || formats[0]);

function statusLabel(format) {
  if (format.status === 'ok') return 'V1.0 可播放';
  if (format.status === 'no') return 'V1.0 暂不支持';
  return '后续版本评估';
}
</script>

<template>
  <section id="formats" class="section formats">
    <div class="container">
      <div class="sec-head" data-reveal>
        <p class="sec-head__note">格式支持 · 能播就写能播，不能播就说清楚</p>
        <h2 class="sec-head__title">支持什么，<br />先说实话。</h2>
        <p class="sec-head__lead">
          V1.0 使用系统解码能力播放常见容器；遇到暂不支持的格式，会解释原因并给出下一步，而不是静默黑屏。
        </p>
      </div>

      <div class="fmt-grid">
        <div class="fmt-chips" role="tablist" aria-label="选择视频格式" data-reveal>
          <button
            v-for="format in formats"
            :key="format.id"
            type="button"
            role="tab"
            class="fmt-chip"
            :class="[`fmt-chip--${format.status}`, { on: activeId === format.id }]"
            :aria-selected="activeId === format.id"
            @click="activeId = format.id"
          >
            <span class="fmt-chip__code mono">{{ format.id }}</span>
            <span class="fmt-chip__short">{{ format.short }}</span>
          </button>
        </div>

        <div class="fmt-detail" data-reveal style="--reveal-delay: 90ms">
          <Transition name="fmt" mode="out-in">
            <div :key="active.id">
              <div class="fmt-detail__head">
                <span class="fmt-detail__code serif">{{ active.id }}</span>
                <span class="fmt-badge" :class="`fmt-badge--${active.status}`">{{ statusLabel(active) }}</span>
              </div>
              <dl class="fmt-rows">
                <div>
                  <dt>V1.0 状态</dt>
                  <dd>{{ active.v1 }}</dd>
                </div>
                <div>
                  <dt>V2.0 计划</dt>
                  <dd>{{ active.v2 }}</dd>
                </div>
                <div>
                  <dt>说明</dt>
                  <dd>{{ active.note }}</dd>
                </div>
              </dl>
            </div>
          </Transition>
        </div>
      </div>

      <p class="fmt-note" data-reveal>
        能否播放还取决于片源编码是否在设备硬解能力范围内。Y播放器不改原片、不转码，也不用软件解码冒充「流畅」。
      </p>
    </div>
  </section>
</template>

<style scoped>
.formats {
  background: var(--ink);
  border-top: 1px solid var(--line);
}

.fmt-grid {
  display: grid;
  grid-template-columns: minmax(0, 1fr) minmax(0, 1fr);
  gap: clamp(20px, 3vw, 40px);
  align-items: stretch;
}

.fmt-chips {
  display: grid;
  grid-template-columns: repeat(3, minmax(0, 1fr));
  gap: 10px;
  align-content: start;
}

.fmt-chip {
  display: flex;
  flex-direction: column;
  align-items: flex-start;
  gap: 4px;
  padding: 16px 18px;
  border: 1px solid var(--line);
  border-radius: 14px;
  background: var(--ink-2);
  text-align: left;
  transition:
    border-color 0.2s var(--ease),
    background-color 0.2s var(--ease),
    color 0.2s var(--ease),
    transform 0.2s var(--ease);
}

.fmt-chip:hover {
  border-color: var(--line-strong);
  transform: translateY(-2px);
}

.fmt-chip__code {
  font-size: 17px;
  font-weight: 700;
  letter-spacing: 0.02em;
  color: var(--text);
}

.fmt-chip__short {
  font-size: 11.5px;
  color: var(--muted);
}

.fmt-chip--ok .fmt-chip__short {
  color: var(--amber);
}

.fmt-chip--no .fmt-chip__short {
  color: var(--text-soft);
}

.fmt-chip.on {
  background: var(--amber);
  border-color: var(--amber);
}

.fmt-chip.on .fmt-chip__code,
.fmt-chip.on .fmt-chip__short {
  color: var(--ink);
}

.fmt-detail {
  border: 1px solid var(--line);
  border-radius: 20px;
  background: var(--ink-2);
  padding: clamp(24px, 3.2vw, 40px);
  display: flex;
  flex-direction: column;
  justify-content: center;
  min-height: 300px;
}

.fmt-detail__head {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 12px 18px;
  padding-bottom: 22px;
  border-bottom: 1px solid var(--line);
}

.fmt-detail__code {
  font-size: clamp(2.6rem, 6vw, 4.4rem);
  line-height: 1;
  color: var(--text);
}

.fmt-badge {
  font-size: 12px;
  padding: 4px 11px;
  border-radius: 999px;
  border: 1px solid var(--line-strong);
  color: var(--text-soft);
  white-space: nowrap;
}

.fmt-badge--ok {
  background: var(--amber);
  border-color: var(--amber);
  color: var(--ink);
  font-weight: 600;
}

.fmt-badge--no {
  border-color: var(--amber);
  color: var(--amber);
}

.fmt-rows {
  display: grid;
  gap: 0;
  margin-top: 6px;
}

.fmt-rows div {
  display: grid;
  grid-template-columns: 88px minmax(0, 1fr);
  gap: 16px;
  padding: 14px 0;
  border-bottom: 1px solid var(--line);
}

.fmt-rows div:last-child {
  border-bottom: none;
  padding-bottom: 0;
}

.fmt-rows dt {
  font-family: var(--font-mono);
  font-size: 11.5px;
  color: var(--muted);
  padding-top: 3px;
}

.fmt-rows dd {
  font-size: 14.5px;
  line-height: 1.75;
  color: var(--text-soft);
}

.fmt-note {
  margin-top: 24px;
  max-width: 68em;
  font-size: 13px;
  line-height: 1.8;
  color: var(--muted);
}

.fmt-enter-active,
.fmt-leave-active {
  transition:
    opacity 0.18s var(--ease),
    transform 0.18s var(--ease);
}

.fmt-enter-from,
.fmt-leave-to {
  opacity: 0;
  transform: translateY(6px);
}

@media (max-width: 899px) {
  .fmt-grid {
    grid-template-columns: minmax(0, 1fr);
  }

  .fmt-detail {
    min-height: 0;
  }
}

@media (max-width: 480px) {
  .fmt-chips {
    gap: 8px;
  }

  .fmt-chip {
    padding: 12px 12px;
  }

  .fmt-chip__code {
    font-size: 15px;
  }

  .fmt-rows div {
    grid-template-columns: 1fr;
    gap: 4px;
  }
}
</style>
