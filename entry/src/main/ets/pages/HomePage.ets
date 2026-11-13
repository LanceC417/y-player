import { router, uiMaterial, LengthMetrics } from '@kit.ArkUI';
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
  DOCK_BOTTOM_MARGIN,
  SORT_LABELS,
  SORT_ORDER,
  normalizeSort
} from '../common/Constants';
import { GLASS_PILL, glassAvailable } from '../common/Glass';
import { gridCols, isWide } from '../common/Breakpoint';
import { MediaItem, MediaKind, MediaOrigin } from '../model/MediaItem';
import { MediaScanner } from '../model/MediaScanner';
import { LibraryVM } from '../viewmodel/LibraryVM';
import { ImportManager } from '../service/ImportManager';
import { AppSession } from '../service/AppSession';
import { Prefs } from '../service/Prefs';
import { FileOps, DeleteResult } from '../service/FileOps';
import { MediaRow } from '../components/MediaRow';
import { MediaGrid } from '../components/MediaGrid';

// LazyForEach 数据源：只渲染视口附近条目，避免 300-500 个视频一次性建缩略图（P0-6）。
class MediaDataSource implements IDataSource {
  private items: MediaItem[] = [];
  private listeners: DataChangeListener[] = [];

  totalCount(): number {
    return this.items.length;
  }

  getData(index: number): MediaItem {
    return this.items[index];
  }

  registerDataChangeListener(listener: DataChangeListener): void {
    if (this.listeners.indexOf(listener) < 0) {
      this.listeners.push(listener);
    }
  }

  unregisterDataChangeListener(listener: DataChangeListener): void {
    const i: number = this.listeners.indexOf(listener);
    if (i >= 0) {
      this.listeners.splice(i, 1);
    }
  }

  update(items: MediaItem[]): void {
    this.items = items;
    for (const l of this.listeners) {
      l.onDataReloaded();
    }
  }
}

// 首页 = 片库。
//
// 结构：Navigation 自定义标题栏 = 整个头部（标题行 / 功能栏 / 搜索栏），
// 全部控件在标题栏内 → 符合官方「沉浸光感生效范围」，可以挂 ImmersiveMaterial；
// 内容从标题栏下方开始，滚动时从胶囊底下穿过（真实折射，不是手写半透明层）。
//
// 多选：标题行左侧 X 取消、中间「已选择 N 项」、右侧全选；底部 Dock 由外壳换成「收藏 / 删除」。
// 目录内：页面自己渲染底部浮条；系统返回键由 Index.onBackPress 转成 homeBackTick（P0-3）。
@Component
export struct HomePage {
  @StorageLink('isDark') isDark: boolean = true;
  @StorageLink('bp') bp: string = 'md';
  @StorageLink('viewMode') viewMode: string = 'list';
  @StorageLink('sortMode') sortMode: string = 'name';
  @StorageLink('refreshTick') @Watch('onTick') refreshTick: number = 0;
  // 多选态与选中数量对外暴露给外壳（Index 用它在底部换成「收藏 / 删除」胶囊）
  @StorageLink('homeSelecting') @Watch('onSelectingFlag') selecting: boolean = false;
  // 是否在子目录：外壳据此隐藏底部 Dock，页面自己渲染「多选 / 排序 / 显示」浮条
  @StorageLink('homeInFolder') inFolder: boolean = false;
  @StorageLink('safeBottom') safeBottom: number = 0;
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
  @Prop bottomInset: number = 88;
  private listSource: MediaDataSource = new MediaDataSource();
  private gridSource: MediaDataSource = new MediaDataSource();
  private lastAutoScan: number = 0;

