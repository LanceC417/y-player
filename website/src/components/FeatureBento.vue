<script setup>
import { ref, computed } from 'vue';
import SceneArt from './SceneArt.vue';

const files = [
  { name: '第10集 归途.mp4', ext: 'MP4', mtime: 6, time: '12-06', progress: 0 },
  { name: '第2集 夜宿.mkv', ext: 'MKV', mtime: 14, time: '12-14', progress: 62 },
  { name: '第1集 启程.mp4', ext: 'MP4', mtime: 10, time: '12-10', progress: 100 },
];

const sortModes = [
  { id: 'name_asc', label: '名称（自然）↑' },
  { id: 'name_desc', label: '名称（自然）↓' },
  { id: 'time', label: '修改时间' },
];

const sortMode = ref('name_asc');
const held = ref(false);
const pipOn = ref(false);

const collator = new Intl.Collator('zh-Hans-CN', { numeric: true, sensitivity: 'base' });

const sortedFiles = computed(() => {
  const list = files.slice();
  if (sortMode.value === 'name_desc') list.sort((a, b) => collator.compare(b.name, a.name));
  else if (sortMode.value === 'time') list.sort((a, b) => b.mtime - a.mtime);
  else list.sort((a, b) => collator.compare(a.name, b.name));
  return list;
});

const sortNote = computed(() => {
  if (sortMode.value === 'name_desc') return '倒序同样按自然数比较，不会出现「第 9 集排在第 10 集后面」的错位。';
  if (sortMode.value === 'time') return '按修改时间与最近观看时间取较新者排序，最近碰过的片子排最前。';
  return '自然排序：第 1 集 → 第 2 集 → 第 10 集，不会把第 10 集排到第 2 集前面。';
});

function startHold() {
  held.value = true;
}

function stopHold() {
  held.value = false;
}
</script>

