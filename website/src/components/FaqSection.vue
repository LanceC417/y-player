<script setup>
import { ref } from 'vue';

const faqs = [
  {
    q: '导入后首页看不到文件？',
    a: '先确认文件在 Download/YPlayer 里，或已经通过首页「导入」加入片库；然后到 设置 → 导入 → 重新扫描索引。如果提示授权失效，重新导入那个文件夹即可。',
  },
  {
    q: '为什么 MOV / AVI 播放不了？',
    a: 'V1.0 只内置系统解码支持的格式（MP4 / M4V / MKV / TS / FLV）。MOV / AVI 需要自研解封装内核，计划在后续版本提供；当前会明确说明原因，并可点「用系统播放器打开」交给系统应用，不会黑屏。',
  },
  {
    q: '移除会删掉原文件吗？',
    a: '默认动作是「移出片库」，不会删除文件。只有默认目录里的条目，在弹窗中显式选择「删除文件」才会真正删盘；外部导入只会移出索引并撤销授权，原文件不动。误移除可在 设置 → 导入 → 已移除的条目 恢复。',
  },
  {
    q: '会上传我的视频或观看记录吗？',
    a: '不会。没有账号、没有统计上报、没有广告 SDK，默认不联网。播放进度、收藏与偏好只保存在本机；卸载应用会清空应用数据，但不会删除你的原始视频文件。',
  },
  {
    q: '为什么没有在线影视或资源站？',
    a: 'Y播放器是播放器，不是内容平台：不提供片源、不做盗版导航，也不运营服务端。你播放的是自己的文件，或你主动配置的 NAS / 私有云（SMB / WebDAV 在 V1.2 规划，DLNA 在 V2.0 规划）。',
  },
  {
    q: '为什么播放页没有「应用音量」滑杆？',
    a: '音量统一交给系统：用设备音量键或系统播控中心调节。HarmonyOS 不允许第三方应用直接修改系统媒体音量，与其放一个看着能调、实际不生效的滑杆，不如不做。',
  },
  {
    q: '支持字幕、投屏和电视吗？',
    a: '字幕（外挂 / 内嵌）、音轨切换与画面比例在 V1.1 规划；投播、DLNA 与更完整的电视端体验在 V2.0 规划。当前版本可以使用系统投屏，或把文件放到电视可访问的位置。',
  },
  {
    q: '支持哪些设备？',
    a: '目标是 HarmonyOS 7（API 26 及以上）的手机、平板与 2in1 设备。tv 端因原生组件与焦点导航限制暂未纳入；不做 Android / iOS 版本。',
  },
  {
    q: '收费吗？会有付费分层吗？',
    a: '内测与公测完全免费，不锁功能、不加广告。正式版计划 1–3 元一次买断（上线前公布），以自愿捐赠为主；不做订阅、不做「付费去广告」，也不设「高级版」。',
  },
];

const openIndex = ref(0);

function toggle(index) {
  openIndex.value = openIndex.value === index ? -1 : index;
}
</script>

<template>
  <section id="faq" class="section on-paper faq">
    <div class="container faq__grid">
      <div class="faq__aside" data-reveal>
        <p class="sec-head__note">问答 · 把话说在前面</p>
        <h2 class="faq__title serif">常被问到的<br />几件事。</h2>
        <p class="faq__lead">
          还有别的问题？反馈渠道以内测群与应用市场公告为准。反馈时请附设备型号、系统版本与现象，不要发送密码、私密视频或 NAS 公网地址。
        </p>
      </div>

      <div class="faq__list" data-reveal style="--reveal-delay: 80ms">
        <div v-for="(item, index) in faqs" :key="item.q" class="faq-item" :class="{ open: openIndex === index }">
          <h3 class="faq-item__h">
            <button
              type="button"
              class="faq-item__btn"
              :aria-expanded="openIndex === index"
              :aria-controls="`faq-panel-${index}`"
              @click="toggle(index)"
            >
              <span class="faq-item__q">{{ item.q }}</span>
              <span class="faq-item__icon" aria-hidden="true"></span>
            </button>
          </h3>
          <div :id="`faq-panel-${index}`" class="faq-item__panel" role="region">
            <div class="faq-item__inner">
              <p>{{ item.a }}</p>
            </div>
          </div>
        </div>
      </div>
    </div>
  </section>
</template>

<style scoped>
.faq {
  background: var(--paper);
  color: var(--ink);
}

.faq__grid {
  display: grid;
  grid-template-columns: minmax(0, 0.8fr) minmax(0, 1.2fr);
  gap: clamp(32px, 5vw, 80px);
  align-items: start;
}

.faq__aside {
  position: sticky;
  top: calc(var(--header-h) + 32px);
}

.faq__title {
  font-size: clamp(2.2rem, 4.6vw, 3.8rem);
  line-height: 1.08;
  color: var(--ink);
  margin: 18px 0 20px;
}

.faq__lead {
  max-width: 24em;
  font-size: 14.5px;
  line-height: 1.85;
  color: rgba(14, 15, 18, 0.68);
}

.faq__list {
  border-top: 1.5px solid var(--ink);
}

.faq-item {
  border-bottom: 1px solid var(--line-dark);
}

.faq-item__h {
  margin: 0;
}

.faq-item__btn {
  width: 100%;
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 20px;
  padding: 20px 0;
  text-align: left;
  color: var(--ink);
  transition: color 0.2s var(--ease);
}

.faq-item__q {
  font-size: clamp(1rem, 1.4vw, 1.15rem);
  font-weight: 600;
  line-height: 1.5;
}

.faq-item__icon {
  position: relative;
  flex: none;
  width: 28px;
  height: 28px;
  border: 1px solid var(--line-dark-strong);
  border-radius: 50%;
  transition:
    background-color 0.25s var(--ease),
    border-color 0.25s var(--ease);
}

.faq-item__icon::before,
.faq-item__icon::after {
  content: '';
  position: absolute;
  left: 50%;
  top: 50%;
  width: 10px;
  height: 1.5px;
  background: var(--ink);
  transform: translate(-50%, -50%);
  transition: transform 0.25s var(--ease);
}

.faq-item__icon::after {
  transform: translate(-50%, -50%) rotate(90deg);
}

.faq-item.open .faq-item__icon {
  background: var(--ink);
  border-color: var(--ink);
}

.faq-item.open .faq-item__icon::before {
  background: var(--amber);
}

.faq-item.open .faq-item__icon::after {
  background: var(--amber);
  transform: translate(-50%, -50%) rotate(0deg);
}

.faq-item__panel {
  display: grid;
  grid-template-rows: 0fr;
  transition: grid-template-rows 0.35s var(--ease);
}

.faq-item.open .faq-item__panel {
  grid-template-rows: 1fr;
}

.faq-item__inner {
  overflow: hidden;
}

.faq-item__inner p {
  max-width: 42em;
  padding: 0 44px 22px 0;
  font-size: 14.5px;
  line-height: 1.9;
  color: rgba(14, 15, 18, 0.74);
}

@media (max-width: 860px) {
  .faq__grid {
    grid-template-columns: minmax(0, 1fr);
    gap: 32px;
  }

  .faq__aside {
    position: static;
  }

  .faq__lead {
    max-width: 36em;
  }

  .faq-item__inner p {
    padding-right: 0;
  }
}
</style>
