import { MediaItem, MediaKind } from '../model/MediaItem';
import { sortMedia } from '../model/Sort';
import { normalizeSort } from '../common/Constants';
import { MediaScanner } from '../model/MediaScanner';
import { audio } from '@kit.AudioKit';
import { Prefs } from '../service/Prefs';
import { YLogger } from '../common/YLogger';

const TAG: string = 'LibraryVM';

// 需要跨进程保留的键：写入 AppStorage 的同时异步落盘（显式 preferences，避免强杀丢数据）
const PERSIST_KEYS: string[] = [
  'favorites', 'progressMap', 'recentMap', 'durationMap', 'finishedMap', 'externals', 'importFolders', 'hiddenUris'
];

// 全局库状态：AppStorage + PersistentStorage 持久化（主题/排序/收藏/进度/最近/外部索引）。
export class LibraryVM {
  // 工作目录迁移：老版本持久化过错误的值（例如 Download 根目录），
  // workDirVer < 2 时强制重新解析一次，之后才使用缓存（避免每次 rescan 都走 picker）。
  static async ensureWorkDir(): Promise<string> {
    const ver: number = AppStorage.get<number>('workDirVer') ?? 0;
    const cached: string = AppStorage.get<string>('workDirUri') ?? '';
    if (ver >= 2 && cached.length > 0) {
      // 重装/清除数据后 URI 授权会失效：先验证一次，失效则重新走 DOWNLOAD 模式拿新授权
      const accessible: boolean = await MediaScanner.checkAccess(cached);
      if (accessible) {
        return cached;
      }
      YLogger.warn(TAG + ': cached workDir not accessible, re-resolve');
    }
    const dir: string = await MediaScanner.resolveWorkDir();
    AppStorage.setOrCreate('workDirUri', dir);
    AppStorage.setOrCreate('workDirVer', 2);
    return dir;
  }

  // 重新扫描：工作目录（递归）+ 外部导入的文件 + 外部导入的文件夹（递归展开）。
  // 所有外部条目统一挂到工作目录下（parentUri = 工作目录），这样导入后立刻出现在首页。
  // 一次性迁移：早期「删除失败→软删除」把一些其实还在的文件也隐藏了，导致目录看起来是空的。
  // 升级后清空一次隐藏记录（之后的软删除照常生效）。
  private static migrateHidden(): void {
    const ver: number = AppStorage.get<number>('hiddenVer') ?? 0;
    if (ver < 2) {
      AppStorage.setOrCreate('hiddenUris', [] as string[]);
      AppStorage.setOrCreate('hiddenVer', 2);
      LibraryVM.persistKey('hiddenUris');
      Prefs.setString('hiddenVer', '2');
    }
  }