<template>
  <section id="features" class="section features">
    <div class="container">
      <div class="sec-head" data-reveal>
        <p class="sec-head__note">V1.0 已落地的能力 · 有一处可以按住试试</p>
        <h2 class="sec-head__title">播放器该有的手感，<br />一个不少。</h2>
        <p class="sec-head__lead">
          片库、播放、续播与系统播控都已就位。不堆用不上的功能，但每天都会用到的细节，都做扎实。
        </p>
      </div>

      <div class="bento">
        <!-- 片库排序 -->
        <article class="bcell bcell--library" data-reveal>
          <div class="bcell__top">
            <h3 class="bcell__title">片库，按你的习惯排。</h3>
            <span class="bmeta">列表 / 宫格 · 文件夹优先</span>
          </div>
          <p class="bcell__text">
            文件夹始终排在视频前面；支持名称自然排序、类型与时间三档排序，列表与宫格随时切换，多选后可收藏或移出片库。
          </p>

          <div class="sort-demo">
            <div class="sort-demo__chips" role="group" aria-label="排序方式演示">
              <button
                v-for="mode in sortModes"
                :key="mode.id"
                type="button"
                :class="{ on: sortMode === mode.id }"
                :aria-pressed="sortMode === mode.id"
                @click="sortMode = mode.id"
              >
                {{ mode.label }}
              </button>
            </div>
            <TransitionGroup name="srow" tag="ul" class="sort-demo__list">
              <li v-for="file in sortedFiles" :key="file.name" class="srow">
                <span class="srow__ic">
                  <svg viewBox="0 0 16 16">
                    <rect x="2" y="3" width="12" height="10" rx="1.4" />
                    <path d="M6.8 6 L10.2 8 L6.8 10 Z" />
                  </svg>
                </span>
                <span class="srow__name">{{ file.name }}</span>
                <span class="srow__prog" aria-hidden="true"><i :style="{ width: file.progress + '%' }"></i></span>
                <span class="srow__meta mono">{{ file.ext }} · {{ file.time }}</span>
              </li>
            </TransitionGroup>
          </div>
          <p class="sort-demo__note">{{ sortNote }}</p>
        </article>

        <!-- 长按 2x -->
        <article class="bcell bcell--speed" data-reveal style="--reveal-delay: 80ms">
          <div class="bcell__top">
            <h3 class="bcell__title bcell__title--ink">长按画面，瞬时 2×。</h3>
            <span class="bmeta bmeta--ink">四档倍速</span>
          </div>
          <p class="bcell__text bcell__text--ink">
            按住画面立即加速，松手恢复到长按前的倍速；按住后下滑可锁定 2×。默认倍速支持 0.5× / 1× / 1.5× / 2×。
          </p>

          <button
            type="button"
            class="speed-pad"
            :class="{ held }"
            @pointerdown="startHold"
            @pointerup="stopHold"
            @pointercancel="stopHold"
            @pointerleave="stopHold"
            @keydown.space.prevent="startHold"
            @keyup.space.prevent="stopHold"
            @blur="stopHold"
          >
            <span class="speed-pad__value mono">{{ held ? '2.0×' : '1.0×' }}</span>
            <span class="speed-pad__label">{{ held ? '快进中 · 松手恢复' : '按住不放试试' }}</span>
            <span class="speed-pad__bars" aria-hidden="true">
              <i v-for="n in 14" :key="n" :style="{ animationDelay: `${n * 55}ms` }"></i>
            </span>
          </button>
          <p class="bcell__foot">与播放页手势一致：不通过改颜色或边缘高亮来「提示」长按。</p>
        </article>

        <!-- 进度记忆 -->
        <article class="bcell bcell--resume" data-reveal>
          <div class="bcell__top">
            <h3 class="bcell__title bcell__title--ink">每部片，都记得看到哪。</h3>
            <span class="bmeta bmeta--ink">续播 · 连播</span>
          </div>
          <p class="bcell__text bcell__text--ink">
            进度每 5 秒落盘，暂停、切集、退后台时也会保存；看到 98% 记为已看完，从头播放会重新计时。同目录自动连播，最后一集播完停止。
          </p>

          <ul class="eps">
            <li class="ep">
              <div class="ep__head"><span>第1集 启程.mp4</span><span class="mono">已看完</span></div>
              <div class="ep__bar"><i style="width: 100%"></i></div>
            </li>
            <li class="ep ep--current">
              <div class="ep__head"><span>第2集 夜宿.mkv</span><span class="mono">01:58 / 03:12</span></div>
              <div class="ep__bar"><i style="width: 62%"></i></div>
            </li>
            <li class="ep">
              <div class="ep__head"><span>第10集 归途.mp4</span><span class="mono">未播放</span></div>
              <div class="ep__bar"><i style="width: 0%"></i></div>
            </li>
          </ul>
        </article>

        <!-- 系统能力 -->
        <article class="bcell bcell--system" data-reveal style="--reveal-delay: 80ms">
          <div class="bcell__top">
            <h3 class="bcell__title">系统原生能力，接得住。</h3>
            <span class="bmeta">PiP · AVSession · 沉浸光感</span>
          </div>
          <p class="bcell__text">
            不是把网页包一层壳：画中画、系统播控中心、缩略图缓存与后台扫描，都按 HarmonyOS 原生方式实现。
          </p>

          <div class="pip-stage" :class="{ 'pip-stage--on': pipOn }">
            <span class="pip-stage__home mono">桌面</span>
            <div class="pip-stage__screen">
              <SceneArt scene="sunset" />
              <div class="pip-stage__bar">
                <span class="pip-stage__name">海边日落.mp4</span>
                <span class="pip-stage__tag mono">{{ pipOn ? '小窗播放中 · 关闭即停' : '全屏播放' }}</span>
              </div>
            </div>
          </div>

          <div class="system-bottom">
            <ul class="system-list">
              <li><b>画中画</b>设备支持时自动小窗，关闭即停止播放</li>
              <li><b>AVSession 播控</b>播放 / 暂停 / 切集 / 倍速 / 进度双向同步</li>
              <li><b>缩略图</b>并发 3 + 内存与磁盘缓存，大目录快滚不卡</li>
            </ul>
            <button type="button" class="btn btn--sm btn--ghost pip-toggle" @click="pipOn = !pipOn">
              {{ pipOn ? '退出小窗演示' : '试试小窗' }}
            </button>
          </div>
        </article>

        <!-- 导入 + 默认目录 -->
        <article class="bcell bcell--wide" data-reveal>
          <div class="wide-grid">
            <div>
              <div class="bcell__top">
                <h3 class="bcell__title">导入，不搬家。</h3>
                <span class="bmeta">三条入口 · 原文件不动</span>
              </div>
              <p class="bcell__text">
                不管从哪条路进来，都只在原地建立索引：不复制、不移动、不改名，也不把文件塞进应用沙箱。
              </p>
              <ul class="import-list">
                <li>
                  <span class="import-list__tag mono">目录</span>
                  <div>
                    <b>默认工作目录</b>
                    把视频放进 <code class="mono">Download/YPlayer</code>，回到应用自动节流刷新。
                  </div>
                </li>
                <li>
                  <span class="import-list__tag mono">选择器</span>
                  <div>
                    <b>系统文件选择器</b>
                    首页点「导入」，选择视频文件，或一次选择一个文件夹。
                  </div>
                </li>
                <li>
                  <span class="import-list__tag mono">分享</span>
                  <div>
                    <b>系统分享 / 打开方式</b>
                    在文件管理里分享给 Y播放器，连续分享也会依次处理。
                  </div>
                </li>
              </ul>
            </div>

            <div class="term">
              <div class="term__bar">
                <span class="mono">本机片库 · 后台递归扫描</span>
                <span class="term__status mono"><i></i>taskpool</span>
              </div>
              <pre class="term__body mono"><span class="term__path">Download/YPlayer</span>
