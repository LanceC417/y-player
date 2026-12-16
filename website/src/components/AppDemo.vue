<script setup>
import { ref, reactive, computed, onMounted, onBeforeUnmount } from 'vue';
import SceneArt from './SceneArt.vue';

const items = reactive([
  { id: 'f-movie', kind: 'folder', name: '电影', parent: null, modified: 300 },
  { id: 'f-series', kind: 'folder', name: '剧集', parent: null, modified: 290 },
  {
    id: 'v-sunset', kind: 'video', name: '海边日落.mp4', parent: null, duration: 204, size: '86.4 MB',
    modified: 280, origin: 'work', scene: 'sunset', supported: true,
  },
  {
    id: 'v-oldcam', kind: 'video', name: '旧相机片段.mov', parent: null, duration: 137, size: '214 MB',
    modified: 270, origin: 'work', scene: 'sunset', supported: false,
    reason: 'V1.0 暂未内置对应的解封装内核',
  },
  {
    id: 'v-timelapse', kind: 'video', name: '山间延时.ts', parent: null, duration: 58, size: '48.1 MB',
    modified: 260, origin: 'work', scene: 'mountain', supported: true,
  },
  {
    id: 'v-boat', kind: 'video', name: '夜航船.mkv', parent: 'f-movie', duration: 728, size: '1.24 GB',
    modified: 250, origin: 'work', scene: 'night', supported: true,
  },
  {
    id: 'v-rain', kind: 'video', name: '雨夜来电.flv', parent: 'f-movie', duration: 271, size: '96.2 MB',
    modified: 240, origin: 'work', scene: 'camp', supported: true,
  },
  {
    id: 'v-ep1', kind: 'video', name: '第1集 启程.mp4', parent: 'f-series', duration: 252, size: '412 MB',
    modified: 230, origin: 'work', scene: 'camp', supported: true,
  },
  {
    id: 'v-ep2', kind: 'video', name: '第2集 夜宿.mkv', parent: 'f-series', duration: 318, size: '688 MB',
    modified: 220, origin: 'work', scene: 'night', supported: true,
  },
  {
    id: 'v-ep10', kind: 'video', name: '第10集 归途.mp4', parent: 'f-series', duration: 204, size: '398 MB',
    modified: 210, origin: 'work', scene: 'mountain', supported: true,
  },
]);

const prefs = reactive({
  theme: 'dark',
  longPress: true,
  defaultSpeed: '1',
  autoplay: true,
  resume: true,
});

const view = ref('home');
const prevView = ref('home');
const folderId = ref(null);
const layout = ref('list');
const sortMode = ref('name_asc');
const sortMenuOpen = ref(false);
const importSheetOpen = ref(false);
const imported = ref(false);

const favoriteIds = ref([]);
const recentIds = ref([]);
const progressMap = reactive({});

const currentId = ref(null);
const playQueue = ref([]);
const isPlaying = ref(false);
const position = ref(0);
const playbackSpeed = ref(1);
const controlsVisible = ref(true);
const episodePanelOpen = ref(false);
const speedMenuOpen = ref(false);
const longPressActive = ref(false);
const toastText = ref('');

const systemDark = ref(true);
let mql = null;
let toastTimer = null;
let hideTimer = null;
let pressTimer = null;
let longPressFired = false;
let tickTimer = null;

const speeds = [0.5, 1, 1.5, 2];
const tabs = [
  { id: 'home', label: '首页' },
  { id: 'favorites', label: '收藏' },
  { id: 'recent', label: '最近' },
  { id: 'settings', label: '设置' },
];
const sortOptions = [
  { id: 'name_asc', label: '名称（自然）↑' },
  { id: 'name_desc', label: '名称（自然）↓' },
  { id: 'type', label: '类型（文件夹优先）' },
  { id: 'time', label: '修改时间（新 → 旧）' },
];

const collator = new Intl.Collator('zh-Hans-CN', { numeric: true, sensitivity: 'base' });

const effectiveTheme = computed(() => {
  if (prefs.theme === 'system') return systemDark.value ? 'dark' : 'light';
  return prefs.theme;
});

const activeTab = computed(() => (view.value === 'player' ? '' : view.value));

const currentFolder = computed(() => items.find((i) => i.id === folderId.value) || null);

const currentItem = computed(() => items.find((i) => i.id === currentId.value) || null);


function compareItems(a, b) {
  if (a.kind !== b.kind) return a.kind === 'folder' ? -1 : 1;
  if (a.kind === 'folder') return collator.compare(a.name, b.name);
  if (sortMode.value === 'name_desc') return collator.compare(b.name, a.name);
  if (sortMode.value === 'type') {
    const ea = a.name.split('.').pop();
    const eb = b.name.split('.').pop();
    return String(ea).localeCompare(String(eb)) || collator.compare(a.name, b.name);
  }
  if (sortMode.value === 'time') return b.modified - a.modified || collator.compare(a.name, b.name);
  return collator.compare(a.name, b.name);
}

const displayList = computed(() => {
  if (view.value === 'home') {
    return items.filter((i) => i.parent === folderId.value).slice().sort(compareItems);
  }
  if (view.value === 'favorites') {
    return items
      .filter((i) => i.kind === 'video' && favoriteIds.value.includes(i.id))
      .slice()
      .sort((a, b) => collator.compare(a.name, b.name));
  }
  if (view.value === 'recent') {
    return recentIds.value.map((id) => items.find((i) => i.id === id)).filter(Boolean);
  }
  return [];
});

const currentIndex = computed(() => playQueue.value.findIndex((i) => i.id === currentId.value));
const prevItem = computed(() => (currentIndex.value > 0 ? playQueue.value[currentIndex.value - 1] : null));
const nextItem = computed(() =>
  currentIndex.value >= 0 && currentIndex.value < playQueue.value.length - 1
    ? playQueue.value[currentIndex.value + 1]
    : null,
);

const sortLabel = computed(() => {
  const map = { name_asc: '名称 ↑', name_desc: '名称 ↓', type: '类型', time: '时间' };
  return map[sortMode.value];
});

const homeCrumb = computed(() => {
  if (currentFolder.value) return `Download / YPlayer / ${currentFolder.value.name}`;
  return 'Download / YPlayer';
});

const displayedToast = computed(() => {
  if (longPressActive.value) return '2.0× 快进中';
  return toastText.value;
});

function formatTime(total) {
  const sec = Math.max(0, Math.floor(total));
  const m = Math.floor(sec / 60);
  const s = sec % 60;
  return `${String(m).padStart(2, '0')}:${String(s).padStart(2, '0')}`;
}

function extOf(item) {
  return (item.name.split('.').pop() || '').toUpperCase();
}

function folderCount(id) {
  return items.filter((i) => i.parent === id).length;
}

function rowSub(item) {
  if (item.kind === 'folder') return `${folderCount(item.id)} 项`;
  if (!item.supported) return 'V1.0 暂不支持 · 可交系统播放器';
  const progress = progressMap[item.id] || 0;
  if (progress >= 1 && progress < item.duration * 0.98) {
    return `已看 ${Math.floor((progress / item.duration) * 100)}%`;
  }
  return `${extOf(item)} · ${item.size}`;
}

function rowMeta(item) {
  if (item.kind === 'folder') return '›';
  if (!item.supported) return '—';
  return formatTime(item.duration);
}

function progressPercent(item) {
  if (item.kind !== 'video') return 0;
  const p = progressMap[item.id] || 0;
  if (p <= 0) return 0;
  return Math.min(100, Math.round((p / item.duration) * 100));
}

function showToast(text, ms = 1600) {
  toastText.value = text;
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => {
    if (toastText.value === text) toastText.value = '';
  }, ms);
}

function clearHideTimer() {
  clearTimeout(hideTimer);
}

function scheduleHide() {
  clearHideTimer();
  if (view.value !== 'player' || !isPlaying.value) return;
  hideTimer = setTimeout(() => {
    if (episodePanelOpen.value || speedMenuOpen.value) {
      scheduleHide();
      return;
    }
    controlsVisible.value = false;
  }, 5000);
}

function closeOverlays() {
  sortMenuOpen.value = false;
  episodePanelOpen.value = false;
  speedMenuOpen.value = false;
}

function goView(next) {
  closeOverlays();
  isPlaying.value = false;
  clearHideTimer();
  if (next === 'home') folderId.value = null;
  view.value = next;
}