  aboutToAppear(): void {
    AppStorage.setOrCreate('sortMode', normalizeSort(this.sortMode));
    // 组件重建（切 Tab 回来）时，多选态必须复位，否则底部胶囊会停在「收藏 / 删除」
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
      this.getUIContext().getPromptAction().showToast({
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
      this.getUIContext().getPromptAction().showToast({
        message: '有 ' + revoked + ' 个导入条目授权已失效，点按条目重新导入'
      });
    }
    const truncated: number = AppStorage.get<number>('scanTruncated') ?? 0;
    if (truncated > 0) {
      this.getUIContext().getPromptAction().showToast({ message: '有 ' + truncated + ' 个目录超过 8 层，已跳过' });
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

  private titleText(): string {
    return this.dirStack.length > 0 ? this.crumbs[this.crumbs.length - 1] : 'Y播放器';
  }

  private sortLabel(): string {
    const label: string = SORT_LABELS[normalizeSort(this.sortMode)];
    return label !== undefined && label.length > 0 ? label : '按名称排序';
  }

  private displayItems(): MediaItem[] {
    const q: string = this.query.trim().toLowerCase();
    if (!this.searchOpen || q.length === 0) {
      return this.items;
    }
    return this.items.filter((it: MediaItem) => it.name.toLowerCase().includes(q));
  }

  private allSelected(): boolean {
    const visible: MediaItem[] = this.displayItems();
    return visible.length > 0 && this.selected.length >= visible.length;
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
      this.openPlayer(item, LibraryVM.progressOf(item.uri));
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
          action: () => { this.doImport(); }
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
    const videos: MediaItem[] = this.items.filter((it: MediaItem) => it.kind === MediaKind.Video);
    let index: number = videos.findIndex((v: MediaItem) => v.uri === item.uri);
    if (index < 0) {
      videos.unshift(item);
      index = 0;
    }
    this.pushPlayer(videos, index, item, resume);
  }

  // 从「最近 / 收藏 / 接续」进入时，播放列表用片源所在文件夹的兄弟项
  private openAnywhere(item: MediaItem, resume: number): void {
    const videos: MediaItem[] = LibraryVM.childrenOf(item.parentUri)
      .filter((it: MediaItem) => it.kind === MediaKind.Video);
    let index: number = videos.findIndex((v: MediaItem) => v.uri === item.uri);
    if (index < 0) {
      videos.unshift(item);
      index = 0;
    }
    this.pushPlayer(videos, index, item, resume);
  }

  private pushPlayer(videos: MediaItem[], index: number, item: MediaItem, resume: number): void {
    LibraryVM.recordPlay(item.uri);
    const params: Record<string, Object> = {
      'listJson': JSON.stringify(videos),
      'index': index,
      'resume': resume
    };
    router.pushUrl({ url: 'pages/PlayerPage', params: params });
  }

  async doImport(): Promise<void> {
    try {
      const n: number = await ImportManager.pickFiles();
      const skipped: number = ImportManager.skipped;
      const sessionOnly: number = ImportManager.lastSessionOnly;
      let msg: string = '';
      if (n > 0) {
        msg = '已导入 ' + n + ' 个视频';
      } else {
        msg = skipped > 0 ? '未导入：所选是应用工作目录或非视频文件' : '未选择视频文件';
      }
      if (n > 0 && skipped > 0) {
        msg += '，跳过 ' + skipped + ' 项';
      }
      if (sessionOnly > 0) {
        msg += '；' + sessionOnly + ' 项仅本次可用（未获得长期授权）';
      }
      this.getUIContext().getPromptAction().showToast({ message: msg, duration: 2600 });
      // 无论本次是否扫到视频都要强制重扫：重新导入同一目录时 n 可能为 0，
      // 且可能已有扫描在跑；不强刷的话旧条目会一直停在 unavailable。
      await LibraryVM.rescan(true);
      this.refresh();
      const err: string = AppStorage.get<string>('scanError') ?? '';
      if (this.items.length === 0 && err.length > 0) {
        this.getUIContext().getPromptAction().showToast({ message: '扫描失败：' + err });
      }
    } catch (err) {
      this.getUIContext().getPromptAction().showToast({ message: '导入取消或失败' });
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

  // 外壳底部胶囊（收藏 / 删除）通过 AppStorage 发号施令
  onActionTick(): void {
    const act: string = AppStorage.get<string>('homeAction') ?? '';
    if (!this.selecting) {
      return;
    }
    if (act === 'favorite') {
      this.doFavorite();
    } else if (act === 'delete') {
      this.confirmDelete();
    }
  }

  private selectedItems(): MediaItem[] {
    return this.items.filter((it: MediaItem) => this.selected.includes(it.uri));
  }

  doFavorite(): void {
    const targets: MediaItem[] = this.selectedItems().filter((it: MediaItem) => it.kind === MediaKind.Video);
    if (targets.length === 0) {
      this.getUIContext().getPromptAction().showToast({ message: '文件夹不支持收藏' });
      return;
    }
    const uris: string[] = targets.map((it: MediaItem) => it.uri);
    const n: number = LibraryVM.addFavorites(uris);
    this.getUIContext().getPromptAction().showToast({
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

  confirmDelete(): void {
    const targets: MediaItem[] = this.selectedItems();
    const count: number = targets.length;
    if (count === 0) {
      return;
    }
    const hasExternal: boolean = targets.some((it: MediaItem) =>
      it.origin === MediaOrigin.External || FileOps.isExternalUri(it.uri));
    if (this.inFolder || hasExternal) {
      // 目录内 / 外部导入：只移除索引里的软连接，不删磁盘文件（避免误删片源）
      this.getUIContext().showAlertDialog({
        title: '从列表移除',
        message: '仅把所选 ' + count + ' 项移出索引，不会删除磁盘上的文件。\n' +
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
            this.doSoftDelete();
          }
        }
      });
      return;
    }
    this.getUIContext().showAlertDialog({
      title: '删除所选项目',
      message: '将永久删除 ' + count + ' 项（文件夹会连同内部内容一起删除），删除后无法恢复。\n' +
        '包含：' + this.describeTargets(targets),
      autoCancel: true,
      primaryButton: {
        value: '取消',
        action: () => {}
      },
      secondaryButton: {
        value: '删除',
        fontColor: '#E84026',
        action: () => {
          this.doDelete();
        }
      }
    });
  }

  doSoftDelete(): void {
    const targets: MediaItem[] = this.selectedItems();
    if (targets.length === 0) {
      return;
    }
    LibraryVM.hideUris(targets.map((it: MediaItem) => it.uri));
    const count: number = targets.length;
    this.exitSelect();
    this.refresh();
    this.getUIContext().getPromptAction().showToast({ message: '已从列表移除 ' + count + ' 项（文件仍在磁盘上）' });
  }

  async doDelete(): Promise<void> {
    const targets: MediaItem[] = this.selectedItems();
    if (targets.length === 0) {
      return;
    }
    const res: DeleteResult = await FileOps.deleteItems(targets);
    // 无写入权限（例如重装后授权失效的旧目录）：不要只报失败，自动回退为「移出列表」，保证能清理掉失效条目
    if (res.failedUris.length > 0) {
      LibraryVM.hideUris(res.failedUris);
    }
    this.exitSelect();
    this.refresh();
    let msg: string = '';
    if (res.ok > 0) {
      msg = '已删除 ' + res.ok + ' 项';
    } else if (res.blocked > 0) {
      msg = '已跳过：应用工作目录受保护，不能删除';
    } else {
      msg = '删除失败（' + res.fail + ' 项无写入权限）';
    }
    if (res.soft > 0) {
      msg = (msg.length > 0 ? msg + '；' : '') + res.soft + ' 项为外部导入，已移出列表（原文件保留）';
    }
    if (res.ok > 0 && res.fail > 0) {
      msg += '，' + res.fail + ' 项无写入权限已移出列表';
    }
    if (res.ok === 0 && res.fail > 0) {
      msg = '无法删除磁盘文件，已把 ' + res.fail + ' 项移出列表';
    }
    if (res.blocked > 0 && res.ok > 0) {
      msg += '，' + res.blocked + ' 项受保护未删除';
    }
    this.getUIContext().getPromptAction().showToast({ message: msg });
  }

  // ---------------- 视觉 ----------------

  private contentBottom(): number {
    // 子目录底部浮条改为布局内兄弟（不再 overlay），列表只需留 12vp 间距
    return this.inFolder ? 12 : this.bottomInset;
  }


  // 底部浮条在 Navigation 内容区，系统材质不生效范围；给同色系半透明白底 + 轻阴影，视觉与顶部胶囊一致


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
  glassTextButton(label: string, onTap: () => void) {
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
      Text(this.titleText())
        .fontSize(24)
        .fontWeight(FontWeight.Bold)
        .fontColor(pal(this.isDark).text)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      this.glassTextButton('多选', () => this.enterSelect())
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
      .accessibilityText('退出多选')

      Text('已选择 ' + this.selected.length + ' 项')
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .fontColor(pal(this.isDark).text)
        .maxLines(1)
        .layoutWeight(1)
        .margin({ left: 2 })

      this.glassTextButton(this.allSelected() ? '取消全选' : '全选', () => this.toggleSelectAll())

      if (this.inFolder) {
        // 目录内多选：右上角删除（仅从索引移除软连接，不动磁盘文件）
        Stack() {
          SymbolGlyph($r('sys.symbol.trash_fill'))
            .fontSize(17)
            .fontColor([this.selected.length > 0 ? '#E84026' : pal(this.isDark).sub])
            .renderingStrategy(SymbolRenderingStrategy.SINGLE)
        }
        .width(44)
        .height(44)
        .borderRadius(22)
        .backgroundColor(this.pillFallback())
        .systemMaterial(GLASS_PILL)
        .onClick(() => this.confirmDelete())
        .accessibilityText('从列表移除')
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
        .onClick(() => this.doImport())

        Blank()
      } else {
        Blank()
      }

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
      .height(HOME_PILL_HEIGHT)
      .width(HOME_SORT_PILL_WIDTH)
      .justifyContent(FlexAlign.Center)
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

  // 目录内底部三件套（原设计）：多选 / 排序 / 显示
  @Builder
  folderDock() {
    Row() {
      Stack() {
        SymbolGlyph($r('sys.symbol.checkmark_circle'))
          .fontSize(22)
          .fontColor([pal(this.isDark).text])
          .renderingStrategy(SymbolRenderingStrategy.SINGLE)
      }
      .height(40)
      .width(40)
      .borderRadius(20)
      .backgroundColor(this.dockPillFallback())
      .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
      .onClick(() => this.enterSelect())
      .accessibilityText('多选')

      Blank()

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
      .height(40)
      .width(150)
      .justifyContent(FlexAlign.Center)
      .borderRadius(20)
      .backgroundColor(this.dockPillFallback())
      .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
      .bindMenu(this.sortMenu, { placement: Placement.Top })

      Blank()

      Stack() {
        SymbolGlyph(this.viewMode === 'list' ? $r('sys.symbol.list_bullet') : $r('sys.symbol.square_grid_2x2'))
          .fontSize(20)
          .fontColor([pal(this.isDark).text])
          .renderingStrategy(SymbolRenderingStrategy.SINGLE)
      }
      .height(40)
      .width(40)
      .borderRadius(20)
      .backgroundColor(this.dockPillFallback())
      .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
      .onClick(() => this.toggleViewMode())
      .accessibilityText('切换显示方式')
    }
    .width('100%')
    .height(40)
    .padding({ left: 24, right: 24 })
    .margin({ bottom: Math.max(DOCK_BOTTOM_MARGIN, this.safeBottom + 8) })
  }

  private dockPillFallback(): ResourceColor {
    return this.isDark ? '#33FFFFFF' : '#B3FFFFFF';
  }

  @Builder
  sortMenu() {
    Menu() {
      ForEach(SORT_ORDER, (m: string) => {
        MenuItem({ content: SORT_LABELS[m] })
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
      return '目录为空，或访问授权已失效（可重新导入该文件夹）';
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
            finished: LibraryVM.isFinished(it.uri),
            onTap: (m: MediaItem) => this.onItemTap(m),
            onLongPress: (m: MediaItem) => this.onItemLongPress(m)
          })
        }
      }, (it: MediaItem) => it.uri + '|' + it.modifiedTime)
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .padding({ top: this.headerHeight() + 6, bottom: this.contentBottom() })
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
      top: this.headerHeight() + 6,
      bottom: this.contentBottom()
    })
  }

  build() {
    Navigation() {
      Column() {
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
        .layoutWeight(1)

        // 目录内底部三件套：作为布局内兄弟，占真实高度，不再覆盖列表（原 UI/UX 不变）
        if (this.inFolder && !this.selecting) {
          this.folderDock()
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
      // 关闭标题栏「滑动模糊」：默认 COMMON_BLUR 会在标题栏与内容之间画出一条分割阴影（用户反馈的问题）
      scrollEffectOptions: {
        scrollEffectType: ScrollEffectType.GRADUAL_BLUR,
        blurEffectiveStartOffset: LengthMetrics.vp(4000),
        blurEffectiveEndOffset: LengthMetrics.vp(4001)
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
