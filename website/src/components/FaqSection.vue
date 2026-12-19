<script setup>
import { ref } from 'vue';

const faqs = [
  {
    q: '导入后首页看不到文件？',
    a: '先在设置里核对片库的实际目录，也可以在首页点「导入」直接选视频或文件夹。仍没出现时，在设置重新扫描；如果授权失效，请重新选择文件夹。',
  },
  {
    q: '为什么 MOV / AVI 播放不了？',
    a: '当前不支持 MOV 和 AVI。打不开时可点「用系统播放器打开」试试。MP4、MKV 等格式也要看具体编码是否受设备支持。',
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
    q: '能看在线视频或 NAS 里的视频吗？',
    a: '当前只播放你设备上的视频，不提供在线视频、影视片源或网络播放服务。NAS 等私有网络位置还在规划中，未开放。',
  },
  {
    q: '为什么播放页没有「应用音量」滑杆？',
    a: '请用设备音量键或系统播控中心调节。Y播放器不另设应用音量滑杆。',
  },
  {
    q: '支持字幕、投屏和电视吗？',
    a: '外挂或内嵌字幕、切换音轨和画面比例都还在规划。投播、DLNA 和电视端当前也未开放。',
  },
  {
    q: '支持哪些设备？',
    a: '目标设备是鸿蒙 7 的手机、平板和二合一电脑。暂不支持电视、Android 或 iOS；具体兼容情况以正式版本为准。',
  },
  {
    q: '收费吗？会有付费分层吗？',
    a: '当前尚未正式发布。计划免费提供内测与公测，正式版价格以发布公告为准，不在这里预售或承诺定价。',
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
          反馈时，写明设备型号、系统版本、文件后缀及遇到的现象即可。不要发送私密视频、密码或 NAS 公网地址。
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
