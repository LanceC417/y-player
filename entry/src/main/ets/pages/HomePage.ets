import { uiMaterial, LengthMetrics } from '@kit.ArkUI';
import { pal } from '../common/Theme';
import {
  HOME_ACTION_BOTTOM,
  HOME_ACTION_ROW_HEIGHT,
  HOME_HEADER_BASE,
  HOME_HEADER_SEARCH_EXTRA,
  HOME_HEADER_SELECT,
  HOME_PILL_HEIGHT,
  HOME_PILL_ICON_SIZE,
  HOME_SEARCH_BOTTOM,
  HOME_SEARCH_ROW_HEIGHT,
  HOME_SORT_PILL_WIDTH,
  HOME_TITLE_BOTTOM,
  HOME_TITLE_ICON_BUTTON,
  HOME_TITLE_ROW_HEIGHT,
  HOME_TITLE_TOP,
  SORT_LABELS,
  SORT_ORDER,
  normalizeSort
} from '../common/Constants';
import { GLASS_PILL, glassAvailable } from '../common/Glass';
import { gridCols, isWide } from '../common/Breakpoint';
import { MediaItem, MediaKind, MediaOrigin } from '../model/MediaItem';
import { MediaScanner } from '../model/MediaScanner';
import { LibraryVM, Playlist } from '../viewmodel/LibraryVM';
import { ImportManager } from '../service/ImportManager';
import { AppSession } from '../service/AppSession';
import { YLogger } from '../common/YLogger';
import { Prefs } from '../service/Prefs';
import { FileOps, DeleteResult } from '../service/FileOps';
import { MediaRow } from '../components/MediaRow';
import { MediaGrid } from '../components/MediaGrid';
import { MediaDataSource } from '../model/MediaDataSource';

interface ToastSpec {
  message: string;
  duration?: number;
}

// 首页 = 片库。
//
// 结构：Navigation 自定义标题栏 = 整个头部（标题行 / 功能栏 / 搜索栏），
// 全部控件在标题栏内 → 符合官方「沉浸光感生效范围」，可以挂 ImmersiveMaterial；
// 内容从标题栏下方开始，滚动时从胶囊底下穿过（真实折射，不是手写半透明层）。
//
// 多选：标题行左侧 X 取消、中间「已选择 N 项」、右侧全选；底部 Dock 由外壳换成「收藏 / 移除」。
// 目录内：页面自己渲染底部浮条；系统返回键由 Index.onBackPress 转成 homeBackTick（P0-3）。
@Component
export struct HomePage {
  @StorageLink('isDark') isDark: boolean = true;
  @StorageLink('bp') bp: string = 'md';
  @StorageLink('viewMode') viewMode: string = 'list';
  @StorageLink('sortMode') sortMode: string = 'name';
  @StorageLink('refreshTick') @Watch('onTick') refreshTick: number = 0;
  // 多选态与选中数量对外暴露给外壳（Index 用它在底部换成「收藏 / 移除」胶囊）
  @StorageLink('homeSelecting') @Watch('onSelectingFlag') selecting: boolean = false;
  // 是否在子目录：页面内部状态；外壳只消费 homeDirDepth，不再维护第二份全局布尔（P2-15）
  @State inFolder: boolean = false;
  @StorageLink('homeBackTick') @Watch('onBackTick') backTick: number = 0;
  @StorageLink('foregroundTick') @Watch('onForegroundTick') foregroundTick: number = 0;
  @StorageLink('continueTick') @Watch('onContinueTick') continueTick: number = 0;
  @StorageLink('scanError') @Watch('onScanError') scanError: string = '';
  // 外壳底部胶囊的动作桥：外壳只写 action + tick，页面在执行后消费
  @StorageLink('homeActionTick') @Watch('onActionTick') actionTick: number = 0;
  @State items: MediaItem[] = [];
  @State dirStack: string[] = [];
  @State crumbs: string[] = [];
  @State scanning: boolean = false;
  @State searchOpen: boolean = false;
  @State query: string = '';
  @State selected: string[] = [];
  @Prop bottomInset: number = 96;
  // 子目录悬浮控件让位（外壳 FolderDock 的 inset）
  @Prop folderInset: number = 84;
  private listSource: MediaDataSource = new MediaDataSource();
  private gridSource: MediaDataSource = new MediaDataSource();
  private lastAutoScan: number = 0;