├─ 海边日落.mp4        <span class="term__dim">86.4 MB</span>
├─ 山间延时.ts          <span class="term__dim">48.1 MB</span>
└─ 剧集/
   ├─ 第1集 启程.mp4   <span class="term__dim">412 MB</span>
   └─ 第2集 夜宿.mkv   <span class="term__dim">688 MB</span>
<span class="term__cursor">▌</span> 递归 8 层 · 跳过隐藏文件 · 扫描失败保留旧片库</pre>
            </div>
          </div>
        </article>
      </div>
    </div>
  </section>
</template>

<style scoped>
.features {
  background: var(--ink);
  border-top: 1px solid var(--line);
}

.bento {
  display: grid;
  grid-template-columns: repeat(12, minmax(0, 1fr));
  gap: clamp(14px, 1.6vw, 20px);
}

.bcell {
  display: flex;
  flex-direction: column;
  min-width: 0;
  padding: clamp(22px, 2.8vw, 36px);
  border: 1px solid var(--line);
  border-radius: 20px;
  background: var(--ink-2);
}

.bcell--library {
  grid-column: span 7;
}

.bcell--speed {
  grid-column: span 5;
  background: var(--amber);
  border-color: var(--amber);
  color: var(--ink);
}

.bcell--resume {
  grid-column: span 5;
  background: var(--paper);
  border-color: var(--paper);
  color: var(--ink);
}

.bcell--system {
  grid-column: span 7;
}

.bcell--wide {
  grid-column: span 12;
}

.bcell__top {
  display: flex;
  flex-wrap: wrap;
  align-items: baseline;
  justify-content: space-between;
  gap: 6px 16px;
  margin-bottom: 10px;
}

.bcell__title {
  font-family: var(--font-display);
  font-weight: 900;
  font-size: clamp(1.4rem, 2.2vw, 1.85rem);
  line-height: 1.25;
  letter-spacing: -0.01em;
}

.bcell__title--ink {
  color: var(--ink);
}

.bmeta {
  font-family: var(--font-mono);
  font-size: 11px;
  color: var(--muted);
  white-space: nowrap;
}

.bmeta--ink {
  color: rgba(14, 15, 18, 0.66);
}

.bcell__text {
  font-size: 14.5px;
  line-height: 1.85;
  color: var(--text-soft);
  max-width: 40em;
}

.bcell__text--ink {
  color: rgba(14, 15, 18, 0.78);
}

/* 排序演示 */
.sort-demo {
  margin-top: auto;
  padding-top: 22px;
}

.sort-demo__chips {
  display: flex;
  flex-wrap: wrap;
  gap: 8px;
  margin-bottom: 14px;
}

.sort-demo__chips button {
  padding: 7px 13px;
  border-radius: 999px;
  border: 1px solid var(--line-strong);
  font-size: 12.5px;
  color: var(--text-soft);
  transition:
    background-color 0.2s var(--ease),
    border-color 0.2s var(--ease),
    color 0.2s var(--ease);
}

.sort-demo__chips button:hover {
  border-color: var(--amber);
  color: var(--amber);
}

.sort-demo__chips button.on {
  background: var(--amber);
  border-color: var(--amber);
  color: var(--ink);
  font-weight: 600;
}

.sort-demo__list {
  position: relative;
  border: 1px solid var(--line);
  border-radius: 12px;
  overflow: hidden;
  background: var(--ink);
}