function enterFolder(folder) {
  folderId.value = folder.id;
  sortMenuOpen.value = false;
  const scroller = document.querySelector(`.demo-frame [data-scroll="home"]`);
  if (scroller) scroller.scrollTop = 0;
}

function saveProgress() {
  const item = currentItem.value;
  if (!item || item.kind !== 'video' || !item.supported) return;
  progressMap[item.id] = Math.min(position.value, item.duration);
}

function buildQueue(item) {
  const context = displayList.value.filter((i) => i.kind === 'video' && i.supported);
  if (context.some((i) => i.id === item.id)) return context;
  return [item];
}

function openVideo(item, options = {}) {
  if (!item || item.kind !== 'video') return;
  if (!item.supported) {
    if (view.value !== 'player') prevView.value = view.value;
    currentId.value = item.id;
    playQueue.value = [];
    isPlaying.value = false;
    controlsVisible.value = true;
    view.value = 'player';
    clearHideTimer();
    return;
  }
  if (view.value !== 'player') {
    prevView.value = view.value;
    playQueue.value = buildQueue(item);
  } else if (!options.keepQueue) {
    playQueue.value = buildQueue(item);
  }
  currentId.value = item.id;
  const saved = prefs.resume ? progressMap[item.id] || 0 : 0;
  position.value = saved >= item.duration * 0.98 ? 0 : saved;
  playbackSpeed.value = Number(prefs.defaultSpeed);
  view.value = 'player';
  isPlaying.value = true;
  controlsVisible.value = true;
  episodePanelOpen.value = false;
  speedMenuOpen.value = false;
  recentIds.value = [item.id, ...recentIds.value.filter((id) => id !== item.id)].slice(0, 8);
  scheduleHide();
}

function openItem(item) {
  if (item.kind === 'folder') {
    enterFolder(item);
    return;
  }
  openVideo(item);
}

function backFromPlayer() {
  saveProgress();
  isPlaying.value = false;
  longPressActive.value = false;
  clearTimeout(pressTimer);
  clearHideTimer();
  episodePanelOpen.value = false;
  speedMenuOpen.value = false;
  controlsVisible.value = true;
  view.value = prevView.value || 'home';
}

function togglePlay() {
  const item = currentItem.value;
  if (!item || !item.supported) return;
  isPlaying.value = !isPlaying.value;
  controlsVisible.value = true;
  if (isPlaying.value) scheduleHide();
  else clearHideTimer();
}

function handleEnded() {
  const item = currentItem.value;
  if (item) progressMap[item.id] = item.duration;
  if (prefs.autoplay && nextItem.value) {
    openVideo(nextItem.value, { keepQueue: true });
    showToast('已自动连播下一集');
  } else {
    isPlaying.value = false;
    controlsVisible.value = true;
    clearHideTimer();
    showToast('已播放完毕');
  }
}

function onSeek(event) {
  position.value = Number(event.target.value);
  if (currentItem.value) progressMap[currentItem.value.id] = position.value;
  controlsVisible.value = true;
  scheduleHide();
}

function setSpeed(value) {
  playbackSpeed.value = value;
  speedMenuOpen.value = false;
  showToast(`倍速 ${value}×`);
  controlsVisible.value = true;
  scheduleHide();
}

function toggleFavorite() {
  const item = currentItem.value;
  if (!item) return;
  const idx = favoriteIds.value.indexOf(item.id);
  if (idx >= 0) {
    favoriteIds.value = favoriteIds.value.filter((id) => id !== item.id);
    showToast('已取消收藏');
  } else {
    favoriteIds.value = [...favoriteIds.value, item.id];
    showToast('已收藏 · 仅保存在本机');
  }
}

function toggleEpisodePanel() {
  episodePanelOpen.value = !episodePanelOpen.value;
  speedMenuOpen.value = false;
  controlsVisible.value = true;
  scheduleHide();
}

function toggleSpeedMenu() {
  speedMenuOpen.value = !speedMenuOpen.value;
  episodePanelOpen.value = false;
  controlsVisible.value = true;
  scheduleHide();
}

function onSurfaceDown(event) {
  if (event.pointerType === 'mouse' && event.button !== 0) return;
  longPressFired = false;
  clearTimeout(pressTimer);
  try {
    event.currentTarget.setPointerCapture(event.pointerId);
  } catch (err) {
    /* 忽略不支持指针捕获的环境 */
  }
  pressTimer = setTimeout(() => {
    if (!prefs.longPress) return;
    longPressFired = true;
    longPressActive.value = true;
    if (!isPlaying.value) isPlaying.value = true;
    controlsVisible.value = true;
    clearHideTimer();
  }, 450);
}

function onSurfaceUp() {
  clearTimeout(pressTimer);
  if (longPressActive.value) {
    longPressActive.value = false;
    showToast(`恢复 ${playbackSpeed.value}×`, 1000);
    scheduleHide();
    return;
  }
  if (longPressFired) {
    longPressFired = false;
    return;
  }
  controlsVisible.value = !controlsVisible.value;
  if (controlsVisible.value) scheduleHide();
  else clearHideTimer();
}

function onSurfaceCancel() {
  clearTimeout(pressTimer);
  longPressActive.value = false;
  longPressFired = false;
}

function toggleSortMenu() {
  sortMenuOpen.value = !sortMenuOpen.value;
}

function pickSort(mode) {
  sortMode.value = mode;
  sortMenuOpen.value = false;
}

function openImportSheet() {
  sortMenuOpen.value = false;
  importSheetOpen.value = true;
}

function doImport() {
  if (imported.value) return;
  items.push({
    id: 'v-drone', kind: 'video', name: '航拍练习.mp4', parent: null, duration: 96, size: '154 MB',
    modified: 310, origin: 'external', scene: 'sky', supported: true,
  });
  imported.value = true;
  importSheetOpen.value = false;
  folderId.value = null;
  view.value = 'home';
  showToast('已加入索引 · 不复制原文件');
}


onMounted(() => {
  mql = window.matchMedia('(prefers-color-scheme: dark)');
  systemDark.value = mql.matches;
  mql.addEventListener('change', onSchemeChange);
  tickTimer = setInterval(() => {
    if (view.value !== 'player' || !isPlaying.value) return;
    const item = currentItem.value;
    if (!item || !item.supported) return;
    const speed = longPressActive.value ? 2 : playbackSpeed.value;
    position.value = Math.min(item.duration, position.value + 0.2 * speed);
    progressMap[item.id] = position.value;
    if (position.value >= item.duration) handleEnded();
  }, 200);
});

function onSchemeChange(event) {
  systemDark.value = event.matches;
}

onBeforeUnmount(() => {
  clearInterval(tickTimer);
  clearTimeout(toastTimer);
  clearTimeout(hideTimer);
  clearTimeout(pressTimer);
  if (mql) mql.removeEventListener('change', onSchemeChange);
});
</script>

