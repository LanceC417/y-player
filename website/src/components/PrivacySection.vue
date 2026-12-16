<script setup>
const notCollected = [
  '账号、手机号与通讯录',
  '设备标识与位置信息',
  '观看记录上传与云端同步',
  '广告、追踪与统计上报 SDK',
  '你的视频文件与文件名',
];

const localOnly = [
  '播放进度、收藏与最近播放',
  '排序、主题与默认倍速偏好',
  '你主动导入的文件访问授权',
  '删除「移出片库」条目与恢复记录',
];

const networkRules = [
  { k: 'V1.0', v: '不声明网络权限，不发起任何网络请求。' },
  { k: 'V1.2 / V2.0', v: '只有你主动添加 SMB / WebDAV / DLNA 网络位置后，才连接你自己配置的地址。' },
  { k: '始终', v: '不访问官方服务器、不上传文件、不做遥测；网络位置规划为默认只读。' },
];
</script>

<template>
  <section id="privacy" class="section privacy">
    <div class="container">
      <div class="sec-head privacy__head" data-reveal>
        <p class="sec-head__note">隐私与数据 · 不是设置项，是默认值</p>
        <h2 class="sec-head__title">默认，<br />不联网。</h2>
        <p class="sec-head__lead">
          没有账号体系，没有统计上报，没有广告 SDK。所有播放记录、收藏和偏好只留在本机；
          首次启动先读隐私说明，同意之前不扫描、不创建目录、不处理分享。
        </p>
      </div>

      <div class="priv-grid">
        <div class="priv-col" data-reveal>
          <p class="priv-col__label mono">不收集</p>
          <h3 class="priv-col__title serif">没有的东西，<br />不会偷偷长出来。</h3>
          <ul class="priv-list priv-list--cross">
            <li v-for="item in notCollected" :key="item">
              <span class="priv-mark" aria-hidden="true"></span>{{ item }}
            </li>
          </ul>
        </div>

        <div class="priv-col" data-reveal style="--reveal-delay: 80ms">
          <p class="priv-col__label mono">只存本机</p>
          <h3 class="priv-col__title serif">你的观看记录，<br />不用上云。</h3>
          <ul class="priv-list">
            <li v-for="item in localOnly" :key="item">
              <span class="priv-mark priv-mark--plus" aria-hidden="true"></span>{{ item }}
            </li>
          </ul>
          <p class="priv-col__note">
            卸载应用会清空应用数据，但不会删除你的原始视频文件。
          </p>
        </div>

        <div class="priv-col" data-reveal style="--reveal-delay: 160ms">
          <p class="priv-col__label mono">联网规则</p>
          <h3 class="priv-col__title serif">联网，<br />必须由你主动开启。</h3>
          <dl class="priv-rules">
            <div v-for="rule in networkRules" :key="rule.k">
              <dt class="mono">{{ rule.k }}</dt>
              <dd>{{ rule.v }}</dd>
            </div>
          </dl>
        </div>
      </div>

      <div class="priv-bar" data-reveal>
        <p><b>权限说明</b>V1.0 仅申请文件持久授权与可选的应用接续权限；网络、画中画等权限在对应能力启用时才出现。</p>
      </div>
    </div>
  </section>
</template>

<style scoped>
.privacy {
  background: var(--amber);
  color: var(--ink);
}

.privacy__head .sec-head__note {
  color: rgba(14, 15, 18, 0.72);
}

.privacy__head .sec-head__note::before {
  background: var(--ink);
}

.privacy__head .sec-head__lead {
  color: rgba(14, 15, 18, 0.82);
}

.privacy__head .sec-head__title {
  font-size: clamp(2.8rem, 7vw, 5.8rem);
}

.priv-grid {
  display: grid;
  grid-template-columns: repeat(3, minmax(0, 1fr));
  gap: clamp(24px, 4vw, 56px);
  border-top: 2px solid var(--ink);
  padding-top: clamp(24px, 3vw, 36px);
}

.priv-col {
  min-width: 0;
}

.priv-col__label {
  font-size: 11.5px;
  color: rgba(14, 15, 18, 0.68);
  margin-bottom: 14px;
}

.priv-col__title {
  font-size: clamp(1.3rem, 2.1vw, 1.7rem);
  line-height: 1.3;
  margin-bottom: 18px;
}

.priv-list {
  display: grid;
  gap: 0;
}

.priv-list li {
  display: flex;
  align-items: flex-start;
  gap: 11px;
  padding: 10px 0;
  border-bottom: 1px solid rgba(14, 15, 18, 0.2);
  font-size: 14px;
  line-height: 1.65;
  color: rgba(14, 15, 18, 0.86);
}

.priv-mark {
  position: relative;
  flex: none;
  width: 16px;
  height: 16px;
  margin-top: 4px;
  border: 1.5px solid var(--ink);
  border-radius: 50%;
}

.priv-mark::before,
.priv-mark::after {
  content: '';
  position: absolute;
  left: 50%;
  top: 50%;
  width: 8px;
  height: 1.5px;
  background: var(--ink);
  transform: translate(-50%, -50%) rotate(45deg);
}

.priv-mark::after {
  transform: translate(-50%, -50%) rotate(-45deg);
}

.priv-mark--plus::before {
  transform: translate(-50%, -50%);
}

.priv-mark--plus::after {
  transform: translate(-50%, -50%) rotate(90deg);
}

.priv-col__note {
  margin-top: 14px;
  font-size: 12.5px;
  line-height: 1.7;
  color: rgba(14, 15, 18, 0.68);
}

.priv-rules div {
  padding: 11px 0;
  border-bottom: 1px solid rgba(14, 15, 18, 0.2);
}

.priv-rules dt {
  font-size: 11.5px;
  font-weight: 700;
  color: var(--ink);
  margin-bottom: 3px;
}

.priv-rules dd {
  font-size: 14px;
  line-height: 1.7;
  color: rgba(14, 15, 18, 0.84);
}

.priv-bar {
  margin-top: clamp(28px, 4vw, 44px);
  padding-top: 18px;
  border-top: 1px solid rgba(14, 15, 18, 0.34);
}

.priv-bar p {
  max-width: 62em;
  font-size: 13px;
  line-height: 1.8;
  color: rgba(14, 15, 18, 0.78);
}

.priv-bar b {
  color: var(--ink);
  margin-right: 10px;
}

@media (max-width: 899px) {
  .priv-grid {
    grid-template-columns: minmax(0, 1fr);
    gap: 34px;
  }
}
</style>
