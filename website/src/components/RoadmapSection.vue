<script setup>
import { ref, computed } from 'vue';

const versions = [
  {
    id: 'v10', code: 'V1.0', stage: '可运行原型', state: '当前基线', tone: 'current',
    price: '验证方向 · 非发布版',
    title: '可运行原型：本地播放闭环',
    desc: '外壳、片库、播放与设置已经成型，用来验证方向。它是一个能跑通核心路径的原型，不是可发布版本。',
    features: [
      { label: '默认目录 Download/YPlayer 零点击递归扫描', status: 'done' },
      { label: 'MP4 / M4V / MKV / TS / FLV 系统硬解播放', status: 'done' },
      { label: '片库：列表 / 宫格、三档排序、当前目录搜索、多选', status: 'done' },
      { label: '进度记忆、最近播放、收藏、选集连播', status: 'done' },
      { label: '四档倍速、长按 2× 与下滑锁定', status: 'done' },
      { label: '画中画（设备支持时）与 AVSession 播控', status: 'done' },
      { label: '默认移出片库 + 已移除条目手动恢复', status: 'done' },
      { label: '图库导入、ZIP 导入、闪控窗、平行视界、碰一碰', status: 'later' },
    ],
  },
  {
    id: 'v11', code: 'V1.1', stage: '内测', state: '准备中', tone: 'soon',
    price: '免费 · 小范围内测',
    title: '内测：把「播放器」做完整',
    desc: '先清零审核 P0，再补手势、字幕、音轨、画面比例、更多倍速、继续观看——本地播放的核心，不依赖网络。',
    features: [
      { label: '审核 P0 清零与数据安全修复', status: 'done' },
      { label: 'Prefs 持久化与高频状态 2s 合并落盘', status: 'done' },
      { label: '分区手势、双击跳转、捏合缩放', status: 'partial' },
      { label: '字幕：外挂 / 内嵌、编码识别、偏移与样式', status: 'plan' },
      { label: '音轨与字幕轨切换、画面比例', status: 'plan' },
      { label: '0.25×–4× 更多倍速与每片记忆', status: 'partial' },
      { label: '继续观看货架、循环 / 随机队列', status: 'plan' },
    ],
  },
  {
    id: 'v12', code: 'V1.2', stage: '公测', state: '规划中', tone: 'plan',
    price: '免费 · AppGallery 公测',
    title: '公测：把「片库 + 私有网络」做通',
    desc: '单独一个版本验证 SMB / WebDAV 与本地 Range 代理，同时补上 RDB、文件管理、搜索筛选、继续观看与多端适配。必须先通过技术 Spike。',
    features: [
      { label: 'SMB / WebDAV：添加、浏览与播放', status: 'plan' },
      { label: '本地 HTTP Range 代理', status: 'plan' },
      { label: '网络源凭据安全存储（只读）', status: 'plan' },
      { label: 'RDB 迁移：片库 / 网络源 / 播放状态 / 播放列表', status: 'plan' },
      { label: '文件管理、全局搜索与筛选', status: 'plan' },
      { label: '多端适配与 TV / 2in1 焦点导航', status: 'plan' },
    ],
  },
  {
    id: 'v20', code: 'V2.0', stage: '正式版', state: '规划中', tone: 'plan',
    price: '1–3 元买断 + 自愿捐赠',
    title: '正式版：完整、克制、可付费',
    desc: '交付 DLNA、投播与接续闭环、自研 MOV / AVI demuxer、可访问性与国际化，以及稳定性与商店合规收尾。无订阅、无广告、不搞功能分层。',
    features: [
      { label: 'DLNA / UPnP 发现与播放', status: 'plan' },
      { label: '投播 / AVCast 与智慧屏', status: 'plan' },
      { label: '应用接续完整体验（手机 ↔ 平板 / 2in1）', status: 'partial' },
      { label: 'MOV / AVI 自研 demuxer + 系统硬解', status: 'plan' },
      { label: '可访问性与国际化（中 / 英）', status: 'plan' },
      { label: '稳定性、商店合规与付费下载配置', status: 'plan' },
    ],
  },
];

const statusText = {
  done: '已完成',
  partial: '部分完成',
  plan: '规划中',
  later: '未纳入',
};

const activeId = ref('v10');
const active = computed(() => versions.find((v) => v.id === activeId.value) || versions[0]);
</script>