<template>
  <div class="demo">
    <div class="demo-frame" :data-theme="effectiveTheme">
      <div class="demo-ui">
        <!-- 首页 -->
        <section v-if="view === 'home'" class="screen" aria-label="Y播放器界面预览 · 首页">
          <header class="dtop">
            <button
              v-if="folderId"
              type="button"
              class="tbtn"
              aria-label="返回上一级"
              @click="folderId = null"
            >
              <svg viewBox="0 0 16 16"><path d="M10 2 L4 8 L10 14" /></svg>
            </button>
            <span class="dlogo"><i></i>Y播放器</span>
            <span class="dcrumb">{{ homeCrumb }}</span>
            <span class="sp"></span>
            <span class="dchip">列表 · 本机</span>
          </header>

          <div class="dtoolbar">
            <span class="dtoolbar__label">{{ currentFolder ? currentFolder.name : '全部视频' }}</span>
            <span class="dtoolbar__count">{{ displayList.length }} 项</span>
            <span class="sp"></span>
            <button type="button" class="dbtn-line" @click="openImportSheet">
              <svg viewBox="0 0 16 16"><path d="M8 3 V11 M4 7 L8 3 L12 7 M2.5 13 H13.5" /></svg>
              导入
            </button>
            <div class="dsort-wrap">
              <button
                type="button"
                class="dbtn-line"
                :class="{ on: sortMenuOpen }"
                :aria-expanded="sortMenuOpen"
                @click="toggleSortMenu"
              >
                <svg viewBox="0 0 16 16"><path d="M2 4 H11 M2 8 H8 M2 12 H13" /></svg>
                {{ sortLabel }}
              </button>
              <div v-if="sortMenuOpen" class="dsort">
                <button
                  v-for="opt in sortOptions"
                  :key="opt.id"
                  type="button"
                  :class="{ on: sortMode === opt.id }"
                  @click="pickSort(opt.id)"
                >
                  {{ opt.label }}
                  <span v-if="sortMode === opt.id">✓</span>
                </button>
              </div>
            </div>
            <div class="dseg" role="group" aria-label="显示方式">
              <button
                type="button"
                :class="{ on: layout === 'list' }"
                aria-label="列表视图"
                @click="layout = 'list'"
              >
                <svg viewBox="0 0 16 16"><path d="M2 4 H14 M2 8 H14 M2 12 H14" /></svg>
              </button>
              <button
                type="button"
                :class="{ on: layout === 'grid' }"
                aria-label="宫格视图"
                @click="layout = 'grid'"
              >
                <svg viewBox="0 0 16 16">
                  <rect x="2" y="2" width="5" height="5" rx="1" />
                  <rect x="9" y="2" width="5" height="5" rx="1" />
                  <rect x="2" y="9" width="5" height="5" rx="1" />
                  <rect x="9" y="9" width="5" height="5" rx="1" />
                </svg>
              </button>
            </div>
          </div>

          <div v-if="sortMenuOpen" class="dscrim" @click="sortMenuOpen = false"></div>

          <div class="dscroll" data-scroll="home">
            <div v-if="layout === 'list'" class="dlist">
              <button
                v-for="item in displayList"
                :key="item.id"
                type="button"
                class="drow"
                @click="openItem(item)"
              >
                <span class="drow__ic" :class="item.kind === 'folder' ? 'folder' : 'file'">
                  <svg v-if="item.kind === 'folder'" viewBox="0 0 16 16">
                    <path d="M1.8 4.2 A1 1 0 0 1 2.8 3.2 H6 L7.6 5 H13.2 A1 1 0 0 1 14.2 6 V12 A1 1 0 0 1 13.2 13 H2.8 A1 1 0 0 1 1.8 12 Z" />
                  </svg>
                  <svg v-else viewBox="0 0 16 16">
                    <rect x="2" y="3" width="12" height="10" rx="1.4" />
                    <path d="M6.8 6 L10.2 8 L6.8 10 Z" />
                  </svg>
                </span>
                <span class="drow__body">
                  <span class="drow__name">{{ item.name }}</span>
                  <span class="drow__sub" :class="{ warn: item.kind === 'video' && !item.supported }">
                    {{ rowSub(item) }}
                  </span>
                  <span v-if="progressPercent(item) > 0" class="drow__prog">
                    <i :style="{ width: progressPercent(item) + '%' }"></i>
                  </span>
                </span>
                <span
                  class="drow__meta"
                  :class="{ amber: progressPercent(item) > 0 && progressPercent(item) < 98 }"
                >
                  {{ rowMeta(item) }}
                </span>
              </button>
            </div>

            <div v-else class="dgrid">
              <button
                v-for="item in displayList"
                :key="item.id"
                type="button"
                class="dtile"
                @click="openItem(item)"
              >
                <span class="dtile__thumb" :class="{ folder: item.kind === 'folder' }">
                  <SceneArt v-if="item.kind === 'video' && item.supported" :scene="item.scene" />
                  <template v-else-if="item.kind === 'folder'">
                    <svg viewBox="0 0 16 16">
                      <path d="M1.8 4.2 A1 1 0 0 1 2.8 3.2 H6 L7.6 5 H13.2 A1 1 0 0 1 14.2 6 V12 A1 1 0 0 1 13.2 13 H2.8 A1 1 0 0 1 1.8 12 Z" />
                    </svg>
                  </template>
                  <template v-else>
                    <span class="dtile__no">MOV 暂不支持</span>
                  </template>
                  <span v-if="item.kind === 'video' && item.supported" class="dtile__badge">
                    {{ formatTime(item.duration) }}
                  </span>
                  <span v-if="progressPercent(item) > 0" class="dtile__prog">
                    <i :style="{ width: progressPercent(item) + '%' }"></i>
                  </span>
                </span>
                <span class="dtile__name">{{ item.name }}</span>
                <span class="dtile__sub">{{ rowSub(item) }}</span>
              </button>
            </div>
          </div>
        </section>

        <!-- 收藏 -->
        <section v-else-if="view === 'favorites'" class="screen" aria-label="Y播放器界面预览 · 收藏">
          <header class="dtop">
            <span class="dlogo"><i></i>Y播放器</span>
            <span class="dcrumb"><b>收藏</b></span>
            <span class="sp"></span>
            <span class="dchip">本地星标 · 零账号</span>
          </header>
          <div v-if="displayList.length === 0" class="dempty">
            <span class="dempty__ic">☆</span>
            <p class="dempty__title">还没有收藏</p>
            <p class="dempty__desc">在播放页点星标即可收藏。收藏只保存在本机，不上传、不同步。</p>
          </div>
          <div v-else class="dscroll">
            <div class="dlist">
              <button v-for="item in displayList" :key="item.id" type="button" class="drow" @click="openVideo(item)">
                <span class="drow__ic file">
                  <svg viewBox="0 0 16 16"><rect x="2" y="3" width="12" height="10" rx="1.4" /><path d="M6.8 6 L10.2 8 L6.8 10 Z" /></svg>
                </span>
                <span class="drow__body">
                  <span class="drow__name">{{ item.name }}</span>
                  <span class="drow__sub">{{ rowSub(item) }}</span>
                  <span v-if="progressPercent(item) > 0" class="drow__prog">
                    <i :style="{ width: progressPercent(item) + '%' }"></i>
                  </span>
                </span>
                <span class="drow__meta">★</span>
              </button>
            </div>
          </div>
        </section>

        <!-- 最近 -->
        <section v-else-if="view === 'recent'" class="screen" aria-label="Y播放器界面预览 · 最近">
          <header class="dtop">
            <span class="dlogo"><i></i>Y播放器</span>
            <span class="dcrumb"><b>最近播放</b></span>
            <span class="sp"></span>
            <span class="dchip">仅本机记录</span>
          </header>
          <div v-if="displayList.length === 0" class="dempty">
            <span class="dempty__ic">◷</span>
            <p class="dempty__title">还没有播放记录</p>
            <p class="dempty__desc">点开一部视频，这里会按时间倒序保留最近播放。</p>
          </div>
          <div v-else class="dscroll">
            <div class="dlist">
              <button v-for="item in displayList" :key="item.id" type="button" class="drow" @click="openVideo(item)">
                <span class="drow__ic file">
                  <svg viewBox="0 0 16 16"><rect x="2" y="3" width="12" height="10" rx="1.4" /><path d="M6.8 6 L10.2 8 L6.8 10 Z" /></svg>
                </span>
                <span class="drow__body">
                  <span class="drow__name">{{ item.name }}</span>
                  <span class="drow__sub">{{ rowSub(item) }}</span>
                  <span v-if="progressPercent(item) > 0" class="drow__prog">
                    <i :style="{ width: progressPercent(item) + '%' }"></i>
                  </span>
                </span>
                <span class="drow__meta amber">{{ formatTime(item.duration) }}</span>
              </button>
            </div>
          </div>
        </section>

        <!-- 设置 -->
        <section v-else-if="view === 'settings'" class="screen" aria-label="Y播放器界面预览 · 设置">
          <header class="dtop">
            <span class="dlogo"><i></i>Y播放器</span>
            <span class="dcrumb"><b>设置</b></span>
            <span class="sp"></span>
            <span class="dchip">演示偏好</span>
          </header>
          <div class="dscroll">
            <div class="set-group">
              <p class="set-label">外观</p>
              <div class="dcard">
                <div class="set-row">
                  <span class="set-text">主题</span>
                  <div class="dseg dseg--text" role="group" aria-label="主题">
                    <button type="button" :class="{ on: prefs.theme === 'system' }" @click="prefs.theme = 'system'">跟随</button>
                    <button type="button" :class="{ on: prefs.theme === 'light' }" @click="prefs.theme = 'light'">浅色</button>
                    <button type="button" :class="{ on: prefs.theme === 'dark' }" @click="prefs.theme = 'dark'">深色</button>
                  </div>
                </div>
                <div class="set-row">
                  <span class="set-text">沉浸光感</span>
                  <span class="set-desc">胶囊 Dock · 圆形按钮</span>
                </div>
              </div>
            </div>

            <div class="set-group">
              <p class="set-label">播放</p>
              <div class="dcard">
                <div class="set-row">
                  <span class="set-text">默认倍速</span>
                  <div class="dseg dseg--text" role="group" aria-label="默认倍速">
                    <button
                      v-for="s in speeds"
                      :key="s"
                      type="button"
                      :class="{ on: prefs.defaultSpeed === String(s) }"
                      @click="prefs.defaultSpeed = String(s)"
                    >
                      {{ s }}×
                    </button>
                  </div>
                </div>
                <div class="set-row">
                  <span class="set-text">长按画面 2×</span>
                  <button
                    type="button"
                    class="dsw"
                    :class="{ on: prefs.longPress }"
                    role="switch"
                    :aria-checked="prefs.longPress"
                    aria-label="长按画面 2×"
                    @click="prefs.longPress = !prefs.longPress"
                  ><i></i></button>
                </div>
                <div class="set-row">
                  <span class="set-text">记忆播放进度</span>
                  <button
                    type="button"
                    class="dsw"
                    :class="{ on: prefs.resume }"
                    role="switch"
                    :aria-checked="prefs.resume"
                    aria-label="记忆播放进度"
                    @click="prefs.resume = !prefs.resume"
                  ><i></i></button>
                </div>
                <div class="set-row">
                  <span class="set-text">自动连播下一集</span>
                  <button
                    type="button"
                    class="dsw"
                    :class="{ on: prefs.autoplay }"
                    role="switch"
                    :aria-checked="prefs.autoplay"
                    aria-label="自动连播下一集"
                    @click="prefs.autoplay = !prefs.autoplay"
                  ><i></i></button>
                </div>
              </div>
            </div>

            <div class="set-group">
              <p class="set-label">导入</p>
              <div class="dcard">
                <div class="set-row">
                  <span class="set-text">默认工作目录</span>
                  <span class="set-desc mono">Download/YPlayer</span>
                </div>
                <div class="set-row">
                  <span class="set-text">导入方式</span>
                  <span class="set-desc">选择器 / 分享 / 打开方式</span>
                </div>
              </div>
            </div>

            <div class="set-group">
              <p class="set-label">关于</p>
              <div class="dcard">
                <div class="set-row"><span class="set-text">版本</span><span class="set-desc">Y播放器 1.0.0</span></div>
                <div class="set-row"><span class="set-text">技术栈</span><span class="set-desc">ArkTS / ArkUI · API 26</span></div>
                <div class="set-row"><span class="set-text">数据存储</span><span class="set-desc">仅本机 · 零账号</span></div>
                <div class="set-row"><span class="set-text">网络</span><span class="set-desc">默认不联网</span></div>
              </div>
            </div>
          </div>
        </section>

        <!-- 播放页 -->
        <section v-else-if="view === 'player'" class="screen screen--player" aria-label="Y播放器界面预览 · 播放页">
          <template v-if="currentItem && currentItem.supported">
            <div class="player">
              <div
                class="player__surface"
                @pointerdown="onSurfaceDown"
                @pointerup="onSurfaceUp"
                @pointercancel="onSurfaceCancel"
                @contextmenu.prevent
              >
                <SceneArt :scene="currentItem.scene" class="player__scene" :class="{ playing: isPlaying }" />
              </div>

              <div class="poverlay" :class="{ off: !controlsVisible }">
                <div class="pbar pbar--top">
                  <button type="button" class="glass" aria-label="返回片库" @click="backFromPlayer">
                    <svg viewBox="0 0 16 16"><path d="M10 2 L4 8 L10 14" /></svg>
                  </button>
                  <div class="ptitle">
                    {{ currentItem.name }}
                    <span v-if="playQueue.length > 1">队列 {{ currentIndex + 1 }} / {{ playQueue.length }}</span>
                  </div>
                  <div class="pacts">
                    <button
                      type="button"
                      class="glass"
                      :class="{ on: favoriteIds.includes(currentItem.id) }"
                      aria-label="收藏"
                      @click="toggleFavorite"
                    >
                      <svg viewBox="0 0 16 16">
                        <path d="M8 2 L9.8 6 L14 6.4 L10.8 9.2 L11.8 13.4 L8 11 L4.2 13.4 L5.2 9.2 L2 6.4 L6.2 6 Z" />
                      </svg>
                    </button>
                    <button
                      type="button"
                      class="glass"
                      aria-label="进入画中画小窗"
                      @click="showToast('已进入小窗 · 设备支持时生效')"
                    >
                      <svg viewBox="0 0 16 16">
                        <rect x="2" y="3" width="12" height="10" rx="1.2" />
                        <rect x="8.2" y="7.6" width="4.4" height="3.6" rx="0.6" />
                      </svg>
                    </button>
                  </div>
                </div>

                <div class="pbar pbar--bottom">
                  <div class="pseek">
                    <span class="ptime">{{ formatTime(position) }}</span>
                    <input
                      type="range"
                      min="0"
                      :max="currentItem.duration"
                      step="1"
                      :value="position"
                      aria-label="播放进度"
                      @input="onSeek"
                    />
                    <span class="ptime ptime--end">{{ formatTime(currentItem.duration) }}</span>
                  </div>
                  <div class="pctrls">
                    <div class="pgrp">
                      <button type="button" class="pico" aria-label="播放或暂停" @click="togglePlay">
                        <svg v-if="isPlaying" viewBox="0 0 16 16">
                          <rect x="3" y="2" width="3.4" height="12" />
                          <rect x="9.6" y="2" width="3.4" height="12" />
                        </svg>
                        <svg v-else viewBox="0 0 16 16"><path d="M4 2 L13 8 L4 14 Z" /></svg>
                      </button>
                      <button type="button" class="pico" :disabled="!prevItem" aria-label="上一集" @click="openVideo(prevItem, { keepQueue: true })">
                        <svg viewBox="0 0 16 16"><path d="M14 2 L5 8 L14 14 Z" /><rect x="2" y="2" width="2" height="12" /></svg>
                      </button>
                      <button type="button" class="pico" :disabled="!nextItem" aria-label="下一集" @click="openVideo(nextItem, { keepQueue: true })">
                        <svg viewBox="0 0 16 16"><path d="M2 2 L11 8 L2 14 Z" /><rect x="12" y="2" width="2" height="12" /></svg>
                      </button>
                    </div>
                    <div class="pgrp pgrp--right">
                      <button type="button" class="ptext" @click="toggleEpisodePanel">选集</button>
                      <button type="button" class="ptext" @click="toggleSpeedMenu">倍速 {{ playbackSpeed }}×</button>
                    </div>
                  </div>

                  <div v-if="speedMenuOpen" class="pspeed">
                    <button
                      v-for="s in speeds"
                      :key="s"
                      type="button"
                      :class="{ on: playbackSpeed === s }"
                      @click="setSpeed(s)"
                    >
                      {{ s }}×
                      <span v-if="playbackSpeed === s">✓</span>
                    </button>
                  </div>
                </div>
              </div>

              <div v-if="episodePanelOpen" class="ppanel-wrap">
                <div class="ppanel-dim" @click="episodePanelOpen = false"></div>
                <aside class="ppanel" aria-label="选集列表">
                  <div class="ppanel__head">
                    <span>选集</span>
                    <button type="button" aria-label="关闭选集" @click="episodePanelOpen = false">✕</button>
                  </div>
                  <div class="ppanel__list">
                    <button
                      v-for="(item, idx) in playQueue"
                      :key="item.id"
                      type="button"
                      class="pit"
                      :class="{ on: item.id === currentId }"
                      @click="openVideo(item, { keepQueue: true })"
                    >
                      <span class="pit__no">{{ String(idx + 1).padStart(2, '0') }}</span>
                      <span class="pit__body">
                        <span class="pit__name">{{ item.name }}</span>
                        <span class="pit__meta">{{ formatTime(item.duration) }} · {{ item.size }}</span>
                      </span>
                      <span v-if="progressPercent(item) > 0 && item.id !== currentId" class="pit__seen">
                        {{ progressPercent(item) }}%
                      </span>
                    </button>
                  </div>
                </aside>
              </div>

              <button v-if="!controlsVisible" type="button" class="phint" @click="controlsVisible = true">
                点击画面呼出播控
              </button>
            </div>
          </template>

          <div v-else-if="currentItem" class="err">
            <div class="pbar pbar--top">
              <button type="button" class="glass" aria-label="返回片库" @click="backFromPlayer">
                <svg viewBox="0 0 16 16"><path d="M10 2 L4 8 L10 14" /></svg>
              </button>
              <div class="ptitle">{{ currentItem.name }}</div>
            </div>
            <div class="err__body">
              <span class="err__badge">无法播放</span>
              <h4 class="err__title">这个格式，V1.0 还没准备好</h4>
              <p class="err__reason">
                {{ currentItem.name }} 是 {{ extOf(currentItem) }} 容器，{{ currentItem.reason }}。
                应用不会黑屏，也不会改动你的原文件。
              </p>
              <div class="err__acts">
                <button type="button" class="pbtn pbtn--amber" @click="showToast('交给系统播放器打开 · 演示')">
                  用系统播放器打开
                </button>
                <button type="button" class="pbtn pbtn--ghost" @click="backFromPlayer">返回片库</button>
              </div>
              <p class="err__note">MOV / AVI 自研解封装内核已列入 V2.0 规划。</p>
            </div>
          </div>
        </section>

        <!-- 底部胶囊 Dock -->
        <nav v-if="view !== 'player'" class="ddock" :class="{ 'ddock--sub': view === 'home' && folderId }" aria-label="界面预览导航">
          <template v-if="view === 'home' && folderId">
            <button type="button" class="ddock__back" @click="folderId = null">
              <svg viewBox="0 0 16 16"><path d="M10 2 L4 8 L10 14" /></svg>
              返回 Download/YPlayer
            </button>
          </template>
          <template v-else>
            <button
              v-for="tab in tabs"
              :key="tab.id"
              type="button"
              :class="{ on: activeTab === tab.id }"
              @click="goView(tab.id)"
            >
              <svg v-if="tab.id === 'home'" viewBox="0 0 16 16">
                <path d="M2 7 L8 2 L14 7" /><path d="M3.5 6.5 V14 H12.5 V6.5" />
              </svg>
              <svg v-else-if="tab.id === 'favorites'" viewBox="0 0 16 16">
                <path d="M8 2 L9.8 6 L14 6.4 L10.8 9.2 L11.8 13.4 L8 11 L4.2 13.4 L5.2 9.2 L2 6.4 L6.2 6 Z" />
              </svg>
              <svg v-else-if="tab.id === 'recent'" viewBox="0 0 16 16">
                <circle cx="8" cy="8" r="6" /><path d="M8 4.5 V8 L11 10" />
              </svg>
              <svg v-else viewBox="0 0 16 16">
                <circle cx="8" cy="8" r="2.2" />
                <path d="M8 1.8 V4 M8 12 V14.2 M1.8 8 H4 M12 8 H14.2 M3.6 3.6 L5.2 5.2 M10.8 10.8 L12.4 12.4 M12.4 3.6 L10.8 5.2 M5.2 10.8 L3.6 12.4" />
              </svg>
              <span>{{ tab.label }}</span>
            </button>
          </template>
        </nav>

        <!-- 导入弹层 -->
        <div v-if="importSheetOpen" class="dsheet-wrap">
          <div class="dsheet-scrim" @click="importSheetOpen = false"></div>
          <div class="dsheet" role="dialog" aria-label="从系统选择器导入">
            <p class="dsheet__title">从系统选择器导入</p>
            <p class="dsheet__desc">只记录文件位置，不复制、不移动原文件。</p>
            <div class="dsheet__file">
              <span class="drow__ic file">
                <svg viewBox="0 0 16 16"><rect x="2" y="3" width="12" height="10" rx="1.4" /><path d="M6.8 6 L10.2 8 L6.8 10 Z" /></svg>
              </span>
              <span class="drow__body">
                <span class="drow__name">航拍练习.mp4</span>
                <span class="drow__sub">MP4 · 01:36 · 154 MB</span>
              </span>
            </div>
            <div class="dsheet__acts">
              <button type="button" class="pbtn pbtn--ghost" @click="importSheetOpen = false">取消</button>
              <button type="button" class="pbtn pbtn--amber" :disabled="imported" @click="doImport">
                {{ imported ? '已导入片库' : '加入片库' }}
              </button>
            </div>
          </div>
        </div>

        <div
          v-if="displayedToast"
          class="dtoast"
          :class="{ 'dtoast--center': view === 'player', 'dtoast--long': longPressActive }"
          role="status"
        >
          {{ displayedToast }}
        </div>
      </div>
    </div>
    <p class="demo-hint">
      <span class="demo-hint__dot"></span>
      可交互的界面预览：点条目播放 · 单击画面呼出播控 · 长按画面 2× · 示例数据仅作演示
    </p>
  </div>