  private safeToast(opt: ToastSpec): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: opt.message, duration: opt.duration ?? 2000 });
    } catch (err) {
      YLogger.warn('HomePage: toast failed ' + (err as Error).message);
    }
  }

  aboutToAppear(): void {
    AppStorage.setOrCreate('sortMode', normalizeSort(this.sortMode));
    // 组件重建（切 Tab 回来）时，多选态必须复位，否则底部胶囊会停在「收藏 / 移除」
    this.selecting = false;
    this.selected = [];
    this.syncSelection();
    this.refresh();
    if (!this.scanning) {
      this.scanOnce();
    }
  }

  onTick(): void {
    this.refresh();
  }

  onScanError(): void {
    // scanError 变化时刷新空态文案
    this.refresh();
  }

  onBackTick(): void {
    if (this.dirStack.length > 0) {
      this.goUp();
    }
  }

  // 回到前台：30s 内最多自动扫一次（P1-19）
  onForegroundTick(): void {
    const now: number = Date.now();
    if (now - this.lastAutoScan < 30000) {
      return;
    }
    if (!this.scanning) {
      this.scanOnce();
    }
  }

  onContinueTick(): void {
    this.consumeContinue();
  }

  // 应用接续（P0-4）：参数由 AppSession 在有数据时写入；找不到片源要给明确提示
  private consumeContinue(): void {
    const raw: string = AppStorage.get<string>('continueRequest') ?? '';
    if (raw.length === 0) {
      return;
    }
    // 冷启动时继续请求可能早于首次扫描完成：保留请求，scanOnce 结束后再消费
    if (this.scanning) {
      return;
    }
    AppStorage.setOrCreate('continueRequest', '');
    let uri: string = '';
    let pos: number = 0;
    try {
      const req = JSON.parse(raw) as Record<string, Object>;
      const u = req['uri'];
      const p = req['pos'];
      uri = typeof u === 'string' ? u : '';
      pos = typeof p === 'number' ? p : 0;
    } catch (err) {
      return;
    }
    if (uri.length === 0) {
      return;
    }
    let item: MediaItem | undefined = LibraryVM.library().find((m: MediaItem) => m.uri === uri);
    if (item === undefined) {
      // 对端/本机路径别名可能不同（file://docs/... vs 应用内 URI）：按文件名回退匹配
      const name: string = MediaScanner.baseName(uri);
      item = LibraryVM.library().find((m: MediaItem) => m.kind === MediaKind.Video && m.name === name);
    }
    if (item === undefined) {
      this.safeToast({
        message: '接续片源不在这台设备上，请先通过导入或分享把文件放进来'
      });
      return;
    }
    this.openAnywhere(item, pos);
  }

  // 外壳（或应用回到前台）把多选态置 false 时，页面内的勾选同步清空，避免「界面退出多选但勾选残留」
  onSelectingFlag(): void {
    if (!this.selecting && this.selected.length > 0) {
      this.selected = [];
      this.syncSelection();
    }
  }

  async scanOnce(): Promise<void> {
    this.scanning = true;
    this.lastAutoScan = Date.now();
    try {
      // 初始化完成前不扫描：Prefs/hydrate 还在异步跑（P1-12）
      await AppSession.ready;
      await LibraryVM.rescan();
    } finally {
      this.scanning = false;
    }
    this.refresh();
    const revoked: number = AppStorage.get<number>('importRevoked') ?? 0;
    if (revoked > 0) {
      AppStorage.setOrCreate('importRevoked', 0);
      this.safeToast({
        message: '有 ' + revoked + ' 个导入条目授权已失效，点按条目重新导入'
      });
    }
    const truncated: number = AppStorage.get<number>('scanTruncated') ?? 0;
    if (truncated > 0) {
      this.safeToast({ message: '有 ' + truncated + ' 个目录超过 8 层，已跳过' });
    }
    // 首次扫描完成后补消费冷启动期间到达的接续请求
    if ((AppStorage.get<string>('continueRequest') ?? '').length > 0) {
      this.consumeContinue();
    }
  }

  private currentDir(): string {
    return this.dirStack.length > 0 ? this.dirStack[this.dirStack.length - 1] : LibraryVM.rootUri();
  }

  refresh(): void {
    this.items = LibraryVM.childrenOf(this.currentDir());
    this.inFolder = this.dirStack.length > 0;
    AppStorage.setOrCreate('homeDirDepth', this.dirStack.length);
    this.applyFilter();
  }

  private applyFilter(): void {
    const list: MediaItem[] = this.displayItems();
    this.listSource.update(list);
    this.gridSource.update(list);
  }

  private titleText(): ResourceStr {
    return this.dirStack.length > 0 ? this.crumbs[this.crumbs.length - 1] : $r('app.string.app_name');
  }

  private sortOptionLabel(mode: string): Resource {
    if (mode === 'type') return $r('app.string.ui_sort_type');
    if (mode === 'time') return $r('app.string.ui_sort_time');
    return $r('app.string.ui_sort_name');
  }
  private sortLabel(): Resource { return this.sortOptionLabel(normalizeSort(this.sortMode)); }

  private displayItems(): MediaItem[] {
    const q: string = this.query.trim().toLowerCase();
    if (!this.searchOpen || q.length === 0) {
      return this.items;
    }
    return this.items.filter((it: MediaItem) => it.name.toLowerCase().includes(q));
  }

  private allSelected(): boolean {
    const visible: MediaItem[] = this.displayItems();
    if (visible.length === 0) {
      return false;
    }
    // 必须逐个判断「可见项是否都被选中」：选中集里可能还有被搜索过滤掉的项（R3-P3-5）
    return visible.every((it: MediaItem) => this.selected.includes(it.uri));
  }

  private isSelected(uri: string): boolean {
    return this.selected.includes(uri);
  }

  private syncSelection(): void {
    // MediaRow/MediaGrid 直接订阅这个数组：避免因选中态变化让整表重建（P2-17）
    AppStorage.setOrCreate('homeSelectedUris', this.selected.slice());
  }

  // 头部总高度：随「多选 / 搜索」状态变化，标题栏高度同步（Navigation 需要显式高度）
  private headerHeight(): number {
    const searchExtra: number = this.searchOpen && !this.selecting ? HOME_HEADER_SEARCH_EXTRA : 0;
    if (this.selecting) {
      return this.inFolder
        ? HOME_TITLE_TOP + HOME_TITLE_ROW_HEIGHT + HOME_ACTION_BOTTOM
        : HOME_HEADER_SELECT;
    }
    if (this.inFolder) {
      // 子目录：顶部只保留「返回 + 标题 + 搜索」；多选/排序/显示仍用底部三件套
      return HOME_TITLE_TOP + HOME_TITLE_ROW_HEIGHT + HOME_TITLE_BOTTOM + searchExtra;
    }
    return HOME_HEADER_BASE + searchExtra;
  }

  drill(item: MediaItem): void {
    if (item.kind === MediaKind.Folder) {
      this.dirStack.push(item.uri);
      this.crumbs.push(item.name);
      this.refresh();
    } else {
      this.openPlayer(item, LibraryVM.resumeOf(item.uri));
    }
  }

  onItemTap(item: MediaItem): void {
    if (this.selecting) {
      this.toggleSelect(item.uri);
      return;
    }
    if (item.unavailable === true) {
      this.getUIContext().showAlertDialog({
        title: '需要重新授权',
        message: '「' + item.name + '」的访问授权已失效。重新导入后，原有播放进度和收藏仍会保留。',
        autoCancel: true,
        primaryButton: { value: '取消', action: () => {} },
        secondaryButton: {
          value: '重新导入',
          action: () => { this.doImport(item.kind === MediaKind.Folder ? 'folders' : 'files'); }
        }
      });
      return;
    }
    this.drill(item);
  }

  onItemLongPress(item: MediaItem): void {
    if (!this.selecting) {
      this.enterSelect();
    }
    this.toggleSelect(item.uri);
  }

  goUp(): void {
    if (this.dirStack.length > 0) {
      this.dirStack.pop();
      this.crumbs.pop();
      this.query = '';
      this.refresh();
    }
  }

  openPlayer(item: MediaItem, resume: number): void {
    // 搜索态：连播列表只取当前可见结果，与「只看搜索结果」的直觉一致（N-P2-14）
    const videos: MediaItem[] = this.displayItems().filter((it: MediaItem) => it.kind === MediaKind.Video);
    let index: number = videos.findIndex((v: MediaItem) => v.uri === item.uri);
    if (index < 0) {
      videos.unshift(item);
      index = 0;
    }
    this.pushPlayer(videos, index, item, resume);
  }

  // 从「最近 / 收藏 / 接续」进入时，播放列表用片源所在文件夹的兄弟项（N-P1-1）
  private openAnywhere(item: MediaItem, resume: number): void {
    const playlist: Playlist = LibraryVM.playlistOf(item);
    this.pushPlayer(playlist.items, playlist.index, item, resume);
  }

  private pushPlayer(videos: MediaItem[], index: number, item: MediaItem, resume: number): void {
    LibraryVM.recordPlay(item.uri);
    const params: Record<string, Object> = {
      'listJson': JSON.stringify(videos),
      'index': index,
      'resume': resume
    };
    this.getUIContext().getRouter().pushUrl({ url: 'pages/PlayerPage', params: params })
      .catch((err: Error) => YLogger.warn(`push player failed: ${err.message}`));
  }

  async doImport(mode: string = 'files'): Promise<void> {
    try {
      const picked: number = mode === 'folders'
        ? await ImportManager.pickFolder()
        : await ImportManager.pickFiles();
      const folder: string = mode === 'folders' ? ImportManager.lastFolder : '';
      const skipped: number = ImportManager.skipped;
      const sessionOnly: number = ImportManager.lastSessionOnly;
      // 无论本次是否扫到视频都要强制重扫：重新导入同一目录时 picked 可能为 0，
      // 且可能已有扫描在跑；不强刷的话旧条目会一直停在 unavailable。
      // 文件夹不在导入时预扫描计数，这里复用 rescan 结果统计视频数（N-P2-5）。
      await LibraryVM.rescan(true);
      this.refresh();
      let count: number = picked;
      if (mode === 'folders' && folder.length > 0) {
        count = LibraryVM.library().filter((it: MediaItem) =>
          it.kind === MediaKind.Video && it.uri.startsWith(folder + '/')).length;
      }
      let msg: string = '';
      if (mode === 'folders') {
        msg = count > 0 ? '已导入文件夹，共 ' + count + ' 个视频' : '所选文件夹内没有视频';
      } else if (count > 0) {
        msg = '已导入 ' + count + ' 个视频';
      } else {
        msg = skipped > 0 ? '未导入：所选是应用工作目录或非视频文件' : '未选择视频文件';
      }
      if (count > 0 && skipped > 0) {
        msg += '，跳过 ' + skipped + ' 项';
      }
      if (sessionOnly > 0) {
        msg += '；' + sessionOnly + ' 项仅本次可用（未获得长期授权）';
      }
      this.safeToast({ message: msg, duration: 2600 });
      const err: string = AppStorage.get<string>('scanError') ?? '';
      if (this.items.length === 0 && err.length > 0) {
        this.safeToast({ message: '扫描失败：' + err });
      }
    } catch (err) {
      const message: string = (err as Error).message;
      this.safeToast({
        message: message.indexOf('不支持') >= 0 ? message : '导入取消或失败'
      });
    }
  }

  @Builder
  importMenu() {
    Menu() {
      MenuItem({ content: $r('app.string.ui_import_videos') }).onClick(() => {
        this.doImport('files');
      })
      MenuItem({ content: $r('app.string.ui_import_folder') }).onClick(() => {
        this.doImport('folders');
      })
    }
  }

  // ---------------- 多选 ----------------

  enterSelect(): void {
    this.selecting = true;
    this.searchOpen = false;
    this.query = '';
    this.selected = [];
    this.syncSelection();
    this.applyFilter();
  }

  exitSelect(): void {
    this.selecting = false;
    this.selected = [];
    this.syncSelection();
  }

  toggleSelect(uri: string): void {
    const next: string[] = this.selected.slice();
    const idx: number = next.indexOf(uri);
    if (idx >= 0) {
      next.splice(idx, 1);
    } else {
      next.push(uri);
    }
    this.selected = next;
    this.syncSelection();
  }

  // 全选只针对当前可见（搜索过滤后）的条目（P2-11）
  toggleSelectAll(): void {
    if (this.allSelected()) {
      this.selected = [];
      this.syncSelection();
      return;
    }
    const next: string[] = [];
    for (const it of this.displayItems()) {
      next.push(it.uri);
    }
    this.selected = next;
    this.syncSelection();
  }

  // 外壳底部胶囊（目录多选 / 收藏 / 移除）通过 AppStorage 发号施令
  onActionTick(): void {
    const act: string = AppStorage.get<string>('homeAction') ?? '';
    if (act === 'select') {
      this.enterSelect();
      return;
    }
    if (!this.selecting) {
      return;
    }
    if (act === 'favorite') {
      this.doFavorite();
    } else if (act === 'remove' || act === 'delete') {
      this.confirmRemove();
    }
  }

  private selectedItems(): MediaItem[] {
    // 搜索态只对当前可见项执行收藏/移出，避免误操作被过滤掉的条目（R3-P3-5）
    const visible: MediaItem[] = this.displayItems();
    return visible.filter((it: MediaItem) => this.selected.includes(it.uri));
  }

  doFavorite(): void {
    const targets: MediaItem[] = this.selectedItems().filter((it: MediaItem) => it.kind === MediaKind.Video);
    if (targets.length === 0) {
      this.safeToast({ message: '文件夹不支持收藏' });
      return;
    }
    const uris: string[] = targets.map((it: MediaItem) => it.uri);
    const n: number = LibraryVM.addFavorites(uris);
    this.safeToast({
      message: n > 0 ? '已收藏 ' + n + ' 项' : '所选项目已在收藏中'
    });
    this.exitSelect();
  }

  private describeTargets(targets: MediaItem[]): string {
    const names: string[] = targets.slice(0, 3).map((it: MediaItem) => it.name);
    let text: string = names.join('、');
    if (targets.length > 3) {
      text += ' 等 ' + targets.length + ' 项';
    }
    return text;
  }

  private isExternalItem(it: MediaItem): boolean {
    return it.origin === MediaOrigin.External || FileOps.isExternalUri(it.uri);
  }

  // 统一删除入口：默认「移出片库」（不删文件）；默认目录条目才额外提供「删除磁盘文件」。
  // 部分选择只处理选中的条目；隐藏记录会落盘，重启后不会自动重新出现。
  confirmRemove(): void {
    const targets: MediaItem[] = this.selectedItems();
    const count: number = targets.length;
    if (count === 0) {
      return;
    }
    const external: MediaItem[] = targets.filter((it: MediaItem) => this.isExternalItem(it));
    const local: MediaItem[] = targets.filter((it: MediaItem) => !this.isExternalItem(it));

    if (local.length === 0) {
      // 外部导入：只移出 + 撤销长期授权，绝不删原文件
      this.getUIContext().showAlertDialog({
        title: '从片库移除',
        message: '仅把所选 ' + count + ' 项移出片库索引并撤销长期授权，不会删除磁盘上的文件；' +
          '收藏与观看进度会保留。重启后不会自动出现，需在「设置 → 导入 → 已移除的条目」手动恢复。\n' +
          '包含：' + this.describeTargets(targets),
        autoCancel: true,
        primaryButton: {
          value: '取消',
          action: () => {}
        },
        secondaryButton: {
          value: '移除',
          fontColor: '#E84026',
          action: () => {
            this.doRemove(targets).catch(() => {});
          }
        }
      });
      return;
    }

    if (external.length === 0) {
      // 默认 YPlayer 目录：主操作仍是移出（保留文件），删除磁盘文件是显式次级操作
      this.getUIContext().showAlertDialog({
        title: '移出片库还是删除文件？',
        message: '仅移出：不删除磁盘文件，重启后仍保持隐藏，可在设置页手动恢复，收藏/进度保留。\n' +
          '删除文件：永久删除磁盘文件（文件夹连同内部内容），不可恢复。\n\n' +
          '包含：' + this.describeTargets(targets),
        autoCancel: true,
        primaryButton: {
          value: '仅移出',
          action: () => {
            this.doRemove(targets).catch(() => {});
          }
        },
        secondaryButton: {
          value: '删除文件',
          fontColor: '#E84026',
          action: () => {
            this.doDeleteFiles(targets).catch(() => {});
          }
        }
      });
      return;
    }

    // 混合来源：只做「移出全部」，避免一次操作同时删文件和保留文件造成不可预期
    this.getUIContext().showAlertDialog({
      title: '移出片库',
      message: '所选 ' + count + ' 项包含：\n' +
        '· ' + local.length + ' 项默认目录（文件会保留）\n' +
        '· ' + external.length + ' 项外部导入（原文件保留）\n\n' +
        '混合选择只执行「移出片库」，不会删除任何磁盘文件；如需删除默认目录文件，请只选默认目录条目后重试。',
      autoCancel: true,
      primaryButton: {
        value: '取消',
        action: () => {}
      },
      secondaryButton: {
        value: '移出全部',
        action: () => {
          this.doRemove(targets).catch(() => {});
        }
      }
    });
  }

  private async doRemove(targets: MediaItem[]): Promise<void> {
    if (targets.length === 0) {
      return;
    }
    const count: number = targets.length;
    this.exitSelect();
    try {
      await FileOps.removeFromLibrary(targets);
      this.refresh();
      this.safeToast({
        message: '已移出片库 ' + count + ' 项（文件仍在磁盘上，重启后保持隐藏；可在设置页手动恢复）'
      });
    } catch (err) {
      this.refresh();
      this.safeToast({ message: '移出失败：' + (err as Error).message });
    }
  }

  private async doDeleteFiles(targets: MediaItem[]): Promise<void> {
    if (targets.length === 0) {
      return;
    }
    this.exitSelect();
    const res: DeleteResult = await FileOps.deleteItems(targets);
    this.refresh();
    let msg: string = '';
    if (res.ok > 0) {
      msg = '已删除 ' + res.ok + ' 项';
    }
    if (res.soft > 0) {
      msg = (msg.length > 0 ? msg + '；' : '') + res.soft + ' 项为外部导入，已移出列表（原文件保留）';
    }
    if (res.fail > 0) {
      msg = (msg.length > 0 ? msg + '；' : '') + res.fail + ' 项删除失败（文件仍在磁盘上）';
    }
    if (res.blocked > 0) {
      msg = (msg.length > 0 ? msg + '；' : '') + res.blocked + ' 项受保护未删除';
    }
    if (msg.length === 0) {
      msg = '没有可处理的条目';
    }
    this.safeToast({ message: msg });

    // 工作目录的真实删除失败时，文件仍在磁盘上，重启后必然又出现。
    // 不要只弹一条会消失的 toast：明确说明原因，并给出「仅从列表移除」的退路。
    if (res.fail > 0) {
      const failed: string[] = res.failedUris.slice();
      const title: string = res.ok > 0 || res.soft > 0 ? '部分项目未能删除' : '删除失败';
      this.getUIContext().showAlertDialog({
        title: title,
        message: '有 ' + res.fail + ' 项未能从磁盘删除（可能无写入权限，或文件正被占用）。' +
          '这些文件仍在磁盘上，重启应用后仍会出现在列表中。\n\n' +
          '可以点「仅移出片库」把它们暂时隐藏（不删文件，重启后保持隐藏，之后可在设置页「已移除的条目」手动恢复）。',
        autoCancel: true,
        primaryButton: {
          value: '知道了',
          action: () => {}
        },
        secondaryButton: {
          value: '仅移出片库',
          action: () => {
            this.hideFailedDeletes(failed).catch(() => {});
          }
        }
      });
    }
  }

  private async hideFailedDeletes(uris: string[]): Promise<void> {
    if (uris.length === 0) {
      return;
    }
    LibraryVM.hideUris(uris);
    // 必须在提示前落盘：否则杀进程后重启，这些条目仍会「复活」
    await LibraryVM.flushHidden();
    this.refresh();
    this.safeToast({ message: '已移出片库 ' + uris.length + ' 项（文件仍在磁盘上，重启后保持隐藏，可在设置页手动恢复）' });
  }

  // ---------------- 视觉 ----------------

  private contentBottom(): number {
    // 子目录的悬浮控件在外壳层，列表按 folderInset 让位；内容一直可见到屏幕底部
    return this.inFolder ? this.folderInset : this.bottomInset;
  }

  private pillFallback(): ResourceColor {
    return glassAvailable() ? Color.Transparent : (this.isDark ? '#E615161A' : '#E6FFFFFF');
  }

  // 标题行右侧（或左侧）的圆形沉浸光感按钮
  @Builder
  glassIconButton(symbol: Resource, onTap: () => void) {
    Stack() {
      SymbolGlyph(symbol)
        .fontSize(18)
        .fontColor([pal(this.isDark).text])
        .renderingStrategy(SymbolRenderingStrategy.SINGLE)
    }
    .width(HOME_TITLE_ICON_BUTTON)
    .height(HOME_TITLE_ICON_BUTTON)
    .borderRadius(HOME_TITLE_ICON_BUTTON / 2)
    .backgroundColor(this.pillFallback())
    .systemMaterial(GLASS_PILL)
    .onClick(() => onTap())
  }

  // 文本胶囊按钮：两个字的动作（多选 / 全选）用文字，避免图标被误解
  @Builder
  glassTextButton(label: ResourceStr, onTap: () => void) {
    Text(label)
      .fontSize(13)
      .fontWeight(FontWeight.Medium)
      .fontColor(pal(this.isDark).accent)
      .height(44)
      .padding({ left: 16, right: 16 })
      .borderRadius(22)
      .textAlign(TextAlign.Center)
      .backgroundColor(this.pillFallback())
      .systemMaterial(GLASS_PILL)
      .onClick(() => onTap())
  }

  @Builder
  folderTitleRow() {
    Row({ space: 8 }) {
      this.glassIconButton($r('sys.symbol.chevron_left'), () => this.goUp())
      if (this.dirStack.length === 0) {
        Image($r('app.media.startup_logo')).width(28).height(28).objectFit(ImageFit.Contain)
      }
      Text(this.titleText())
        .fontSize(24)
        .fontWeight(FontWeight.Bold)
        .fontColor(pal(this.isDark).text)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      this.glassIconButton($r('sys.symbol.magnifyingglass'), () => {
        this.searchOpen = !this.searchOpen;
        if (!this.searchOpen) {
          this.query = '';
        }
        this.applyFilter();
      })
    }
    .width('100%')
    .height(HOME_TITLE_ROW_HEIGHT)
    .padding({ left: 20, right: 20 })
    .margin({ bottom: HOME_TITLE_BOTTOM })
  }

  @Builder
  titleRow() {
    Row({ space: 8 }) {
      if (this.dirStack.length > 0) {
        this.glassIconButton($r('sys.symbol.chevron_left'), () => this.goUp())
      }
      if (this.dirStack.length === 0) {
        Image($r('app.media.startup_logo')).width(28).height(28).objectFit(ImageFit.Contain)
      }
      Text(this.titleText())
        .fontSize(24)
        .fontWeight(FontWeight.Bold)
        .fontColor(pal(this.isDark).text)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      this.glassTextButton($r('app.string.ui_select'), () => this.enterSelect())
      this.glassIconButton($r('sys.symbol.magnifyingglass'), () => {
        this.searchOpen = !this.searchOpen;
        if (!this.searchOpen) {
          this.query = '';
        }
        this.applyFilter();
      })
    }
    .width('100%')
    .height(HOME_TITLE_ROW_HEIGHT)
    .padding({ left: 20, right: 20 })
    .margin({ bottom: this.selecting ? HOME_ACTION_BOTTOM : HOME_TITLE_BOTTOM })
  }

  // 多选态标题行：X 取消 · 已选择 N 项 · 全选
  @Builder
  selectTitleRow() {
    Row({ space: 10 }) {
      Stack() {
        SymbolGlyph($r('sys.symbol.xmark'))
          .fontSize(16)
          .fontColor([pal(this.isDark).text])
          .renderingStrategy(SymbolRenderingStrategy.SINGLE)
      }
      .width(44)
      .height(44)
      .borderRadius(22)
      .backgroundColor(this.pillFallback())
      .systemMaterial(GLASS_PILL)
      .onClick(() => this.exitSelect())
      .accessibilityText($r('app.string.ui_exit_selection'))

      Text('已选择 ' + this.selected.length + ' 项')
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .fontColor(pal(this.isDark).text)
        .maxLines(1)
        .layoutWeight(1)
        .margin({ left: 2 })

      this.glassTextButton(this.allSelected() ? $r('app.string.ui_deselect_all') : $r('app.string.ui_select_all'), () => this.toggleSelectAll())

      if (this.inFolder) {
        // 目录内多选：主操作是「移出片库」；删除磁盘文件在确认弹窗里显式选择
        Stack() {
          SymbolGlyph($r('sys.symbol.eye_slash'))
            .fontSize(17)
            .fontColor([this.selected.length > 0 ? pal(this.isDark).accent : pal(this.isDark).sub])
            .renderingStrategy(SymbolRenderingStrategy.SINGLE)
        }
        .width(44)
        .height(44)
        .borderRadius(22)
        .backgroundColor(this.pillFallback())
        .systemMaterial(GLASS_PILL)
        .onClick(() => this.confirmRemove())
        .accessibilityText('移出片库')
      }
    }
    .width('100%')
    .height(HOME_TITLE_ROW_HEIGHT)
    .padding({ left: 20, right: 20 })
    .margin({ bottom: HOME_ACTION_BOTTOM })
  }

  // 功能栏：导入 / 排序 / 显示
  @Builder
  actionRow() {
    Row() {
      // 导入只在片库根目录出现：进入子文件夹后导入语义不成立（用户反馈）
      if (this.dirStack.length === 0) {
        Stack() {
          SymbolGlyph($r('sys.symbol.folder_badge_plus'))
            .fontSize(HOME_PILL_ICON_SIZE)
            .fontColor([pal(this.isDark).text])
            .renderingStrategy(SymbolRenderingStrategy.SINGLE)
        }
        .height(HOME_PILL_HEIGHT)
        .width(HOME_PILL_HEIGHT)
        .borderRadius(HOME_PILL_HEIGHT / 2)
        .backgroundColor(this.pillFallback())
        .systemMaterial(GLASS_PILL)
        .bindMenu(this.importMenu, { placement: Placement.Bottom })
        .accessibilityText($r('app.string.ui_import'))

        Blank()
      } else {
        Blank()
      }

      // 排序胶囊用 Stack 承载材质（和左右圆形按钮一致），Row 只负责内容居中
      Stack() {
        Row({ space: 6 }) {
          Text(this.sortLabel())
            .fontSize(14)
            .fontColor(pal(this.isDark).text)
            .maxLines(1)
          SymbolGlyph($r('sys.symbol.arrowtriangle_down_fill'))
            .fontSize(8)
            .fontColor([pal(this.isDark).sub])
            .renderingStrategy(SymbolRenderingStrategy.SINGLE)
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
      }
      .height(HOME_PILL_HEIGHT)
      .width(HOME_SORT_PILL_WIDTH)
      .padding({ left: 12, right: 10 })
      .borderRadius(HOME_PILL_HEIGHT / 2)
      .backgroundColor(this.pillFallback())
      .systemMaterial(GLASS_PILL)
      .bindMenu(this.sortMenu, { placement: Placement.Bottom })

      Blank()

      Stack() {
        SymbolGlyph(this.viewMode === 'list' ? $r('sys.symbol.list_bullet') : $r('sys.symbol.square_grid_2x2'))
          .fontSize(20)
          .fontColor([pal(this.isDark).text])
          .renderingStrategy(SymbolRenderingStrategy.SINGLE)
      }
      .height(HOME_PILL_HEIGHT)
      .width(HOME_PILL_HEIGHT)
      .borderRadius(HOME_PILL_HEIGHT / 2)
      .backgroundColor(this.pillFallback())
      .systemMaterial(GLASS_PILL)
      .onClick(() => {
        this.toggleViewMode();
      })
    }
    .width('100%')
    .height(HOME_ACTION_ROW_HEIGHT)
    .padding({ left: 20, right: 20 })
    .margin({ bottom: HOME_ACTION_BOTTOM })
  }

  // 搜索行：原生 TextInput 套在沉浸光感胶囊里（材质由外层胶囊提供）
  @Builder
  searchRow() {
    Row({ space: 8 }) {
      SymbolGlyph($r('sys.symbol.magnifyingglass'))
        .fontSize(15)
        .fontColor([pal(this.isDark).sub])
        .renderingStrategy(SymbolRenderingStrategy.SINGLE)
      TextInput({ text: this.query, placeholder: '搜索当前文件夹' })
        .layoutWeight(1)
        .height(40)
        .padding({ left: 0, right: 0 })
        .backgroundColor(Color.Transparent)
        .fontSize(14)
        .fontColor(pal(this.isDark).text)
        .placeholderColor(pal(this.isDark).sub)
        .placeholderFont({ size: 14 })
        .caretColor(pal(this.isDark).accent)
        .onChange((value: string) => {
          this.query = value;
          this.applyFilter();
        })
      if (this.query.length > 0) {
        SymbolGlyph($r('sys.symbol.xmark_circle_fill'))
          .fontSize(16)
          .fontColor([pal(this.isDark).sub])
          .renderingStrategy(SymbolRenderingStrategy.SINGLE)
          .onClick(() => {
            this.query = '';
            this.applyFilter();
          })
      }
    }
    .width('100%')
    .height(HOME_SEARCH_ROW_HEIGHT)
    .padding({ left: 14, right: 12 })
    .borderRadius(HOME_SEARCH_ROW_HEIGHT / 2)
    .backgroundColor(this.pillFallback())
    .systemMaterial(GLASS_PILL)
    .margin({ bottom: HOME_SEARCH_BOTTOM })
  }

  @Builder
  header() {
    Column() {
      if (this.selecting) {
        this.selectTitleRow()
      } else if (this.inFolder) {
        Column() {
          this.folderTitleRow()
          if (this.searchOpen) {
            Column() {
              this.searchRow()
            }
            .width('100%')
            .padding({ left: 20, right: 20 })
          }
        }
        .width('100%')
      } else {
        Column() {
          this.titleRow()
          this.actionRow()
          if (this.searchOpen) {
            Column() {
              this.searchRow()
            }
            .width('100%')
            .padding({ left: 20, right: 20 })
          }
        }
        .width('100%')
      }
    }
    .width('100%')
    .padding({ top: HOME_TITLE_TOP })
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  sortMenu() {
    Menu() {
      ForEach(SORT_ORDER, (m: string) => {
        MenuItem({ content: this.sortOptionLabel(m) })
          .selected(normalizeSort(this.sortMode) === m)
          .selectIcon(true)
          .onClick(() => {
            AppStorage.setOrCreate('sortMode', m);
            Prefs.setString('sortMode', m);
            this.refresh();
          })
      }, (m: string) => m)
    }
  }

  @Builder
  emptyState() {
    Column({ space: 14 }) {
      SymbolGlyph(this.searchOpen && this.query.length > 0 ? $r('sys.symbol.magnifyingglass') : $r('sys.symbol.download_fill'))
        .fontSize(64)
        .fontColor([pal(this.isDark).sub])
        .fontWeight(FontWeight.Medium)
        .renderingStrategy(SymbolRenderingStrategy.SINGLE)
      Text(this.emptyText())
        .fontSize(14)
        .fontColor(pal(this.isDark).sub)
        .textAlign(TextAlign.Center)
        .padding({ left: 24, right: 24 })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .padding({ top: this.headerHeight(), bottom: this.contentBottom() })
    .hitTestBehavior(HitTestMode.None)
  }

  private toggleViewMode(): void {
    const next: string = this.viewMode === 'list' ? 'grid' : 'list';
    AppStorage.setOrCreate('viewMode', next);
    Prefs.setString('viewMode', next);
  }

  private emptyText(): string {
    if (this.scanning) {
      return '正在扫描 ' + LibraryVM.rootLabel() + ' …';
    }
    if (this.scanError.length > 0) {
      return '扫描失败：' + this.scanError;
    }
    if (this.searchOpen && this.query.length > 0) {
      return '没有匹配的内容';
    }
    if (this.inFolder) {
      return '目录为空，或访问授权已失效（可重新导入该文件夹；已移除的条目可在设置页恢复）';
    }
    return '当前没有内容';
  }

  @Builder
  listContent() {
    List() {
      LazyForEach(this.listSource, (it: MediaItem) => {
        ListItem() {
          MediaRow({
            item: it,
            scope: true,
            progressMs: LibraryVM.progressOf(it.uri),
            durationMs: LibraryVM.durationOf(it.uri),
            onTap: (m: MediaItem) => this.onItemTap(m),
            onLongPress: (m: MediaItem) => this.onItemLongPress(m)
          })
        }
      }, (it: MediaItem) => it.uri + '|' + it.modifiedTime)
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    // 首项从标题栏下方开始，保证第一项可点；滚动后内容会进入标题栏下方，由渐变/玻璃材质透出背景
    .padding({ top: this.headerHeight() + 6 })
    // List 的 padding 只缩视口，不产生可滚动尾部空间；用 contentEndOffset 才能真正让最后一项滚到 Dock 上方
    .contentEndOffset(this.contentBottom())
  }

  @Builder
  gridContent() {
    Grid() {
      LazyForEach(this.gridSource, (it: MediaItem) => {
        GridItem() {
          MediaGrid({
            item: it,
            scope: true,
            progressMs: LibraryVM.progressOf(it.uri),
            durationMs: LibraryVM.durationOf(it.uri),
            finished: LibraryVM.isFinished(it.uri),
            onTap: (m: MediaItem) => this.onItemTap(m),
            onLongPress: (m: MediaItem) => this.onItemLongPress(m)
          })
        }
      }, (it: MediaItem) => it.uri + '|' + it.modifiedTime)
    }
    .columnsTemplate(new Array(gridCols(this.bp)).fill('1fr').join(' '))
    .columnsGap(12)
    .rowsGap(20)
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .padding({
      left: isWide(this.bp) ? 28 : 16,
      right: isWide(this.bp) ? 28 : 16,
      top: this.headerHeight() + 6
    })
    .contentEndOffset(this.contentBottom())
  }

  build() {
    Navigation() {
      Stack({ alignContent: Alignment.TopStart }) {
        if (this.displayItems().length > 0) {
          if (this.viewMode === 'list') {
            this.listContent()
          } else {
            this.gridContent()
          }
        } else {
          this.emptyState()
        }

      }
      .width('100%')
      .height('100%')
    }
    .title({ builder: this.header, height: this.headerHeight() }, {
      barStyle: BarStyle.STACK,
      backgroundColor: Color.Transparent,
      // 标题栏自身不要材质：三个胶囊各自呈现材质，避免整条标题栏变成一块背板
      systemMaterial: uiMaterial.Material.empty,
      // 仅首页根目录启用标题栏「上滑渐模糊」：静止时内容完整可见，滚入标题栏后才逐渐模糊/半透明；
      // 目录内不需要这个效果，直接把生效区间推到不可达位置。
      scrollEffectOptions: this.inFolder
        ? {
            scrollEffectType: ScrollEffectType.GRADUAL_BLUR,
            blurEffectiveStartOffset: LengthMetrics.vp(4000),
            blurEffectiveEndOffset: LengthMetrics.vp(4001)
          }
        : {
            scrollEffectType: ScrollEffectType.GRADUAL_BLUR,
            blurEffectiveStartOffset: LengthMetrics.vp(0),
            blurEffectiveEndOffset: LengthMetrics.vp(96)
          }
    })
    .hideBackButton(true)
    .hideToolBar(true)
    .mode(NavigationMode.Stack)
    .width('100%')
    .height('100%')
    .backgroundColor(Color.Transparent)
  }
}