  static async rescan(): Promise<void> {
    LibraryVM.migrateHidden();
    try {
      // 覆盖安装会让 URI 授权失效：工作目录解析可能直接抛错。
      // 这里必须降级到缓存路径并继续处理外部导入，否则「导入成功但首页全空」。
      let dir: string = '';
      try {
        dir = await LibraryVM.ensureWorkDir();
      } catch (dirErr) {
        dir = AppStorage.get<string>('workDirUri') ?? '';
        YLogger.error(TAG + ' ensureWorkDir failed: ' + (dirErr as Error).message);
        AppStorage.setOrCreate('scanError', (dirErr as Error).message);
      }
      let items: MediaItem[] = [];
      if (dir.length > 0) {
        try {
          items = await MediaScanner.scan(dir);
        } catch (scanErr) {
          YLogger.error(TAG + ' scan work dir failed: ' + (scanErr as Error).message);
          AppStorage.setOrCreate('scanError', (scanErr as Error).message);
        }
      }

      const externals: string[] = AppStorage.get<string[]>('externals') ?? [];
      for (const uri of externals) {
        if (items.some((it: MediaItem) => it.uri === uri)) {
          continue;
        }
        const it: MediaItem | null = MediaScanner.itemFromUri(uri);
        if (it !== null) {
          it.parentUri = dir;
          items.push(it);
        }
      }

      const rawFolders: string[] = AppStorage.get<string[]>('importFolders') ?? [];
      // 安全清理：工作目录本身 / 它的祖先（如 Download）/ 它的子目录都不允许作为「导入文件夹」，
      // 否则首页会出现应用自己的工作目录，删除时还会连带删掉原始片源。
      const importFolders: string[] = rawFolders.filter((f: string) =>
        f !== dir && !dir.startsWith(f + '/') && !f.startsWith(dir + '/'));
      if (importFolders.length !== rawFolders.length) {
        AppStorage.setOrCreate('importFolders', importFolders);
        YLogger.warn(TAG + ' dropped ' + (rawFolders.length - importFolders.length) + ' unsafe import folders');
      }
      let revoked: number = 0;
      const validFolders: string[] = [];
      for (const fUri of importFolders) {
        await MediaScanner.persist(fUri);
        const ok: boolean = await MediaScanner.checkAccess(fUri);
        if (!ok) {
          // 只记录，不删除：扫描仍会尝试；只有真正扫不到内容时才提示
          revoked++;
        }
        validFolders.push(fUri);
        if (!items.some((it: MediaItem) => it.uri === fUri)) {
          const folder: MediaItem = MediaScanner.folderItem(fUri, MediaScanner.baseName(fUri), dir);
          await MediaScanner.fillStat(folder);
          items.push(folder);
        }
        try {
          const sub: MediaItem[] = await MediaScanner.scan(fUri);
          for (const s of sub) {
            if (!items.some((it: MediaItem) => it.uri === s.uri)) {
              items.push(s);
            }
          }
        } catch (err) {
          YLogger.warn(TAG + ' scan imported folder failed: ' + (err as Error).message);
        }
      }

      AppStorage.setOrCreate('library', items);
      AppStorage.setOrCreate('importRevoked', revoked);
      AppStorage.setOrCreate('scanError', '');
      // 扫描完成后统一通知各页面刷新：收藏 / 最近首次挂载时 library 往往还是空的，
      // 必须等 rescan 完成后再刷新一次，否则「收藏」会一直显示空。
      AppStorage.setOrCreate('refreshTick', (AppStorage.get<number>('refreshTick') ?? 0) + 1);
    } catch (err) {
      // 不要因为一次扫描失败就清空列表（会导致「导入成功但首页什么都没有」）
      YLogger.error(TAG + ' rescan failed: ' + (err as Error).message);
      AppStorage.setOrCreate('scanError', (err as Error).message);
    }
  }

  // 把指定键写盘（fire-and-forget，失败只记日志）
  static persistKey(key: string): void {
    try {
      const value: Object | undefined = AppStorage.get<Object>(key);
      if (value === undefined) {
        return;
      }
      Prefs.setString(key, JSON.stringify(value));
    } catch (err) {
      YLogger.warn(TAG + ' persist ' + key + ' failed: ' + (err as Error).message);
    }
  }

  // 软删除：只把条目移出索引（软连接），不动磁盘文件
  static hiddenUris(): string[] {
    return AppStorage.get<string[]>('hiddenUris') ?? [];
  }

  static hideUris(uris: string[]): void {
    const hidden: string[] = LibraryVM.hiddenUris().slice();
    for (const u of uris) {
      if (!hidden.includes(u)) {
        hidden.push(u);
      }
    }
    AppStorage.setOrCreate('hiddenUris', hidden);
    LibraryVM.persistKey('hiddenUris');
    AppStorage.setOrCreate('library', LibraryVM.library().filter((it: MediaItem) => !hidden.includes(it.uri)));
  }

  // 重新导入同样的文件时，必须解除之前的软删除隐藏，否则会「导入成功但列表看不到」
  static unhideUris(uris: string[]): void {
    if (uris.length === 0) {
      return;
    }
    const hidden: string[] = LibraryVM.hiddenUris();
    const next: string[] = hidden.filter((u: string) => !uris.includes(u));
    if (next.length !== hidden.length) {
      AppStorage.setOrCreate('hiddenUris', next);
      LibraryVM.persistKey('hiddenUris');
    }
  }

  static persistAll(): void {
    for (const key of PERSIST_KEYS) {
      LibraryVM.persistKey(key);
    }
  }

  // 启动时把落盘数据灌回 AppStorage（在 UI 渲染前调用，避免首屏空列表）
  static async hydrate(): Promise<void> {
    const arrays: string[] = ['favorites', 'externals', 'importFolders'];
    const maps: string[] = ['progressMap', 'recentMap', 'durationMap', 'finishedMap'];
    for (const key of arrays) {
      const raw: string = await Prefs.getString(key, '');
      if (raw.length > 0) {
        try {
          AppStorage.setOrCreate(key, JSON.parse(raw) as Object);
        } catch (err) {
          YLogger.warn(TAG + ' hydrate ' + key + ' failed');
        }
      }
    }
    for (const key of maps) {
      const raw: string = await Prefs.getString(key, '');
      if (raw.length > 0) {
        try {
          AppStorage.setOrCreate(key, JSON.parse(raw) as Object);
        } catch (err) {
          YLogger.warn(TAG + ' hydrate ' + key + ' failed');
        }
      }
    }
  }