</template>

<style scoped>
.demo {
  width: 100%;
}

.demo-frame {
  container-type: inline-size;
  position: relative;
  width: 100%;
  aspect-ratio: 744 / 480;
  overflow: hidden;
  border: 1px solid rgba(255, 255, 255, 0.18);
  border-radius: 26px;
  background: #07080a;
  box-shadow: 0 32px 80px rgba(0, 0, 0, 0.5);
  --d-bg: #0a0b0e;
  --d-panel: #13151a;
  --d-raised: #1b1e25;
  --d-line: #252932;
  --d-text: #f1f3f6;
  --d-soft: #a8aeb9;
  --d-muted: #717884;
  --d-accent: #ffb800;
  --d-accent-ink: #171200;
  --d-glass: rgba(255, 255, 255, 0.13);
}

.demo-frame[data-theme='light'] {
  --d-bg: #f2f3f5;
  --d-panel: #ffffff;
  --d-raised: #e8eaee;
  --d-line: #d5d9df;
  --d-text: #14161a;
  --d-soft: #4b515b;
  --d-muted: #7b828d;
  --d-accent: #e0a200;
  --d-accent-ink: #171200;
  --d-glass: rgba(14, 15, 18, 0.08);
}

.demo-ui {
  position: absolute;
  inset: 0;
  overflow: hidden;
  background: var(--d-bg);
  color: var(--d-text);
  font-size: clamp(10.5px, 2.02cqw, 15px);
  line-height: 1.4;
  user-select: none;
  transition: background-color 0.25s var(--ease), color 0.25s var(--ease);
}