.srow {
  display: flex;
  align-items: center;
  gap: 12px;
  padding: 11px 14px;
  border-top: 1px solid var(--line);
  background: var(--ink);
}

.srow:first-child {
  border-top: none;
}

.srow-move {
  transition: transform 0.38s var(--ease);
}

.srow__ic {
  width: 26px;
  height: 26px;
  flex: none;
  border-radius: 7px;
  background: var(--ink-3);
  color: var(--text-soft);
  display: inline-flex;
  align-items: center;
  justify-content: center;
}

.srow__ic svg {
  width: 14px;
  height: 14px;
  fill: none;
  stroke: currentColor;
  stroke-width: 1.5;
  stroke-linecap: round;
  stroke-linejoin: round;
}

.srow__name {
  flex: 1;
  min-width: 0;
  font-size: 13.5px;
  color: var(--text);
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}

.srow__prog {
  width: 46px;
  height: 3px;
  flex: none;
  border-radius: 99px;
  background: var(--ink-3);
  overflow: hidden;
}

.srow__prog i {
  display: block;
  height: 100%;
  background: var(--amber);
}

.srow__meta {
  flex: none;
  font-size: 11px;
  color: var(--muted);
  white-space: nowrap;
}

.sort-demo__note {
  margin-top: 12px;
  font-size: 12.5px;
  line-height: 1.7;
  color: var(--muted);
}

/* 长按 2x */
.speed-pad {
  position: relative;
  margin-top: auto;
  width: 100%;
  min-height: 128px;
  padding: 20px;
  border-radius: 16px;
  background: var(--ink);
  color: var(--text);
  display: flex;
  flex-direction: column;
  align-items: flex-start;
  justify-content: center;
  gap: 4px;
  text-align: left;
  touch-action: none;
  overflow: hidden;
  transition: transform 0.2s var(--ease);
}

.speed-pad.held {
  transform: scale(0.985);
}

.speed-pad__value {
  font-size: clamp(2rem, 3.4vw, 2.8rem);
  font-weight: 700;
  line-height: 1;
  color: var(--amber);
}

.speed-pad__label {
  font-size: 13px;
  color: var(--text-soft);
}

.speed-pad__bars {
  position: absolute;
  right: 20px;
  bottom: 22px;
  display: flex;
  align-items: flex-end;
  gap: 4px;
  height: 34px;
}

.speed-pad__bars i {
  width: 4px;
  height: 8px;
  background: var(--amber);
  border-radius: 2px;
  opacity: 0.45;
}

.speed-pad.held .speed-pad__bars i {
  animation: bars 0.55s ease-in-out infinite alternate;
  opacity: 1;
}

@keyframes bars {
  from {
    height: 6px;
  }
  to {
    height: 32px;
  }
}

.bcell__foot {
  margin-top: 12px;
  font-size: 12.5px;
  line-height: 1.7;
  color: rgba(14, 15, 18, 0.72);
}

/* 续播 */
.eps {
  margin-top: auto;
  padding-top: 22px;
}

.ep {
  padding: 13px 0;
  border-top: 1px solid var(--line-dark);
}

.ep__head {
  display: flex;
  align-items: baseline;
  justify-content: space-between;
  gap: 12px;
  font-size: 13.5px;
  font-weight: 600;
  color: var(--ink);
  margin-bottom: 8px;
}

.ep__head .mono {
  font-size: 11px;
  font-weight: 400;
  color: rgba(14, 15, 18, 0.6);
  white-space: nowrap;
}

.ep__bar {
  height: 4px;
  border-radius: 99px;
  background: rgba(14, 15, 18, 0.14);
  overflow: hidden;
}

.ep__bar i {
  display: block;
  height: 100%;
  background: var(--ink);
  border-radius: inherit;
}

.ep--current .ep__bar i {
  background: var(--amber-deep);
}

.ep--current .ep__head .mono {
  color: var(--ink);
}

/* 系统能力 */
.pip-stage {
  position: relative;
  margin-top: auto;
  margin-bottom: 18px;
  height: clamp(150px, 15vw, 184px);
  border-radius: 14px;
  border: 1px solid var(--line);
  background: var(--ink);
  overflow: hidden;
}

.pip-stage__home {
  position: absolute;
  left: 16px;
  top: 14px;
  font-size: 11px;
  color: var(--muted);
  opacity: 0;
  transition: opacity 0.3s var(--ease);
}

