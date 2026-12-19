<script setup>
import { ref, onMounted, onBeforeUnmount, watch } from 'vue';

const nav = [
  { id: 'preview', label: '界面预览' },
  { id: 'principles', label: '原则' },
  { id: 'features', label: '能力' },
  { id: 'formats', label: '格式' },
  { id: 'privacy', label: '隐私' },
  { id: 'roadmap', label: '版本路线' },
  { id: 'faq', label: '问答' },
];

const scrolled = ref(false);
const progress = ref(0);
const activeId = ref('');
const menuOpen = ref(false);
let sectionObserver = null;

function onScroll() {
  const y = window.scrollY;
  scrolled.value = y > 24;
  const max = document.documentElement.scrollHeight - window.innerHeight;
  progress.value = max > 0 ? Math.min(1, Math.max(0, y / max)) : 0;
}

function onKeydown(event) {
  if (event.key === 'Escape' && menuOpen.value) menuOpen.value = false;
}

watch(menuOpen, (open) => {
  document.body.classList.toggle('is-locked', open);
});

onMounted(() => {
  onScroll();
  window.addEventListener('scroll', onScroll, { passive: true });
  window.addEventListener('resize', onScroll);
  window.addEventListener('keydown', onKeydown);

  sectionObserver = new IntersectionObserver(
    (entries) => {
      entries.forEach((entry) => {
        if (entry.isIntersecting) activeId.value = entry.target.id;
      });
    },
    { rootMargin: '-42% 0px -52% 0px', threshold: 0 },
  );

  nav.forEach((item) => {
    const el = document.getElementById(item.id);
    if (el) sectionObserver.observe(el);
  });
});

onBeforeUnmount(() => {
  window.removeEventListener('scroll', onScroll);
  window.removeEventListener('resize', onScroll);
  window.removeEventListener('keydown', onKeydown);
  if (sectionObserver) sectionObserver.disconnect();
  document.body.classList.remove('is-locked');
});
</script>

<template>
  <header class="hdr" :class="{ 'is-scrolled': scrolled, 'is-open': menuOpen }">
    <div class="notice" role="note" aria-label="站点公告">
      <span class="notice__dot" aria-hidden="true"></span>
      <p>正在开发，当前网页展示的是交互演示，未正式发布。</p>
    </div>
    <div class="hdr__inner container">
      <a href="#top" class="brand" aria-label="Y播放器 首页" @click="menuOpen = false">
        <img class="brand__icon" src="/y-icon.svg" alt="" width="32" height="32" />
        <span class="brand__name">Y播放器</span>
        <span class="brand__en mono">YPlayer</span>
      </a>

      <nav class="hdr__nav" aria-label="页面导航">
        <a
          v-for="item in nav"
          :key="item.id"
          :href="`#${item.id}`"
          :class="{ active: activeId === item.id }"
          :aria-current="activeId === item.id ? 'location' : undefined"
        >
          {{ item.label }}
        </a>
      </nav>

      <div class="hdr__end">
        <a href="#preview" class="btn btn--amber btn--sm hdr__cta">体验界面</a>
        <button
          type="button"
          class="hdr__burger"
          :aria-expanded="menuOpen"
          aria-controls="mobile-menu"
          :aria-label="menuOpen ? '关闭菜单' : '打开菜单'"
          @click="menuOpen = !menuOpen"
        >
          <span></span>
          <span></span>
        </button>
      </div>
    </div>
    <div class="hdr__progress" :style="{ transform: `scaleX(${progress})` }"></div>
  </header>

  <Transition name="menu">
    <div v-if="menuOpen" id="mobile-menu" class="mmenu">
      <nav class="mmenu__nav container" aria-label="移动端导航">
        <a
          v-for="item in nav"
          :key="item.id"
          :href="`#${item.id}`"
          :class="{ active: activeId === item.id }"
          @click="menuOpen = false"
        >
          {{ item.label }}
        </a>
      </nav>
      <div class="mmenu__foot container">
        <a href="#preview" class="btn btn--amber" @click="menuOpen = false">试试网页演示</a>
        <p class="mono">HarmonyOS 7 · API 26+ / V1.0 可运行原型</p>
      </div>
    </div>
  </Transition>
</template>

<style scoped>
.hdr {
  position: fixed;
  top: 0;
  left: 0;
  right: 0;
  z-index: 100;
  border-bottom: 1px solid transparent;
  background: var(--ink);
  transition: border-color 0.25s var(--ease);
}

.hdr.is-scrolled {
  border-bottom-color: var(--line);
}