.screen {
  position: absolute;
  inset: 0;
  display: flex;
  flex-direction: column;
  background: var(--d-bg);
  animation: screenIn 0.28s var(--ease);
}

@keyframes screenIn {
  from {
    opacity: 0;
    transform: translateY(0.5em);
  }
  to {
    opacity: 1;
    transform: none;
  }
}

.sp {
  flex: 1;
}

/* ===== 顶栏 ===== */
.dtop {
  flex: none;
  height: 3.7em;
  display: flex;
  align-items: center;
  gap: 0.75em;
  padding: 0 1.2em;
  border-bottom: 1px solid var(--d-line);
  position: relative;
  z-index: 6;
  background: var(--d-bg);
}

.dlogo {
  display: inline-flex;
  align-items: center;
  gap: 0.5em;
  font-size: 0.95em;
  font-weight: 700;
  letter-spacing: 0.04em;
  color: var(--d-text);
  white-space: nowrap;
}

.dlogo i {
  width: 0.22em;
  height: 1.05em;
  background: var(--d-accent);
}

.dcrumb {
  font-size: 0.76em;
  color: var(--d-muted);
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}

.dcrumb b {
  color: var(--d-soft);
  font-weight: 600;
}

.dchip {
  flex: none;
  font-size: 0.66em;
  color: var(--d-muted);
  border: 1px solid var(--d-line);
  border-radius: 999px;
  padding: 0.28em 0.75em;
  white-space: nowrap;
}

.tbtn {
  width: 2.3em;
  height: 2.3em;
  flex: none;
  border-radius: 50%;
  border: 1px solid var(--d-line);
  color: var(--d-text);
  display: inline-flex;
  align-items: center;
  justify-content: center;
}

.tbtn:hover {
  border-color: var(--d-accent);
  color: var(--d-accent);
}

.tbtn svg {
  width: 1em;
  height: 1em;
  fill: none;
  stroke: currentColor;
  stroke-width: 1.7;
  stroke-linecap: round;
  stroke-linejoin: round;
}

/* ===== 工具条 ===== */
.dtoolbar {
  flex: none;
  min-height: 3.15em;
  display: flex;
  align-items: center;
  gap: 0.55em;
  padding: 0.45em 1.2em;
  border-bottom: 1px solid var(--d-line);
  position: relative;
  z-index: 8;
  background: var(--d-bg);
}