<template>
  <section id="roadmap" class="section roadmap">
    <div class="container">
      <div class="sec-head" data-reveal>
        <p class="sec-head__note">版本路线 · 以实际发布与进度文档为准</p>
        <h2 class="sec-head__title">一步一步，<br />把播放器做完整。</h2>
        <p class="sec-head__lead">
          从可运行原型到正式版，每个版本只解决一类问题：先做稳本地播放，再做通私有网络，最后打磨多端与发布。
        </p>
      </div>

      <div class="rm">
        <div class="rm__tabs" role="tablist" aria-label="版本选择" data-reveal>
          <button
            v-for="version in versions"
            :key="version.id"
            type="button"
            role="tab"
            :aria-selected="activeId === version.id"
            :class="{ on: activeId === version.id }"
            @click="activeId = version.id"
          >
            <span class="rm-tab__code mono">{{ version.code }}</span>
            <span class="rm-tab__stage">{{ version.stage }}</span>
            <span class="rm-tab__state">{{ version.state }}</span>
          </button>
        </div>

        <div class="rm__panel" role="tabpanel" data-reveal style="--reveal-delay: 90ms">
          <Transition name="rm" mode="out-in">
            <div :key="active.id" class="rm-panel">
              <div class="rm-panel__head">
                <div>
                  <p class="rm-panel__code mono">{{ active.code }} / {{ active.stage }}</p>
                  <h3 class="rm-panel__title serif">{{ active.title }}</h3>
                </div>
                <span class="rm-panel__price mono">{{ active.price }}</span>
              </div>

              <p class="rm-panel__desc">{{ active.desc }}</p>

              <ul class="rm-list">
                <li v-for="feature in active.features" :key="feature.label" :class="`is-${feature.status}`">
                  <span class="rm-list__mark" aria-hidden="true"></span>
                  <span class="rm-list__label">{{ feature.label }}</span>
                  <span class="rm-list__status mono">{{ statusText[feature.status] }}</span>
                </li>
              </ul>
            </div>
          </Transition>
        </div>
      </div>

      <div class="pricing" data-reveal>
        <div class="price">
          <span class="price__label mono">内测 · 公测</span>
          <p class="price__big serif">完全免费</p>
          <p class="price__desc">不锁功能、不加广告，从小范围内测到 AppGallery 公测逐步放开。</p>
        </div>
        <div class="price">
          <span class="price__label mono">正式版</span>
          <p class="price__big serif">1–3 元买断</p>
          <p class="price__desc">上线前公布价格；无订阅、无广告、不设「高级版」功能分层。</p>
        </div>
        <div class="price">
          <span class="price__label mono">捐赠</span>
          <p class="price__big serif">完全自愿</p>
          <p class="price__desc">捐赠是主要支持方式，不影响任何功能，也不强制。</p>
        </div>
      </div>

      <p class="rm-note" data-reveal>
        以上为路线规划摘要，进度随开发与真机验证更新；尚未发布的能力不构成交付承诺。
      </p>
    </div>
  </section>
</template>

<style scoped>
.roadmap {
  background: var(--ink);
  border-top: 1px solid var(--line);
}

.rm {
  display: grid;
  grid-template-columns: minmax(220px, 0.34fr) minmax(0, 0.66fr);
  gap: clamp(24px, 4vw, 56px);
  align-items: start;
}

.rm__tabs {
  display: flex;
  flex-direction: column;
  border-top: 1px solid var(--line);
}

.rm__tabs button {
  display: flex;
  align-items: center;
  gap: 14px;
  width: 100%;
  padding: 18px 16px;
  border-bottom: 1px solid var(--line);
  text-align: left;
  color: var(--text-soft);
  transition:
    background-color 0.2s var(--ease),
    color 0.2s var(--ease),
    padding-left 0.25s var(--ease);
}

.rm__tabs button:hover {
  color: var(--text);
  padding-left: 21px;
}

.rm-tab__code {
  flex: none;
  font-size: 13px;
  font-weight: 700;
  color: var(--amber);
}

.rm-tab__stage {
  flex: 1;
  font-family: var(--font-display);
  font-weight: 900;
  font-size: 1.15rem;
  line-height: 1.3;
  white-space: nowrap;
}

.rm-tab__state {
  flex: none;
  font-size: 11px;
  color: var(--muted);
  border: 1px solid var(--line-strong);
  border-radius: 99px;
  padding: 2px 9px;
  white-space: nowrap;
}

.rm__tabs button.on {
  background: var(--amber);
  color: var(--ink);
  padding-left: 21px;
}

.rm__tabs button.on .rm-tab__code,
.rm__tabs button.on .rm-tab__state {
  color: var(--ink);
}

.rm__tabs button.on .rm-tab__state {
  border-color: rgba(14, 15, 18, 0.5);
}

.rm__panel {
  min-width: 0;
}

.rm-panel {
  border: 1px solid var(--line);
  border-radius: 20px;
  background: var(--ink-2);
  padding: clamp(24px, 3.4vw, 44px);
  min-height: 470px;
  display: flex;
  flex-direction: column;
}