.notice {
  height: var(--notice-h);
  display: flex;
  align-items: center;
  justify-content: center;
  gap: 8px;
  padding: 0 12px;
  background: var(--amber);
  color: var(--ink);
  font-size: clamp(11px, 1.4vw, 12.5px);
  font-weight: 700;
  letter-spacing: 0.02em;
}

.notice p {
  margin: 0;
  white-space: nowrap;
}

.notice__dot {
  flex: none;
  width: 6px;
  height: 6px;
  border-radius: 50%;
  background: var(--ink);
  animation: notice-pulse 1.8s ease-in-out infinite;
}

@keyframes notice-pulse {
  0%,
  100% {
    opacity: 1;
  }
  50% {
    opacity: 0.25;
  }
}

@media (prefers-reduced-motion: reduce) {
  .notice__dot {
    animation: none;
  }
}

.hdr__inner {
  height: calc(var(--header-h) - var(--notice-h));
  display: flex;
  align-items: center;
  gap: 24px;
}

.brand {
  display: inline-flex;
  align-items: center;
  gap: 10px;
  flex: none;
}

.brand__icon {
  width: 32px;
  height: 32px;
  border-radius: 8px;
}

.brand__name {
  font-size: 16px;
  font-weight: 700;
  letter-spacing: 0.02em;
  color: var(--text);
}

.brand__en {
  font-size: 11px;
  color: var(--muted);
  letter-spacing: 0.04em;
  padding-top: 2px;
}

.hdr__nav {
  flex: 1;
  display: flex;
  justify-content: center;
  align-items: center;
  gap: clamp(16px, 2vw, 30px);
}

.hdr__nav a {
  position: relative;
  padding: 8px 2px;
  font-size: 13.5px;
  color: var(--text-soft);
  white-space: nowrap;
  transition: color 0.2s var(--ease);
}

.hdr__nav a::after {
  content: '';
  position: absolute;
  left: 0;
  right: 0;
  bottom: 0;
  height: 2px;
  background: var(--amber);
  transform: scaleX(0);
  transform-origin: left;
  transition: transform 0.25s var(--ease);
}

.hdr__nav a:hover {
  color: var(--text);
}

.hdr__nav a.active {
  color: var(--amber);
}

.hdr__nav a.active::after {
  transform: scaleX(1);
}

.hdr__end {
  display: flex;
  align-items: center;
  gap: 10px;
  flex: none;
}

.hdr__burger {
  display: none;
  width: 40px;
  height: 40px;
  border: 1px solid var(--line-strong);
  border-radius: 50%;
  flex-direction: column;
  align-items: center;
  justify-content: center;
  gap: 5px;
}

.hdr__burger span {
  display: block;
  width: 15px;
  height: 1.5px;
  background: var(--text);
  transition: transform 0.25s var(--ease);
}

.hdr.is-open .hdr__burger span:first-child {
  transform: translateY(3.25px) rotate(45deg);
}

.hdr.is-open .hdr__burger span:last-child {
  transform: translateY(-3.25px) rotate(-45deg);
}

.hdr__progress {
  position: absolute;
  left: 0;
  right: 0;
  bottom: -1px;
  height: 2px;
  background: var(--amber);
  transform-origin: left;
  transform: scaleX(0);
}

.mmenu {
  position: fixed;
  inset: 0;
  z-index: 90;
  padding-top: var(--header-h);
  background: var(--ink);
  display: flex;
  flex-direction: column;
  overflow-y: auto;
}

.mmenu__nav {
  display: flex;
  flex-direction: column;
  padding-top: 16px;
}

.mmenu__nav a {
  padding: 16px 0;
  border-bottom: 1px solid var(--line);
  font-family: var(--font-display);
  font-weight: 900;
  font-size: clamp(1.7rem, 7vw, 2.4rem);
  line-height: 1.2;
  color: var(--text);
}

.mmenu__nav a.active {
  color: var(--amber);
}

.mmenu__foot {
  margin-top: auto;
  padding-top: 28px;
  padding-bottom: 32px;
  display: flex;
  flex-direction: column;
  align-items: flex-start;
  gap: 14px;
}

.mmenu__foot p {
  font-size: 11.5px;
  color: var(--muted);
}

.menu-enter-active,
.menu-leave-active {
  transition:
    opacity 0.25s var(--ease),
    transform 0.25s var(--ease);
}

.menu-enter-from,
.menu-leave-to {
  opacity: 0;
  transform: translateY(-8px);
}

@media (max-width: 1000px) {
  .hdr__nav {
    display: none;
  }

  .hdr__end {
    margin-left: auto;
  }

  .hdr__burger {
    display: inline-flex;
  }
}

@media (max-width: 420px) {
  .hdr__cta {
    display: none;
  }

  .brand__en {
    display: none;
  }
}
</style>