.dtoolbar__label {
  font-size: 0.82em;
  font-weight: 600;
  color: var(--d-text);
  white-space: nowrap;
}

.dtoolbar__count {
  font-size: 0.72em;
  color: var(--d-muted);
  white-space: nowrap;
}

.dsort-wrap {
  position: relative;
}

.dbtn-line {
  display: inline-flex;
  align-items: center;
  gap: 0.35em;
  height: 2.35em;
  padding: 0 0.8em;
  border: 1px solid var(--d-line);
  border-radius: 0.65em;
  background: none;
  color: var(--d-soft);
  font-size: 0.74em;
  white-space: nowrap;
  transition: border-color 0.18s, color 0.18s;
}

.dbtn-line:hover,
.dbtn-line.on {
  border-color: var(--d-accent);
  color: var(--d-accent);
}

.dbtn-line svg {
  width: 1.15em;
  height: 1.15em;
  fill: none;
  stroke: currentColor;
  stroke-width: 1.7;
  stroke-linecap: round;
  stroke-linejoin: round;
}

.dsort {
  position: absolute;
  top: calc(100% + 0.45em);
  right: 0;
  width: 12.4em;
  padding: 0.35em;
  background: var(--d-panel);
  border: 1px solid var(--d-line);
  border-radius: 0.75em;
  box-shadow: 0 1em 2.4em rgba(0, 0, 0, 0.45);
  z-index: 30;
}

.dsort button {
  width: 100%;
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 0.5em;
  padding: 0.55em 0.7em;
  border-radius: 0.45em;
  font-size: 0.76em;
  color: var(--d-soft);
  text-align: left;
  white-space: nowrap;
}

.dsort button:hover {
  background: var(--d-raised);
  color: var(--d-text);
}

.dsort button.on {
  color: var(--d-accent);
}

.dscrim {
  position: absolute;
  inset: 0;
  z-index: 7;
}

.dseg {
  display: inline-flex;
  flex: none;
  border: 1px solid var(--d-line);
  border-radius: 0.6em;
  overflow: hidden;
}

.dseg button {
  width: 2.35em;
  height: 2.25em;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  color: var(--d-soft);
  font-size: 0.78em;
  transition: background-color 0.18s, color 0.18s;
}

.dseg button svg {
  width: 1.1em;
  height: 1.1em;
  fill: none;
  stroke: currentColor;
  stroke-width: 1.7;
  stroke-linecap: round;
  stroke-linejoin: round;
}

.dseg button.on {
  background: var(--d-accent);
  color: var(--d-accent-ink);
}

.dseg--text button {
  width: auto;
  height: 2.15em;
  padding: 0 0.7em;
  white-space: nowrap;
}

/* ===== 滚动区 ===== */
.dscroll {
  flex: 1;
  overflow-y: auto;
  padding-bottom: 5em;
  scrollbar-width: thin;
  scrollbar-color: var(--d-line) transparent;
}

.dscroll::-webkit-scrollbar {
  width: 0.3em;
}

.dscroll::-webkit-scrollbar-thumb {
  background: var(--d-line);
  border-radius: 99px;
}

.dlist {
  display: flex;
  flex-direction: column;
}

.drow {
  position: relative;
  display: flex;
  align-items: center;
  gap: 0.85em;
  width: 100%;
  padding: 0.72em 1.2em;
  border-bottom: 1px solid var(--d-line);
  text-align: left;
  transition: background-color 0.16s;
}

.drow:hover {
  background: var(--d-raised);
}

.drow__ic {
  width: 2.35em;
  height: 2.35em;
  flex: none;
  border-radius: 0.55em;
  display: inline-flex;
  align-items: center;
  justify-content: center;
}

.drow__ic.folder {
  background: var(--d-accent);
  color: var(--d-accent-ink);
}

.drow__ic.file {
  background: var(--d-raised);
  color: var(--d-soft);
}

.drow__ic svg {
  width: 1.3em;
  height: 1.3em;
  fill: none;
  stroke: currentColor;
  stroke-width: 1.5;
  stroke-linecap: round;
  stroke-linejoin: round;
}

.drow__body {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 0.12em;
}

.drow__name {
  display: block;
  font-size: 0.9em;
  color: var(--d-text);
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}

.drow__sub {
  display: block;
  font-size: 0.72em;
  color: var(--d-muted);
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}

.drow__sub.warn {
  color: var(--d-accent);
}

.drow__prog {
  display: block;
  height: 0.16em;
  margin-top: 0.28em;
  border-radius: 99px;
  background: var(--d-line);
  overflow: hidden;
}

.drow__prog i {
  display: block;
  height: 100%;
  background: var(--d-accent);
  border-radius: inherit;
}

.drow__meta {
  flex: none;
  font-size: 0.74em;
  color: var(--d-muted);
  font-variant-numeric: tabular-nums;
  text-align: right;
}

.drow__meta.amber {
  color: var(--d-accent);
}

/* 宫格 */
.dgrid {
  display: grid;
  grid-template-columns: repeat(3, minmax(0, 1fr));
  gap: 0.9em;
  padding: 1em 1.2em;
}

.dtile {
  display: flex;
  flex-direction: column;
  gap: 0.15em;
  text-align: left;
  min-width: 0;
}

.dtile__thumb {
  position: relative;
  display: flex;
  align-items: center;
  justify-content: center;
  aspect-ratio: 16 / 10;
  border-radius: 0.7em;
  overflow: hidden;
  background: var(--d-panel);
  border: 1px solid var(--d-line);
  margin-bottom: 0.35em;
  transition: border-color 0.18s, transform 0.22s var(--ease);
}

.dtile:hover .dtile__thumb {
  border-color: var(--d-accent);
  transform: translateY(-2px);
}

.dtile__thumb.folder {
  background: var(--d-panel);
}

.dtile__thumb.folder svg {
  width: 2.1em;
  height: 2.1em;
  fill: none;
  stroke: var(--d-accent);
  stroke-width: 1.4;
  stroke-linecap: round;
  stroke-linejoin: round;
}

.dtile__thumb.folder::before {
  content: "";
  position: absolute;
  inset: 0;
  background: rgba(255, 184, 0, 0.06);
}

.dtile__no {
  font-size: 0.7em;
  color: var(--d-muted);
  border: 1px dashed var(--d-line);
  border-radius: 0.4em;
  padding: 0.3em 0.55em;
}

.dtile__badge {
  position: absolute;
  left: 0.45em;
  bottom: 0.45em;
  padding: 0.12em 0.45em;
  border-radius: 0.3em;
  background: rgba(0, 0, 0, 0.62);
  color: #fff;
  font-size: 0.62em;
  font-variant-numeric: tabular-nums;
}

.dtile__prog {
  position: absolute;
  left: 0;
  right: 0;
  bottom: 0;
  height: 0.2em;
  background: rgba(255, 255, 255, 0.18);
}

.dtile__prog i {
  display: block;
  height: 100%;
  background: var(--d-accent);
}

.dtile__name {
  font-size: 0.8em;
  color: var(--d-text);
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}

.dtile__sub {
  font-size: 0.66em;
  color: var(--d-muted);
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}

/* 空态 */
.dempty {
  flex: 1;
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: center;
  gap: 0.45em;
  padding: 2em;
  text-align: center;
}

.dempty__ic {
  width: 2.8em;
  height: 2.8em;
  border-radius: 50%;
  border: 1px solid var(--d-line);
  display: inline-flex;
  align-items: center;
  justify-content: center;
  font-size: 1.15em;
  color: var(--d-accent);
  margin-bottom: 0.3em;
}

.dempty__title {
  font-size: 1em;
  font-weight: 600;
}

.dempty__desc {
  max-width: 24em;
  font-size: 0.78em;
  color: var(--d-muted);
  line-height: 1.7;
}

/* 设置 */
.set-group {
  padding: 0.95em 1.2em 0;
}

.set-label {
  font-size: 0.72em;
  color: var(--d-muted);
  padding: 0 0.2em 0.5em;
}

.dcard {
  background: var(--d-panel);
  border: 1px solid var(--d-line);
  border-radius: 1em;
  overflow: hidden;
}

.set-row {
  display: flex;
  align-items: center;
  gap: 0.8em;
  min-height: 3.05em;
  padding: 0.5em 1em;
  border-top: 1px solid var(--d-line);
}

.dcard .set-row:first-child {
  border-top: none;
}

.set-text {
  flex: 1;
  min-width: 0;
  font-size: 0.85em;
  color: var(--d-text);
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}

