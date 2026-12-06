import { MediaItem, MediaKind, MediaOrigin } from '../model/MediaItem';
import { sortMedia } from '../model/Sort';
import { DEFAULT_DIR_LABEL, normalizeSort } from '../common/Constants';
import { MediaScanner } from '../model/MediaScanner';
import { Prefs } from '../service/Prefs';
import { YLogger } from '../common/YLogger';

const TAG: string = 'LibraryVM';

// 需要跨进程保留的键：统一走显式 preferences（Prefs），不再使用 PersistentStorage。
// 启动时由 hydrate() 灌回 AppStorage；写入策略见 persistKey() 的 immediate 参数。
const PERSIST_KEYS: string[] = [
  'favorites', 'progressMap', 'recentMap', 'durationMap', 'finishedMap', 'externals', 'importFolders',
  'hiddenUris', 'sessionOnlyUris', 'workDirUri', 'workDirVer'
];

// 最近列表上限：避免 recentMap 无界增长（N-P2-3）
const MAX_RECENT: number = 200;
// 播放进度/片长等高频小状态的合并落盘间隔（N-P2-3）
const FLUSH_DELAY_MS: number = 2000;

export interface Playlist {
  items: MediaItem[];
  index: number;
}

// 全局库状态：AppStorage 作为 UI 单一数据源，Prefs 作为唯一持久化通道。
export class LibraryVM {
  // 并发合并：首页 / 设置页 / 删除后可能同时触发 rescan，只跑一次（P1-18）
  private static inflight: Promise<void> | null = null;
  // 查询索引：library 引用变化时重建，childrenOf / favoriteItems / recentItems 不再 O(n·m)（N-P2-4）
  private static indexRef: MediaItem[] | null = null;
  private static byUri: Map<string, MediaItem> = new Map();
  private static byParent: Map<string, MediaItem[]> = new Map();
  // 高频小状态合并落盘（N-P2-3）
  private static pendingKeys: Set<string> = new Set();
  private static flushTimer: number = -1;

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
    LibraryVM.persistKey('workDirUri');
    LibraryVM.persistKey('workDirVer');
    return dir;
  }

  // 一次性迁移：早期「删除失败→软删除」把一些其实还在的文件也隐藏了，导致目录看起来是空的。
  // 但旧实现会在 ver<2 时**清空 hiddenUris**，如果 hiddenVer 那次写盘失败，重启后会把用户刚做的
  // 「从列表移除」一起清掉，表现就是「删除后重启又出现」。
  // 现在只升级版本号，绝不自动清空；旧记录由设置页「已移除的条目」手动恢复/清空。
  private static migrateHidden(): void {
    const ver: number = AppStorage.get<number>('hiddenVer') ?? 0;
    if (ver < 2) {
      AppStorage.setOrCreate('hiddenVer', 2);
      Prefs.setString('hiddenVer', '2');
      YLogger.info(TAG + ': hiddenVer upgraded to 2, hiddenUris preserved');
    }
  }

  // 软删除状态是「用户明确的移出索引」，必须在提示成功前落盘；否则强杀/重启会回滚。
  static async flushHidden(): Promise<void> {
    const hidden: string[] = LibraryVM.hiddenUris();
    await Prefs.setString('hiddenUris', JSON.stringify(hidden));
    await Prefs.setString('hiddenVer', '2');
    AppStorage.setOrCreate('hiddenVer', 2);
  }

  private static delay(ms: number): Promise<void> {
    return new Promise<void>((resolve: () => void) => {
      setTimeout(resolve, ms);
    });
  }

  // force=true：导入完成后即使已有扫描在跑，也要等它结束再完整扫一次。
  // 否则 await 到的是「导入开始前」的旧扫描结果，界面会继续显示 unavailable。
  static rescan(force: boolean = false): Promise<void> {
    if (LibraryVM.inflight !== null) {
      if (!force) {
        return LibraryVM.inflight;
      }
      const running: Promise<void> = LibraryVM.inflight;
      return running.catch(() => {}).then(() => LibraryVM.rescan());
    }
    const p: Promise<void> = LibraryVM.doRescan();
    LibraryVM.inflight = p;
    p.then(() => {
      if (LibraryVM.inflight === p) {
        LibraryVM.inflight = null;
      }
    }).catch(() => {
      if (LibraryVM.inflight === p) {
        LibraryVM.inflight = null;
      }
    });
    return p;
  }

  private static async doRescan(): Promise<void> {
    // 隐私同意前绝不扫描用户目录（P0-7 的纵深防御：即使某个入口漏了 await，也不会读文件）
    if (!(AppStorage.get<boolean>('privacyAccepted') ?? false)) {
      return;
    }
    LibraryVM.migrateHidden();
    // 旧状态归一：父目录优先。清掉已被父导入目录覆盖的子目录，以及同一文件的 externals 重复项。
    const rawFolders: string[] = AppStorage.get<string[]>('importFolders') ?? [];
    const normFolders: string[] = rawFolders.filter((f: string) =>
      !rawFolders.some((g: string) => g !== f && f.startsWith(g + '/')));
    if (normFolders.length !== rawFolders.length) {
      AppStorage.setOrCreate('importFolders', normFolders);
      LibraryVM.persistKey('importFolders');
      YLogger.warn(TAG + ' normalize importFolders: ' + rawFolders.length + ' -> ' + normFolders.length);
    }
    const rawExternals: string[] = AppStorage.get<string[]>('externals') ?? [];
    const normExternals: string[] = rawExternals.filter((u: string) =>
      !normFolders.some((f: string) => u === f || u.startsWith(f + '/')));
    if (normExternals.length !== rawExternals.length) {
      AppStorage.setOrCreate('externals', normExternals);
      LibraryVM.persistKey('externals');
      YLogger.warn(TAG + ' normalize externals: ' + rawExternals.length + ' -> ' + normExternals.length);
    }
    const prev: MediaItem[] = LibraryVM.library();
    let scanFailed: boolean = false;
    let errorMsg: string = '';
    try {
      // 覆盖安装会让 URI 授权失效：工作目录解析可能直接抛错。
      // 这里必须降级到缓存路径并继续处理外部导入，否则「导入成功但首页全空」。
      let dir: string = '';
      try {
        dir = await LibraryVM.ensureWorkDir();
      } catch (dirErr) {
        dir = AppStorage.get<string>('workDirUri') ?? '';
        errorMsg = (dirErr as Error).message;
        scanFailed = true;
        YLogger.error(TAG + ' ensureWorkDir failed: ' + errorMsg);
      }
      let items: MediaItem[] = [];
      let truncatedTotal: number = 0;
      if (dir.length > 0) {
        try {
          items = await MediaScanner.scan(dir, MediaOrigin.Work);
          truncatedTotal += MediaScanner.lastTruncated;
        } catch (scanErr) {
          errorMsg = (scanErr as Error).message;
          scanFailed = true;
          YLogger.error(TAG + ' scan work dir failed: ' + errorMsg);
        }
      }

      const externals: string[] = AppStorage.get<string[]>('externals') ?? [];
      const sessionOnly: string[] = AppStorage.get<string[]>('sessionOnlyUris') ?? [];
      let revoked: number = 0;
      for (const uri of externals) {
        // 已移出的条目保留外部登记（便于恢复），但 rescan 不再读取/扫描它（R3-P2-1）
        if (LibraryVM.isHidden(uri)) {
          continue;
        }
        // 只跳过「同一位置」的重复项：同一个文件既从文件夹导入、又从首页直接导入时，
        // 两处应各自保留（URI 相同、parentUri 不同），否则会出现某个目录内文件消失。
        if (items.some((it: MediaItem) => it.uri === uri && it.parentUri === dir)) {
          continue;
        }
        const it: MediaItem | null = MediaScanner.itemFromUri(uri);
        if (it === null) {
          continue;
        }
        // 先激活持久化授权（必要时才 persist），再用与扫描相同的访问路径校验；
        // 仍失败才标记「授权已失效」，不要直接消失（杀进程/清数据都需可恢复）
        const granted: boolean = await MediaScanner.ensurePermission(uri);
        let accessible: boolean = await MediaScanner.checkAccess(uri);
        if (!accessible) {
          await LibraryVM.delay(160);
          accessible = await MediaScanner.checkAccess(uri);
        }
        if (!accessible) {
          revoked++;
          it.unavailable = true;
          YLogger.warn(TAG + ' external unavailable: granted=' + granted + ', ' + MediaScanner.safeUri(uri));
        }
        it.parentUri = dir;
        it.transient = sessionOnly.includes(uri);
        // 外部导入的单个文件也要 stat，否则列表里「MP4 · 」没有大小/日期（P1-6）
        await MediaScanner.fillStat(it);
        items.push(it);
      }

      const rawImport: string[] = AppStorage.get<string[]>('importFolders') ?? [];
      // 安全清理：工作目录本身 / 它的祖先（如 Download）/ 它的子目录都不允许作为「导入文件夹」，
      // 否则首页会出现应用自己的工作目录，删除时还会连带删掉原始片源。
      const importFolders: string[] = rawImport.filter((f: string) =>
        f !== dir && !dir.startsWith(f + '/') && !f.startsWith(dir + '/'));
      if (importFolders.length !== rawImport.length) {
        AppStorage.setOrCreate('importFolders', importFolders);
        YLogger.warn(TAG + ' dropped ' + (rawImport.length - importFolders.length) + ' unsafe import folders');
      }
      for (const fUri of importFolders) {
        // 已移出的目录保留登记，但不再递归扫描（恢复时再扫；R3-P2-1 / N-P2-1）
        if (LibraryVM.isHidden(fUri)) {
          continue;
        }
        // 关键：应用重启后持久化授权需要重新 activate，只 persist 不会让授权生效。
        // 重复 persist 还可能把策略留在未激活状态，所以这里走 activate 优先的 ensurePermission。
        const granted: boolean = await MediaScanner.ensurePermission(fUri);
        let ok: boolean = await MediaScanner.checkAccess(fUri);
        if (!ok) {
          await LibraryVM.delay(160);
          ok = await MediaScanner.checkAccess(fUri);
        }
        YLogger.info(TAG + ' import folder access: granted=' + granted + ', ok=' + ok + ', ' +
          MediaScanner.safeUri(fUri));
        const folder: MediaItem = MediaScanner.folderItem(fUri, MediaScanner.baseName(fUri), dir, MediaOrigin.External);
        folder.transient = sessionOnly.includes(fUri);
        folder.unavailable = !ok;
        await MediaScanner.fillStat(folder);
        if (!items.some((it: MediaItem) => it.uri === fUri)) {
          items.push(folder);
        }
        if (!ok) {
          // 保留条目但标记失效：点按引导重新导入；避免「杀进程后目录凭空消失」
          revoked++;
          YLogger.warn(TAG + ' import folder unavailable: ' + MediaScanner.safeUri(fUri));
          continue;
        }
        try {
          const sub: MediaItem[] = await MediaScanner.scan(fUri, MediaOrigin.External);
          truncatedTotal += MediaScanner.lastTruncated;
          for (const s of sub) {
            s.transient = sessionOnly.includes(s.uri) || sessionOnly.includes(fUri);
            // 按 URI + parentUri 去重：同一文件既在导入目录里、又从首页直接导入时，
            // 两处都要保留，否则先加入的一处会把另一处挤掉。
            if (!items.some((it: MediaItem) => it.uri === s.uri && it.parentUri === s.parentUri)) {
              items.push(s);
            }
          }
        } catch (err) {
          YLogger.warn(TAG + ' scan imported folder failed: ' + (err as Error).message);
        }
      }

      if (scanFailed) {
        // 扫描失败时保留上一次 library（只更新扫描错误），否则工作目录条目会从界面消失（P1-18）
        for (const it of prev) {
          if (!items.some((s: MediaItem) => s.uri === it.uri)) {
            items.push(it);
          }
        }
      }

      // 隐藏条目不再进入 library：首页/收藏/最近三处统一消失，重扫也不会「复活」（R3-P2-1）
      items = items.filter((it: MediaItem) => !LibraryVM.isHidden(it.uri));
      AppStorage.setOrCreate('scanTruncated', truncatedTotal);
      LibraryVM.setLibrary(items);
      AppStorage.setOrCreate('importRevoked', revoked);
      if (scanFailed) {
        AppStorage.setOrCreate('scanError', errorMsg.length > 0 ? errorMsg : '扫描失败');
      } else {
        // 失败时不要清空错误：否则首页读到的永远是空串（P1-4）
        AppStorage.setOrCreate('scanError', '');
      }
      // 扫描完成后统一通知各页面刷新：收藏 / 最近首次挂载时 library 往往还是空的，
      // 必须等 rescan 完成后再刷新一次，否则「收藏」会一直显示空。
      AppStorage.setOrCreate('refreshTick', (AppStorage.get<number>('refreshTick') ?? 0) + 1);
    } catch (err) {
      // 不要因为一次扫描失败就清空列表（会导致「导入成功但首页什么都没有」）
      YLogger.error(TAG + ' rescan failed: ' + (err as Error).message);
      AppStorage.setOrCreate('scanError', (err as Error).message);
      AppStorage.setOrCreate('refreshTick', (AppStorage.get<number>('refreshTick') ?? 0) + 1);
    }
  }

  // ---------------- 持久化 ----------------

  // immediate=true：结构变更（导入/移出/删除）立即落盘；
  // immediate=false：进度/片长/最近等高频状态合并 2s 再落盘，退后台由 persistAll 强制 flush（N-P2-3）。
  static persistKey(key: string, immediate: boolean = true): void {
    try {
      if (immediate) {
        const value: Object | undefined = AppStorage.get<Object>(key);
        if (value === undefined) {
          return;
        }
        Prefs.setString(key, JSON.stringify(value));
        return;
      }
      LibraryVM.pendingKeys.add(key);
      if (LibraryVM.flushTimer >= 0) {
        return;
      }
      LibraryVM.flushTimer = setTimeout(() => {
        LibraryVM.flushPending().catch(() => {});
      }, FLUSH_DELAY_MS);
    } catch (err) {
      YLogger.warn(TAG + ' persist ' + key + ' failed: ' + (err as Error).message);
    }
  }

  private static async flushPending(): Promise<void> {
    if (LibraryVM.flushTimer >= 0) {
      clearTimeout(LibraryVM.flushTimer);
      LibraryVM.flushTimer = -1;
    }
    if (LibraryVM.pendingKeys.size === 0) {
      return;
    }
    // 先快照再逐个删除：等待磁盘写入期间新产生的 key 不能被 clear 掉（否则丢一次进度）
    const keys: string[] = [];
    for (const key of LibraryVM.pendingKeys) {
      keys.push(key);
    }
    for (const key of keys) {
      const value: Object | undefined = AppStorage.get<Object>(key);
      if (value !== undefined) {
        await Prefs.setStringBuffered(key, JSON.stringify(value));
      }
      LibraryVM.pendingKeys.delete(key);
    }
    await Prefs.flush();
    if (LibraryVM.pendingKeys.size > 0 && LibraryVM.flushTimer < 0) {
      LibraryVM.flushTimer = setTimeout(() => {
        LibraryVM.flushPending().catch(() => {});
      }, FLUSH_DELAY_MS);
    }
  }

  // 退后台/销毁前强制落盘：先取消 debounce 定时器，再逐键立即写（含 pending 中的最新值）
  static persistAll(): void {
    if (LibraryVM.flushTimer >= 0) {
      clearTimeout(LibraryVM.flushTimer);
      LibraryVM.flushTimer = -1;
    }
    LibraryVM.pendingKeys.clear();
    for (const key of PERSIST_KEYS) {
      const value: Object | undefined = AppStorage.get<Object>(key);
      if (value !== undefined) {
        Prefs.setString(key, JSON.stringify(value));
      }
    }
    // hiddenVer 是裸字符串（不是 JSON），单独落盘，保证软删除版本状态不丢
    Prefs.setString('hiddenVer', '2');
  }

  // 启动时把落盘数据灌回 AppStorage（在 UI 渲染前调用，避免首屏空列表）
  static async hydrate(): Promise<void> {
    for (const key of PERSIST_KEYS) {
      const raw: string = await Prefs.getString(key, '');
      if (raw.length > 0) {
        try {
          AppStorage.setOrCreate(key, JSON.parse(raw) as Object);
        } catch (err) {
          YLogger.warn(TAG + ' hydrate ' + key + ' failed');
        }
      }
    }
    // 旧版本可能存下超长最近列表：启动时收敛一次（N-P2-3）
    const recent: Record<string, number> = AppStorage.get<Record<string, number>>('recentMap') ?? {};
    if (Object.keys(recent).length > MAX_RECENT) {
      AppStorage.setOrCreate('recentMap', LibraryVM.trimRecent(recent));
      LibraryVM.persistKey('recentMap');
    }
  }

  // ---------------- 索引与查询 ----------------

  private static ensureIndex(): void {
    const all: MediaItem[] = AppStorage.get<MediaItem[]>('library') ?? [];
    if (LibraryVM.indexRef === all) {
      return;
    }
    LibraryVM.indexRef = all;
    const byUri: Map<string, MediaItem> = new Map();
    const byParent: Map<string, MediaItem[]> = new Map();
    for (const it of all) {
      byUri.set(it.uri, it);
      const list: MediaItem[] | undefined = byParent.get(it.parentUri);
      if (list === undefined) {
        byParent.set(it.parentUri, [it]);
      } else {
        list.push(it);
      }
    }
    LibraryVM.byUri = byUri;
    LibraryVM.byParent = byParent;
  }

  private static setLibrary(items: MediaItem[]): void {
    AppStorage.setOrCreate('library', items);
    LibraryVM.indexRef = null;
  }

  static library(): MediaItem[] {
    LibraryVM.ensureIndex();
    return LibraryVM.indexRef ?? [];
  }

  static childrenOf(dirUri: string): MediaItem[] {
    LibraryVM.ensureIndex();
    const mode: string = normalizeSort(AppStorage.get<string>('sortMode') ?? 'name');
    const recents: Record<string, number> = AppStorage.get<Record<string, number>>('recentMap') ?? {};
    const dirItems: MediaItem[] = LibraryVM.byParent.get(dirUri) ?? [];
    return sortMedia(dirItems.filter((it: MediaItem) => !LibraryVM.isHidden(it.uri)), mode, recents);
  }

  static rootUri(): string {
    return AppStorage.get<string>('workDirUri') ?? '';
  }

  // 设置页/空态展示用：设备实际解析到的目录名（部分设备的 DOWNLOAD 模式返回应用专属目录）
  static rootLabel(): string {
    const uri: string = LibraryVM.rootUri();
    if (uri.length === 0) {
      return DEFAULT_DIR_LABEL;
    }
    const name: string = MediaScanner.baseName(uri);
    return name.length > 0 ? 'Download/' + name : DEFAULT_DIR_LABEL;
  }

  // ---------------- 收藏 / 最近 / 进度 ----------------

  static favorites(): string[] {
    return AppStorage.get<string[]>('favorites') ?? [];
  }

  static isFavorite(uri: string): boolean {
    return LibraryVM.favorites().includes(uri);
  }

  static toggleFavorite(uri: string): void {
    // 必须复制后再赋值：直接 push 原数组再 setOrCreate 同一个引用，依赖引用相等的状态可能感知不到变化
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
    LibraryVM.ensureIndex();
    const mode: string = normalizeSort(AppStorage.get<string>('sortMode') ?? 'name');
    const recents: Record<string, number> = AppStorage.get<Record<string, number>>('recentMap') ?? {};
    const favSet: Set<string> = new Set(LibraryVM.favorites());
    return sortMedia(LibraryVM.library().filter((it: MediaItem) =>
      favSet.has(it.uri) && !LibraryVM.isHidden(it.uri)), mode, recents);
  }

  // URI 是否等于前缀本身或位于该前缀之下（删除目录后清理子项用）
  private static under(uri: string, prefixes: string[]): boolean {
    for (const p of prefixes) {
      if (uri === p || uri.startsWith(p + '/')) {
        return true;
      }
    }
    return false;
  }

  // 删除后的本地状态清理：外部索引 / 导入文件夹 / 收藏 / 进度 / 最近。
  // 目录需要按前缀清理后代，否则删掉目录后子文件的收藏/进度/最近记录会残留（P1-15）。
  // 注意：这是「真实删除」路径；软删除（从列表移除）只写 hiddenUris，保留历史（N-P1-4）。
  static forgetUris(uris: string[]): void {
    if (uris.length === 0) {
      return;
    }
    const set: Set<string> = new Set<string>(uris);
    const externals: string[] = (AppStorage.get<string[]>('externals') ?? [])
      .filter((u: string) => !set.has(u) && !LibraryVM.under(u, uris));
    AppStorage.setOrCreate('externals', externals);
    const folders: string[] = (AppStorage.get<string[]>('importFolders') ?? [])
      .filter((u: string) => !set.has(u) && !LibraryVM.under(u, uris));
    AppStorage.setOrCreate('importFolders', folders);
    const sessionOnly: string[] = (AppStorage.get<string[]>('sessionOnlyUris') ?? [])
      .filter((u: string) => !set.has(u) && !LibraryVM.under(u, uris));
    AppStorage.setOrCreate('sessionOnlyUris', sessionOnly);
    const hidden: string[] = (AppStorage.get<string[]>('hiddenUris') ?? [])
      .filter((u: string) => !LibraryVM.under(u, uris));
    AppStorage.setOrCreate('hiddenUris', hidden);
    const favs: string[] = (AppStorage.get<string[]>('favorites') ?? []).filter((u: string) => !LibraryVM.under(u, uris));
    AppStorage.setOrCreate('favorites', favs);
    const progress: Record<string, number> = AppStorage.get<Record<string, number>>('progressMap') ?? {};
    const recent: Record<string, number> = AppStorage.get<Record<string, number>>('recentMap') ?? {};
    const durations: Record<string, number> = AppStorage.get<Record<string, number>>('durationMap') ?? {};
    const finished: Record<string, boolean> = AppStorage.get<Record<string, boolean>>('finishedMap') ?? {};
    // ArkTS 不支持 delete 运算符：重建字典
    const nextProgress: Record<string, number> = {};
    for (const k of Object.keys(progress)) {
      if (!LibraryVM.under(k, uris)) {
        nextProgress[k] = progress[k];
      }
    }
    const nextRecent: Record<string, number> = {};
    for (const k of Object.keys(recent)) {
      if (!LibraryVM.under(k, uris)) {
        nextRecent[k] = recent[k];
      }
    }
    const nextDurations: Record<string, number> = {};
    for (const k of Object.keys(durations)) {
      if (!LibraryVM.under(k, uris)) {
        nextDurations[k] = durations[k];
      }
    }
    const nextFinished: Record<string, boolean> = {};
    for (const k of Object.keys(finished)) {
      if (!LibraryVM.under(k, uris)) {
        nextFinished[k] = finished[k];
      }
    }
    AppStorage.setOrCreate('progressMap', nextProgress);
    AppStorage.setOrCreate('recentMap', nextRecent);
    AppStorage.setOrCreate('durationMap', nextDurations);
    AppStorage.setOrCreate('finishedMap', nextFinished);
    LibraryVM.persistKey('progressMap');
    LibraryVM.persistKey('recentMap');
    LibraryVM.persistKey('durationMap');
    LibraryVM.persistKey('finishedMap');
    LibraryVM.persistKey('favorites');
    LibraryVM.persistKey('externals');
    LibraryVM.persistKey('importFolders');
    LibraryVM.persistKey('sessionOnlyUris');
    LibraryVM.persistKey('hiddenUris');
    LibraryVM.setLibrary(LibraryVM.library().filter((it: MediaItem) => !LibraryVM.under(it.uri, uris)));
  }

  // ---------------- 软删除 / 恢复 ----------------

  // 软删除：只把条目移出索引（软连接），不动磁盘文件，也不清理收藏/进度（N-P1-4）。
  static hiddenUris(): string[] {
    return AppStorage.get<string[]>('hiddenUris') ?? [];
  }

  // 自身或祖先被隐藏：用于列表过滤、最近/收藏、可达性判断（R3-P2-1）
  static isHidden(uri: string): boolean {
    const hidden: string[] = LibraryVM.hiddenUris();
    for (const h of hidden) {
      if (uri === h || uri.startsWith(h + '/')) {
        return true;
      }
    }
    return false;
  }

  static hideUris(uris: string[]): void {
    // 确保 hiddenVer 已升级：避免下次启动 migrateHidden 误判（虽然已不再清空，版本号仍要一致）
    LibraryVM.migrateHidden();
    const hidden: string[] = LibraryVM.hiddenUris().slice();
    for (const u of uris) {
      if (!hidden.includes(u)) {
        hidden.push(u);
      }
    }
    AppStorage.setOrCreate('hiddenUris', hidden);
    LibraryVM.persistKey('hiddenUris');
    YLogger.info(TAG + ': hidden ' + uris.length + ' items, total hidden=' + hidden.length);
    LibraryVM.setLibrary(LibraryVM.library().filter((it: MediaItem) => !LibraryVM.isHidden(it.uri)));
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

  // 重新导入文件夹：目录自身及其所有后代都要解除隐藏（N-P1-4 / R3-P2-1）
  static unhideUnder(prefixes: string[]): void {
    if (prefixes.length === 0) {
      return;
    }
    const hidden: string[] = LibraryVM.hiddenUris();
    const next: string[] = hidden.filter((u: string) => !LibraryVM.under(u, prefixes));
    if (next.length !== hidden.length) {
      AppStorage.setOrCreate('hiddenUris', next);
      LibraryVM.persistKey('hiddenUris');
    }
  }

  // 设置页「已移除的条目」：恢复隐藏记录；外部条目重新激活授权后完整重扫。
  static async restoreHidden(uris: string[]): Promise<number> {
    if (uris.length === 0) {
      return 0;
    }
    LibraryVM.unhideUnder(uris);
    await LibraryVM.flushHidden();
    const externals: string[] = AppStorage.get<string[]>('externals') ?? [];
    const folders: string[] = AppStorage.get<string[]>('importFolders') ?? [];
    for (const u of uris) {
      if (externals.includes(u) || folders.includes(u)) {
        const ok: boolean = await MediaScanner.ensurePermission(u);
        if (!ok) {
          YLogger.warn(TAG + ' restore access failed, will mark unavailable: ' + MediaScanner.safeUri(u));
        }
      }
    }
    await LibraryVM.rescan(true);
    return LibraryVM.library().filter((it: MediaItem) => LibraryVM.under(it.uri, uris)).length;
  }

  static async clearHidden(): Promise<void> {
    if (LibraryVM.hiddenUris().length === 0) {
      return;
    }
    AppStorage.setOrCreate('hiddenUris', [] as string[]);
    await LibraryVM.flushHidden();
    await LibraryVM.rescan(true);
  }

  // ---------------- 播放列表 / 最近 / 进度 ----------------

  // 连播列表统一入口：首页、最近、收藏、接续共用，避免第三处再写错（N-P1-1）
  static playlistOf(item: MediaItem): Playlist {
    const videos: MediaItem[] = LibraryVM.childrenOf(item.parentUri)
      .filter((it: MediaItem) => it.kind === MediaKind.Video);
    let index: number = videos.findIndex((v: MediaItem) => v.uri === item.uri);
    if (index < 0) {
      videos.unshift(item);
      index = 0;
    }
    return { items: videos, index: index };
  }

  // 续播点：已看完的条目默认从头重看，避免从片尾起播后立刻再次触发播完（R3-P3-6）
  static resumeOf(uri: string): number {
    return LibraryVM.isFinished(uri) ? 0 : LibraryVM.progressOf(uri);
  }

  private static trimRecent(src: Record<string, number>): Record<string, number> {
    const keys: string[] = Object.keys(src);
    if (keys.length <= MAX_RECENT) {
      return src;
    }
    keys.sort((a: string, b: string) => src[b] - src[a]);
    const out: Record<string, number> = {};
    for (let i = 0; i < MAX_RECENT; i++) {
      out[keys[i]] = src[keys[i]];
    }
    return out;
  }

  // 最近（按最近播放时间倒序）
  static recordPlay(uri: string): void {
    const src: Record<string, number> = AppStorage.get<Record<string, number>>('recentMap') ?? {};
    const map: Record<string, number> = {};
    for (const k of Object.keys(src)) {
      map[k] = src[k];
    }
    map[uri] = Date.now();
    AppStorage.setOrCreate('recentMap', LibraryVM.trimRecent(map));
    // 高频写入合并落盘，退后台 persistAll 强制 flush
    LibraryVM.persistKey('recentMap', false);
  }

  // 条目是否还挂在当前可到达的目录树上：
  // 删除/移出目录后，旧的 library 里可能还残留父目录已失效的子视频；
  // 沿着 parentUri 往上走，必须能到达工作目录（或仍存在的导入目录根）。
  private static reachable(item: MediaItem): boolean {
    if (LibraryVM.isHidden(item.uri)) {
      return false;
    }
    const root: string = LibraryVM.rootUri();
    const folders: string[] = AppStorage.get<string[]>('importFolders') ?? [];
    const externals: string[] = AppStorage.get<string[]>('externals') ?? [];
    const underWork: boolean = item.uri.startsWith(root + '/');
    if (item.parentUri === root) {
      // 根目录下的直接条目：工作目录内的视频，或仍在 externals 里的外部单文件
      return underWork || externals.includes(item.uri);
    }
    let parent: string = item.parentUri;
    let top: string = parent;
    let guard: number = 0;
    while (parent !== root && guard < 32) {
      guard++;
      if (LibraryVM.isHidden(parent)) {
        return false;
      }
      const up: MediaItem | undefined = LibraryVM.byUri.get(parent);
      if (up === undefined || up.kind !== MediaKind.Folder) {
        return false;
      }
      top = parent;
      parent = up.parentUri;
    }
    if (parent !== root) {
      return false;
    }
    // 外部导入目录里的条目：顶层目录必须仍登记在 importFolders；工作目录内的子目录直接可达
    return underWork || folders.includes(top);
  }

  // 最近/收藏条目是否还能播放：必须仍在本库可达目录树里，且文件当前可访问。
  // 只检查 library 不够：文件被删除/移出后可能还留着旧的 recentMap 记录。
  static async isPlayable(uri: string): Promise<boolean> {
    LibraryVM.ensureIndex();
    const item: MediaItem | undefined = LibraryVM.byUri.get(uri);
    if (item === undefined || LibraryVM.isHidden(uri) || !LibraryVM.reachable(item)) {
      return false;
    }
    return await MediaScanner.checkAccess(uri);
  }

  static recentItems(): MediaItem[] {
    LibraryVM.ensureIndex();
    const map: Record<string, number> = AppStorage.get<Record<string, number>>('recentMap') ?? {};
    const uris: string[] = Object.keys(map).sort((a: string, b: string) => map[b] - map[a]);
    const out: MediaItem[] = [];
    for (const uri of uris) {
      const it: MediaItem | undefined = LibraryVM.byUri.get(uri);
      if (it !== undefined && !LibraryVM.isHidden(uri)) {
        out.push(it);
      }
    }
    return out;
  }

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
    LibraryVM.persistKey('progressMap', false);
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
    LibraryVM.persistKey('durationMap', false);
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
    LibraryVM.persistKey('finishedMap', false);
  }

  static isFinished(uri: string): boolean {
    const map: Record<string, boolean> = AppStorage.get<Record<string, boolean>>('finishedMap') ?? {};
    return map[uri] === true;
  }
}