  static library(): MediaItem[] {
    return AppStorage.get<MediaItem[]>('library') ?? [];
  }

  static childrenOf(dirUri: string): MediaItem[] {
    const mode: string = normalizeSort(AppStorage.get<string>('sortMode') ?? 'name');
    const recents: Record<string, number> = AppStorage.get<Record<string, number>>('recentMap') ?? {};
    const all: MediaItem[] = LibraryVM.library();
    const hidden: string[] = LibraryVM.hiddenUris();
    return sortMedia(all.filter((it: MediaItem) => it.parentUri === dirUri && !hidden.includes(it.uri)), mode, recents);
  }

  // 模糊搜索（只在当前目录范围内；不区分大小写，子串匹配）。
  static searchIn(dirUri: string, query: string, sortMode: string): MediaItem[] {
    const q: string = query.trim().toLowerCase();
    const recents: Record<string, number> = AppStorage.get<Record<string, number>>('recentMap') ?? {};
    const all: MediaItem[] = LibraryVM.library().filter((it: MediaItem) => it.parentUri === dirUri);
    const hidden: string[] = LibraryVM.hiddenUris();
    const visible: MediaItem[] = all.filter((it: MediaItem) => !hidden.includes(it.uri));
    const filtered: MediaItem[] = q.length === 0
      ? visible
      : visible.filter((it: MediaItem) => it.name.toLowerCase().includes(q));
    return sortMedia(filtered, normalizeSort(sortMode), recents);
  }

  static rootUri(): string {
    return AppStorage.get<string>('workDirUri') ?? '';
  }

  static rootName(): string {
    const uri: string = LibraryVM.rootUri();
    return uri.length > 0 ? MediaScanner.baseName(uri) : 'YPlayer';
  }

  // 收藏（本地星标、零账号）
  static favorites(): string[] {
    return AppStorage.get<string[]>('favorites') ?? [];
  }

  static isFavorite(uri: string): boolean {
    return LibraryVM.favorites().includes(uri);
  }

  static toggleFavorite(uri: string): void {
    // 必须复制后再赋值：直接 push 原数组再 setOrCreate 同一个引用，PersistentStorage 感知不到变化
    const favs: string[] = LibraryVM.favorites().slice();
    const idx: number = favs.indexOf(uri);
    if (idx >= 0) {
      favs.splice(idx, 1);
    } else {
      favs.push(uri);
    }
    AppStorage.setOrCreate('favorites', favs);
    LibraryVM.persistKey('favorites');
  }

  // 批量收藏（多选 → 底部「收藏」）
  static addFavorites(uris: string[]): number {
    const favs: string[] = LibraryVM.favorites().slice();
    let added: number = 0;
    for (const uri of uris) {
      if (!favs.includes(uri)) {
        favs.push(uri);
        added++;
      }
    }
    AppStorage.setOrCreate('favorites', favs);
    LibraryVM.persistKey('favorites');
    return added;
  }

  static favoriteItems(): MediaItem[] {
    const mode: string = normalizeSort(AppStorage.get<string>('sortMode') ?? 'name');
    const recents: Record<string, number> = AppStorage.get<Record<string, number>>('recentMap') ?? {};
    const favs: string[] = LibraryVM.favorites();
    return sortMedia(LibraryVM.library().filter((it: MediaItem) => favs.includes(it.uri)), mode, recents);
  }

  // 删除后的本地状态清理：外部索引 / 导入文件夹 / 收藏 / 进度 / 最近。
  static forgetUris(uris: string[]): void {
    if (uris.length === 0) {
      return;
    }
    const set: Set<string> = new Set<string>(uris);
    const externals: string[] = (AppStorage.get<string[]>('externals') ?? []).filter((u: string) => !set.has(u));
    AppStorage.setOrCreate('externals', externals);
    const folders: string[] = (AppStorage.get<string[]>('importFolders') ?? []).filter((u: string) => !set.has(u));
    AppStorage.setOrCreate('importFolders', folders);
    const favs: string[] = (AppStorage.get<string[]>('favorites') ?? []).filter((u: string) => !set.has(u));
    AppStorage.setOrCreate('favorites', favs);
    const progress: Record<string, number> = AppStorage.get<Record<string, number>>('progressMap') ?? {};
    const recent: Record<string, number> = AppStorage.get<Record<string, number>>('recentMap') ?? {};
    // ArkTS 不支持 delete 运算符：重建两个字典
    const nextProgress: Record<string, number> = {};
    for (const k of Object.keys(progress)) {
      if (!set.has(k)) {
        nextProgress[k] = progress[k];
      }
    }
    const nextRecent: Record<string, number> = {};
    for (const k of Object.keys(recent)) {
      if (!set.has(k)) {
        nextRecent[k] = recent[k];
      }
    }
    AppStorage.setOrCreate('progressMap', nextProgress);
    AppStorage.setOrCreate('recentMap', nextRecent);
    LibraryVM.persistKey('progressMap');
    LibraryVM.persistKey('recentMap');
    LibraryVM.persistKey('favorites');
    LibraryVM.persistKey('externals');
    LibraryVM.persistKey('importFolders');
    AppStorage.setOrCreate('library', LibraryVM.library().filter((it: MediaItem) => !set.has(it.uri)));
  }