.set-desc {
  flex: none;
  font-size: 0.72em;
  color: var(--d-muted);
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
  max-width: 60%;
}

.dsw {
  flex: none;
  width: 2.7em;
  height: 1.55em;
  border-radius: 99px;
  background: var(--d-line);
  border: 1px solid var(--d-line);
  position: relative;
  transition: background-color 0.18s, border-color 0.18s;
}

.dsw i {
  position: absolute;
  top: 0.14em;
  left: 0.18em;
  width: 1.1em;
  height: 1.1em;
  border-radius: 50%;
  background: var(--d-soft);
  transition: left 0.2s var(--ease), background-color 0.18s;
}

.dsw.on {
  background: var(--d-accent);
  border-color: var(--d-accent);
}

.dsw.on i {
  left: 1.28em;
  background: var(--d-accent-ink);
}

/* ===== 播放页 ===== */
.screen--player {
  background: #06070a;
  color: #fff;
}

.player {
  position: absolute;
  inset: 0;
  overflow: hidden;
  background: #0a0d12;
}

.player__surface {
  position: absolute;
  inset: 0;
  touch-action: none;
  cursor: pointer;
}

.player__scene {
  width: 100%;
  height: 100%;
  transition: transform 8s linear;
}

.player__scene.playing {
  transform: scale(1.045);
}

.poverlay {
  position: absolute;
  inset: 0;
  z-index: 4;
  pointer-events: none;
  transition: opacity 0.22s ease;
}

.poverlay.off {
  opacity: 0;
}

.poverlay.off .pbar {
  pointer-events: none;
}

.pbar {
  position: absolute;
  left: 0;
  right: 0;
  pointer-events: auto;
}

.pbar--top {
  top: 0;
  display: flex;
  align-items: center;
  gap: 0.8em;
  padding: 0.9em 1.2em;
  background: rgba(0, 0, 0, 0.34);
}

.ptitle {
  flex: 1;
  min-width: 0;
  font-size: 0.98em;
  font-weight: 600;
  color: #fff;
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}

.ptitle span {
  margin-left: 0.6em;
  font-size: 0.76em;
  font-weight: 400;
  color: rgba(255, 255, 255, 0.66);
}

.pacts {
  display: flex;
  align-items: center;
  gap: 0.5em;
}

.glass {
  width: 2.45em;
  height: 2.45em;
  flex: none;
  border-radius: 50%;
  border: 1px solid rgba(255, 255, 255, 0.26);
  background: rgba(255, 255, 255, 0.14);
  backdrop-filter: blur(10px);
  -webkit-backdrop-filter: blur(10px);
  color: #fff;
  display: inline-flex;
  align-items: center;
  justify-content: center;
  transition: background-color 0.18s, border-color 0.18s, color 0.18s;
}

.glass:hover {
  background: rgba(255, 255, 255, 0.24);
}

.glass.on {
  color: #ffb800;
  border-color: #ffb800;
}

.glass svg {
  width: 1.15em;
  height: 1.15em;
  fill: none;
  stroke: currentColor;
  stroke-width: 1.7;
  stroke-linecap: round;
  stroke-linejoin: round;
}

.pbar--bottom {
  bottom: 0;
  display: flex;
  flex-direction: column;
  gap: 0.6em;
  padding: 0.9em 1.2em 1em;
  background: rgba(0, 0, 0, 0.34);
}

.pseek {
  display: flex;
  align-items: center;
  gap: 0.75em;
}

.ptime {
  flex: none;
  width: 3.6em;
  font-size: 0.76em;
  color: #fff;
  font-variant-numeric: tabular-nums;
}

.ptime--end {
  text-align: right;
  color: rgba(255, 255, 255, 0.76);
}

.pseek input[type='range'] {
  flex: 1;
  height: 1.4em;
  margin: 0;
  appearance: none;
  -webkit-appearance: none;
  background: transparent;
  cursor: pointer;
}

.pseek input[type='range']::-webkit-slider-runnable-track {
  height: 2px;
  background: rgba(255, 255, 255, 0.36);
}

.pseek input[type='range']::-webkit-slider-thumb {
  -webkit-appearance: none;
  width: 0.9em;
  height: 0.9em;
  margin-top: -0.38em;
  border-radius: 50%;
  background: #fff;
  border: none;
}

.pseek input[type='range']::-moz-range-track {
  height: 2px;
  background: rgba(255, 255, 255, 0.36);
}

.pseek input[type='range']::-moz-range-thumb {
  width: 0.9em;
  height: 0.9em;
  border-radius: 50%;
  background: #fff;
  border: none;
}

.pctrls {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 0.8em;
}

.pgrp {
  display: flex;
  align-items: center;
  gap: 0.7em;
}

.pgrp--right {
  gap: 1.25em;
}

.pico {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  color: #fff;
  padding: 0.2em;
  transition: color 0.18s, opacity 0.18s;
}

.pico:hover:not(:disabled) {
  color: #ffb800;
}

.pico:disabled {
  opacity: 0.32;
  cursor: default;
}

.pico svg {
  width: 1.4em;
  height: 1.4em;
  fill: currentColor;
}

.ptext {
  font-size: 0.86em;
  color: #fff;
  white-space: nowrap;
  padding: 0.3em 0;
  transition: color 0.18s;
}

.ptext:hover {
  color: #ffb800;
}

.pspeed {
  position: absolute;
  right: 1.2em;
  bottom: calc(100% - 0.4em);
  width: 6.8em;
  padding: 0.35em;
  background: rgba(20, 22, 26, 0.94);
  border: 1px solid rgba(255, 255, 255, 0.18);
  border-radius: 0.75em;
  display: flex;
  flex-direction: column;
  box-shadow: 0 1em 2.4em rgba(0, 0, 0, 0.5);
}

.pspeed button {
  display: flex;
  align-items: center;
  justify-content: space-between;
  padding: 0.55em 0.7em;
  border-radius: 0.45em;
  font-size: 0.78em;
  color: #d7dae0;
}

.pspeed button:hover {
  background: rgba(255, 184, 0, 0.14);
  color: #ffb800;
}

.pspeed button.on {
  color: #ffb800;
}

/* 选集面板 */
.ppanel-wrap {
  position: absolute;
  inset: 0;
  z-index: 8;
}

.ppanel-dim {
  position: absolute;
  inset: 0;
  background: rgba(0, 0, 0, 0.45);
}

.ppanel {
  position: absolute;
  top: 0;
  right: 0;
  bottom: 0;
  width: 44%;
  min-width: 11em;
  display: flex;
  flex-direction: column;
  background: rgba(12, 13, 16, 0.92);
  border-left: 1px solid rgba(255, 255, 255, 0.14);
  backdrop-filter: blur(14px);
  -webkit-backdrop-filter: blur(14px);
  animation: panelIn 0.26s var(--ease);
}

@keyframes panelIn {
  from {
    transform: translateX(100%);
  }
  to {
    transform: none;
  }
}

.ppanel__head {
  flex: none;
  height: 3.4em;
  display: flex;
  align-items: center;
  justify-content: space-between;
  padding: 0 1.1em;
  border-bottom: 1px solid rgba(255, 255, 255, 0.1);
  font-size: 0.92em;
  font-weight: 600;
  color: #fff;
}

.ppanel__head button {
  color: rgba(255, 255, 255, 0.7);
  font-size: 0.9em;
}

.ppanel__list {
  flex: 1;
  overflow-y: auto;
  padding: 0.4em 0;
  scrollbar-width: thin;
  scrollbar-color: rgba(255, 255, 255, 0.2) transparent;
}

.pit {
  position: relative;
  width: 100%;
  display: flex;
  align-items: center;
  gap: 0.6em;
  padding: 0.68em 1.1em;
  border-bottom: 1px solid rgba(255, 255, 255, 0.06);
  text-align: left;
}

.pit:hover {
  background: rgba(255, 255, 255, 0.05);
}

.pit.on::before {
  content: "";
  position: absolute;
  left: 0;
  top: 0.5em;
  bottom: 0.5em;
  width: 2px;
  background: #ffb800;
}

.pit__no {
  flex: none;
  width: 1.8em;
  font-size: 0.72em;
  color: rgba(255, 255, 255, 0.5);
  font-variant-numeric: tabular-nums;
}

.pit__body {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 0.1em;
}

.pit__name {
  font-size: 0.82em;
  color: #e6e8ec;
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}

.pit.on .pit__name {
  color: #ffb800;
}