.rm-panel__head {
  display: flex;
  flex-wrap: wrap;
  align-items: flex-start;
  justify-content: space-between;
  gap: 12px 24px;
  margin-bottom: 16px;
}

.rm-panel__code {
  font-size: 11.5px;
  color: var(--amber);
  letter-spacing: 0.04em;
  margin-bottom: 10px;
}

.rm-panel__title {
  font-size: clamp(1.5rem, 2.6vw, 2.1rem);
  line-height: 1.2;
  color: var(--text);
}

.rm-panel__price {
  flex: none;
  font-size: 11.5px;
  color: var(--text-soft);
  border: 1px solid var(--line-strong);
  border-radius: 99px;
  padding: 5px 12px;
  white-space: nowrap;
  margin-top: 4px;
}

.rm-panel__desc {
  font-size: 14.5px;
  line-height: 1.85;
  color: var(--text-soft);
  max-width: 44em;
  margin-bottom: 22px;
}

.rm-list {
  margin-top: auto;
  border-top: 1px solid var(--line);
}

.rm-list li {
  display: grid;
  grid-template-columns: 14px minmax(0, 1fr) auto;
  align-items: center;
  gap: 12px;
  padding: 12px 0;
  border-bottom: 1px solid var(--line);
}

.rm-list li:last-child {
  border-bottom: none;
  padding-bottom: 0;
}

.rm-list__mark {
  width: 9px;
  height: 9px;
  border: 1.5px solid var(--line-strong);
  flex: none;
}

.rm-list li.is-done .rm-list__mark {
  background: var(--amber);
  border-color: var(--amber);
}

.rm-list li.is-partial .rm-list__mark {
  border-color: var(--amber);
  position: relative;
}

.rm-list li.is-partial .rm-list__mark::after {
  content: '';
  position: absolute;
  inset: 2px;
  background: var(--amber);
}

.rm-list__label {
  font-size: 14px;
  line-height: 1.6;
  color: var(--text-soft);
}

.rm-list li.is-done .rm-list__label {
  color: var(--text);
}

.rm-list li.is-later .rm-list__label {
  color: var(--muted);
}

.rm-list__status {
  font-size: 11px;
  color: var(--muted);
  white-space: nowrap;
}

.rm-list li.is-done .rm-list__status,
.rm-list li.is-partial .rm-list__status {
  color: var(--amber);
}

.rm-enter-active,
.rm-leave-active {
  transition:
    opacity 0.2s var(--ease),
    transform 0.2s var(--ease);
}

.rm-enter-from,
.rm-leave-to {
  opacity: 0;
  transform: translateY(8px);
}

/* 收费说明 */
.pricing {
  display: grid;
  grid-template-columns: repeat(3, minmax(0, 1fr));
  gap: clamp(20px, 3vw, 40px);
  margin-top: clamp(40px, 5vw, 64px);
}

.price {
  padding-top: 18px;
  border-top: 1px solid var(--line-strong);
}

.price__label {
  font-size: 11.5px;
  color: var(--muted);
}

.price__big {
  font-size: clamp(1.4rem, 2.2vw, 1.8rem);
  line-height: 1.3;
  color: var(--text);
  margin: 8px 0 8px;
}

.price__desc {
  font-size: 13.5px;
  line-height: 1.8;
  color: var(--text-soft);
}

.rm-note {
  margin-top: 26px;
  font-size: 12.5px;
  line-height: 1.8;
  color: var(--muted);
}

@media (max-width: 860px) {
  .rm {
    grid-template-columns: minmax(0, 1fr);
  }

  .rm__tabs {
    flex-direction: row;
    gap: 8px;
    border-top: none;
    overflow-x: auto;
    padding-bottom: 4px;
    scrollbar-width: none;
  }

  .rm__tabs::-webkit-scrollbar {
    display: none;
  }

  .rm__tabs button {
    flex: none;
    flex-direction: column;
    align-items: flex-start;
    gap: 2px;
    width: auto;
    padding: 11px 16px;
    border: 1px solid var(--line);
    border-radius: 12px;
  }

  .rm__tabs button:hover {
    padding-left: 16px;
  }

  .rm__tabs button.on {
    padding-left: 16px;
  }

  .rm-tab__stage {
    flex: none;
    font-size: 1rem;
  }

  .rm-tab__state {
    display: none;
  }

  .rm-panel {
    min-height: 0;
  }

  .pricing {
    grid-template-columns: minmax(0, 1fr);
    gap: 22px;
  }
}

@media (max-width: 480px) {
  .rm-list li {
    grid-template-columns: 14px minmax(0, 1fr);
    row-gap: 3px;
  }

  .rm-list__status {
    grid-column: 2;
  }
}
</style>