  // 最近（按最近播放时间倒序）
  static recordPlay(uri: string): void {
    const src: Record<string, number> = AppStorage.get<Record<string, number>>('recentMap') ?? {};
    const map: Record<string, number> = {};
    for (const k of Object.keys(src)) {
      map[k] = src[k];
    }
    map[uri] = Date.now();
    AppStorage.setOrCreate('recentMap', map);
    LibraryVM.persistKey('recentMap');
  }

  static recentItems(): MediaItem[] {
    const map: Record<string, number> = AppStorage.get<Record<string, number>>('recentMap') ?? {};
    const uris: string[] = Object.keys(map).sort((a: string, b: string) => map[b] - map[a]);
    const out: MediaItem[] = [];
    for (const uri of uris) {
      const it = LibraryVM.library().find((m: MediaItem) => m.uri === uri);
      if (it) {
        out.push(it);
      }
    }
    return out;
  }

  // 播放进度持久化（D4）
  static progressOf(uri: string): number {
    const map: Record<string, number> = AppStorage.get<Record<string, number>>('progressMap') ?? {};
    return map[uri] ?? 0;
  }

  static saveProgress(uri: string, ms: number): void {
    const src: Record<string, number> = AppStorage.get<Record<string, number>>('progressMap') ?? {};
    const map: Record<string, number> = {};
    for (const k of Object.keys(src)) {
      map[k] = src[k];
    }
    map[uri] = ms;
    AppStorage.setOrCreate('progressMap', map);
    LibraryVM.persistKey('progressMap');
  }

  // 片长（用于进度条与「已看完」判定）
  static saveDuration(uri: string, ms: number): void {
    if (ms <= 0) {
      return;
    }
    const src: Record<string, number> = AppStorage.get<Record<string, number>>('durationMap') ?? {};
    const map: Record<string, number> = {};
    for (const k of Object.keys(src)) {
      map[k] = src[k];
    }
    map[uri] = ms;
    AppStorage.setOrCreate('durationMap', map);
    LibraryVM.persistKey('durationMap');
  }

  static durationOf(uri: string): number {
    const map: Record<string, number> = AppStorage.get<Record<string, number>>('durationMap') ?? {};
    return map[uri] ?? 0;
  }

  static markFinished(uri: string, finished: boolean): void {
    const src: Record<string, boolean> = AppStorage.get<Record<string, boolean>>('finishedMap') ?? {};
    const map: Record<string, boolean> = {};
    for (const k of Object.keys(src)) {
      map[k] = src[k];
    }
    if (finished) {
      map[uri] = true;
    } else {
      map[uri] = false;
    }
    AppStorage.setOrCreate('finishedMap', map);
    LibraryVM.persistKey('finishedMap');
  }

  static isFinished(uri: string): boolean {
    const map: Record<string, boolean> = AppStorage.get<Record<string, boolean>>('finishedMap') ?? {};
    return map[uri] === true;
  }

  static continueRecord(): MediaItem | null {
    const recents: MediaItem[] = LibraryVM.recentItems();
    if (recents.length === 0) {
      return null;
    }
    const first: MediaItem = recents[0];
    if (LibraryVM.progressOf(first.uri) <= 0) {
      return null;
    }
    return first;
  }

  // 应用音量（D5）：AudioVolumeManager.setAppVolumePercentage（0~100，APP 内独立音量）。
  static async setAppVolume(percentage: number): Promise<void> {
    AppStorage.setOrCreate('appVolume', percentage);
    try {
      const mgr = audio.getAudioManager().getVolumeManager();
      await mgr.setAppVolumePercentage(percentage);
    } catch (err) {
      YLogger.warn('app volume failed: ' + (err as Error).message);
    }
  }
}