.pit__meta {
  font-size: 0.66em;
  color: rgba(255, 255, 255, 0.46);
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}

.pit__seen {
  flex: none;
  font-size: 0.64em;
  color: #ffb800;
}

.phint {
  position: absolute;
  left: 50%;
  bottom: 1.6em;
  transform: translateX(-50%);
  z-index: 3;
  padding: 0.45em 0.95em;
  border-radius: 99px;
  background: rgba(0, 0, 0, 0.5);
  border: 1px solid rgba(255, 255, 255, 0.16);
  color: rgba(255, 255, 255, 0.82);
  font-size: 0.72em;
  white-space: nowrap;
  animation: hintIn 0.3s var(--ease);
}

@keyframes hintIn {
  from {
    opacity: 0;
  }
  to {
    opacity: 1;
  }
}

/* 错误页 */
.err {
  position: absolute;
  inset: 0;
  display: flex;
  flex-direction: column;
  background: var(--d-bg);
  color: var(--d-text);
}

.err .pbar--top {
  position: relative;
  background: transparent;
  border-bottom: 1px solid var(--d-line);
}

.err .ptitle {
  color: var(--d-text);
}

.err .glass {
  background: var(--d-raised);
  border-color: var(--d-line);
  color: var(--d-text);
  backdrop-filter: none;
}

.err__body {
  flex: 1;
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: center;
  gap: 0.7em;
  padding: 1.5em 2em;
  text-align: center;
}

.err__badge {
  display: inline-block;
  padding: 0.25em 0.8em;
  border: 1px solid var(--d-accent);
  border-radius: 99px;
  color: var(--d-accent);
  font-size: 0.72em;
}

.err__title {
  font-size: 1.35em;
  font-weight: 700;
  color: var(--d-text);
  margin: 0;
}

.err__reason {
  max-width: 30em;
  font-size: 0.84em;
  line-height: 1.75;
  color: var(--d-soft);
}

.err__acts {
  display: flex;
  flex-wrap: wrap;
  justify-content: center;
  gap: 0.7em;
  margin-top: 0.4em;
}

.err__note {
  font-size: 0.72em;
  color: var(--d-muted);
}

.pbtn {
  display: inline-flex;
  align-items: center;
  justify-content: center;
  min-height: 2.6em;
  padding: 0 1.25em;
  border-radius: 99px;
  font-size: 0.82em;
  font-weight: 600;
  white-space: nowrap;
  transition: background-color 0.18s, color 0.18s, border-color 0.18s;
}

.pbtn--amber {
  background: var(--d-accent);
  color: var(--d-accent-ink);
}

.pbtn--amber:hover:not(:disabled) {
  background: var(--d-text);
  color: var(--d-bg);
}

.pbtn--amber:disabled {
  opacity: 0.55;
  cursor: default;
}

.pbtn--ghost {
  border: 1px solid var(--d-line);
  color: var(--d-text);
}

.pbtn--ghost:hover {
  border-color: var(--d-accent);
  color: var(--d-accent);
}

/* ===== 底部 Dock ===== */
.ddock {
  position: absolute;
  left: 50%;
  bottom: 0.95em;
  transform: translateX(-50%);
  z-index: 20;
  height: 3.6em;
  display: flex;
  align-items: center;
  gap: 0.15em;
  padding: 0 0.5em;
  border-radius: 99px;
  border: 1px solid rgba(255, 255, 255, 0.2);
  background: rgba(22, 24, 29, 0.72);
  backdrop-filter: blur(22px) saturate(1.5);
  -webkit-backdrop-filter: blur(22px) saturate(1.5);
  box-shadow: 0 0.8em 2.4em rgba(0, 0, 0, 0.45);
  animation: dockIn 0.3s var(--ease);
}

.demo-frame[data-theme='light'] .ddock {
  background: rgba(255, 255, 255, 0.78);
  border-color: rgba(14, 15, 18, 0.16);
  box-shadow: 0 0.8em 2.4em rgba(14, 15, 18, 0.16);
}

@keyframes dockIn {
  from {
    opacity: 0;
    transform: translate(-50%, 0.6em);
  }
  to {
    opacity: 1;
    transform: translate(-50%, 0);
  }
}

.ddock button {
  height: 100%;
  min-width: 3.7em;
  padding: 0 0.85em;
  display: inline-flex;
  flex-direction: column;
  align-items: center;
  justify-content: center;
  gap: 0.1em;
  color: var(--d-muted);
  font-size: 0.82em;
  line-height: 1.2;
  transition: color 0.18s;
}

.ddock button:hover {
  color: var(--d-text);
}

.ddock button svg {
  width: 1.35em;
  height: 1.35em;
  fill: none;
  stroke: currentColor;
  stroke-width: 1.7;
  stroke-linecap: round;
  stroke-linejoin: round;
  transition: transform 0.22s var(--ease);
}

.ddock button span {
  font-size: 0.78em;
  font-weight: 500;
  white-space: nowrap;
}

.ddock button.on {
  color: var(--d-accent);
}

.ddock button.on svg {
  transform: translateY(-1px) scale(1.08);
}

.ddock__back {
  flex-direction: row !important;
  gap: 0.45em !important;
  color: var(--d-text) !important;
  padding: 0 1.1em !important;
}

.ddock__back:hover {
  color: var(--d-accent) !important;
}

/* 导入弹层 */
.dsheet-wrap {
  position: absolute;
  inset: 0;
  z-index: 40;
  display: flex;
  align-items: flex-end;
  justify-content: center;
}

.dsheet-scrim {
  position: absolute;
  inset: 0;
  background: rgba(0, 0, 0, 0.5);
}

.dsheet {
  position: relative;
  width: min(26em, 88%);
  margin-bottom: 5.2em;
  padding: 1.15em 1.2em 1em;
  border-radius: 1.1em;
  background: var(--d-panel);
  border: 1px solid var(--d-line);
  box-shadow: 0 1.4em 3.2em rgba(0, 0, 0, 0.5);
  animation: screenIn 0.24s var(--ease);
}

.dsheet__title {
  font-size: 0.98em;
  font-weight: 700;
  color: var(--d-text);
}

.dsheet__desc {
  margin-top: 0.3em;
  font-size: 0.76em;
  color: var(--d-muted);
}

.dsheet__file {
  display: flex;
  align-items: center;
  gap: 0.85em;
  margin: 0.9em 0 1em;
  padding: 0.7em 0.85em;
  border: 1px solid var(--d-line);
  border-radius: 0.75em;
  background: var(--d-bg);
}

.dsheet__acts {
  display: flex;
  justify-content: flex-end;
  gap: 0.6em;
}

/* Toast */
.dtoast {
  position: absolute;
  left: 50%;
  bottom: 5.2em;
  transform: translateX(-50%);
  z-index: 60;
  max-width: 84%;
  padding: 0.5em 1.05em;
  border-radius: 99px;
  background: rgba(16, 17, 20, 0.86);
  border: 1px solid rgba(255, 255, 255, 0.16);
  color: #f4f5f7;
  font-size: 0.8em;
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
  pointer-events: none;
  animation: toastIn 0.2s var(--ease);
}

.dtoast--center {
  bottom: auto;
  top: 44%;
}

.dtoast--long {
  background: rgba(16, 17, 20, 0.78);
  border-color: rgba(255, 255, 255, 0.24);
  letter-spacing: 0.04em;
}

@keyframes toastIn {
  from {
    opacity: 0;
    transform: translate(-50%, 0.3em);
  }
  to {
    opacity: 1;
    transform: translate(-50%, 0);
  }
}

.demo-hint {
  display: flex;
  align-items: flex-start;
  gap: 10px;
  margin-top: 16px;
  font-size: 12.5px;
  line-height: 1.7;
  color: var(--muted);
}

.demo-hint__dot {
  flex: none;
  width: 7px;
  height: 7px;
  margin-top: 6px;
  border-radius: 50%;
  background: var(--amber);
}

@media (max-width: 719px) {
  .demo-frame {
    aspect-ratio: 3 / 3.95;
    border-radius: 20px;
  }

  .demo-ui {
    font-size: clamp(10.5px, 3.05cqw, 13px);
  }

  .dtoolbar {
    flex-wrap: wrap;
    row-gap: 0.35em;
    padding-block: 0.5em;
  }

  .dgrid {
    grid-template-columns: repeat(2, minmax(0, 1fr));
  }

  .ppanel {
    width: 64%;
  }
}
</style>