.pip-stage--on .pip-stage__home {
  opacity: 1;
}

.pip-stage__screen {
  position: absolute;
  inset: 0;
  overflow: hidden;
  border-radius: 0;
  border: 1px solid transparent;
  transition:
    inset 0.45s var(--ease),
    border-radius 0.45s var(--ease),
    box-shadow 0.45s var(--ease);
}

.pip-stage--on .pip-stage__screen {
  inset: 38px 16px 14px auto;
  width: 44%;
  border-radius: 10px;
  border-color: var(--line-strong);
  box-shadow: 0 14px 30px rgba(0, 0, 0, 0.5);
}

.pip-stage__bar {
  position: absolute;
  left: 0;
  right: 0;
  bottom: 0;
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  justify-content: space-between;
  gap: 2px 10px;
  padding: 8px 12px;
  background: rgba(0, 0, 0, 0.42);
  color: #fff;
}

.pip-stage__name {
  font-size: 12.5px;
  font-weight: 600;
}

.pip-stage__tag {
  font-size: 10.5px;
  color: rgba(255, 255, 255, 0.78);
}

.system-bottom {
  display: flex;
  flex-wrap: wrap;
  align-items: flex-end;
  justify-content: space-between;
  gap: 16px 24px;
}

.system-list {
  flex: 1 1 320px;
  display: grid;
  gap: 8px;
}

.system-list li {
  display: flex;
  flex-wrap: wrap;
  gap: 4px 10px;
  font-size: 13.5px;
  line-height: 1.65;
  color: var(--text-soft);
}

.system-list b {
  flex: none;
  color: var(--text);
  font-weight: 600;
}

.pip-toggle {
  flex: none;
}

/* 宽卡片：导入 */
.wide-grid {
  display: grid;
  grid-template-columns: minmax(0, 1fr) minmax(0, 1fr);
  gap: clamp(24px, 4vw, 56px);
  align-items: center;
}

.import-list {
  margin-top: 20px;
  border-top: 1px solid var(--line);
}

.import-list li {
  display: flex;
  align-items: flex-start;
  gap: 14px;
  padding: 13px 0;
  border-bottom: 1px solid var(--line);
  font-size: 13.5px;
  line-height: 1.7;
  color: var(--text-soft);
}

.import-list__tag {
  flex: none;
  min-width: 54px;
  text-align: center;
  font-size: 11px;
  color: var(--amber);
  border: 1px solid rgba(255, 184, 0, 0.4);
  border-radius: 999px;
  padding: 2px 8px;
  margin-top: 1px;
}

.import-list b {
  display: block;
  color: var(--text);
  font-weight: 600;
  margin-bottom: 2px;
}

.import-list code {
  font-size: 12.5px;
  color: var(--amber);
}

.term {
  border: 1px solid var(--line);
  border-radius: 14px;
  background: var(--ink);
  overflow: hidden;
}

.term__bar {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 12px;
  padding: 11px 16px;
  border-bottom: 1px solid var(--line);
  font-size: 11.5px;
  color: var(--muted);
}

.term__status {
  display: inline-flex;
  align-items: center;
  gap: 6px;
  color: var(--amber);
  white-space: nowrap;
}

.term__status i {
  width: 6px;
  height: 6px;
  border-radius: 50%;
  background: var(--amber);
}

.term__body {
  margin: 0;
  padding: 18px 16px 20px;
  font-size: 12.5px;
  line-height: 1.95;
  color: var(--text-soft);
  overflow-x: auto;
}

.term__path {
  color: var(--amber);
}

.term__dim {
  color: var(--muted);
}

.term__cursor {
  color: var(--amber);
  animation: blink 1.1s steps(2, start) infinite;
}

@keyframes blink {
  to {
    opacity: 0;
  }
}

@media (max-width: 980px) {
  .bcell--library,
  .bcell--speed,
  .bcell--resume,
  .bcell--system {
    grid-column: span 12;
  }

  .wide-grid {
    grid-template-columns: minmax(0, 1fr);
  }
}

@media (max-width: 560px) {
  .sort-demo__chips button {
    font-size: 12px;
    padding: 6px 11px;
  }

  .pip-stage--on .pip-stage__screen {
    width: 58%;
  }

  .srow__prog {
    display: none;
  }
}
</style>
