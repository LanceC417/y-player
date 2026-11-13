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
import { MediaItem, MediaKind } from '../model/MediaItem';
import { LibraryVM } from '../viewmodel/LibraryVM';
import { ImportManager } from '../service/ImportManager';
import { FileOps, DeleteResult } from '../service/FileOps';
import { MediaRow } from '../components/MediaRow';
import { MediaGrid } from '../components/MediaGrid';

// 首页 = 片库。
//
// 结构（轮次 7）：
//   Navigation 自定义标题栏 = 整个头部（标题行 / 功能栏 / 搜索栏），
//   全部控件在标题栏内 → 符合官方「沉浸光感生效范围」，可以挂 ImmersiveMaterial；
//   内容从标题栏下方开始，滚动时从胶囊底下穿过（真实折射，不是手写半透明层）。
//   标题栏自身透明 + Material.empty，并关闭标题栏的滑动模糊（否则会和内容之间出现一条「分割」阴影）。
//
// 多选：标题行左侧 X 取消、中间「已选择 N 项」、右侧全选；底部 Dock 由外壳换成「收藏 / 删除」（见 Index）。
// 搜索：标题栏内展开一行搜索框，模糊匹配当前文件夹内的名称。
@Component
export struct HomePage {
  @StorageLink('isDark') isDark: boolean = true;
  @StorageLink('bp') bp: string = 'md';
  @StorageLink('viewMode') viewMode: string = 'list';
  @StorageLink('sortMode') sortMode: string = 'name';
  @StorageLink('refreshTick') @Watch('onTick') refreshTick: number = 0;
  // 多选态与选中数量对外暴露给外壳（Index 用它在底部换成「收藏 / 删除」胶囊）
  @StorageLink('homeSelecting') @Watch('onSelectingFlag') selecting: boolean = false;
  @StorageLink('homeSelectedCount') selectedCount: number = 0;
  // 是否在子目录：外壳据此隐藏底部 Dock，页面自己渲染「多选 / 排序 / 显示」浮条
  @StorageLink('homeInFolder') inFolder: boolean = false;
  @StorageLink('safeBottom') safeBottom: number = 0;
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

  aboutToAppear(): void {
    AppStorage.setOrCreate('sortMode', normalizeSort(this.sortMode));
    // 组件重建（切 Tab 回来）时，多选态必须复位，否则底部胶囊会停在「收藏 / 删除」
    this.selecting = false;
    this.selectedCount = 0;
    this.selected = [];
    this.refresh();
    if (!this.scanning) {
      this.scanOnce();
    }
  }

  onTick(): void {
    this.refresh();
  }

  // 外壳（或应用回到前台）把多选态置 false 时，页面内的勾选同步清空，避免「界面退出多选但勾选残留」
  onSelectingFlag(): void {
    if (!this.selecting && this.selected.length > 0) {
      this.selected = [];
      this.selectedCount = 0;
    }
  }

  async scanOnce(): Promise<void> {
    this.scanning = true;
    await LibraryVM.rescan();
    this.scanning = false;
    this.refresh();
    const revoked: number = AppStorage.get<number>('importRevoked') ?? 0;
    if (revoked > 0) {
      AppStorage.setOrCreate('importRevoked', 0);
      this.getUIContext().getPromptAction().showToast({
        message: '有 ' + revoked + ' 个导入目录已失效，已从列表移除；请重新导入'
      });
    }
  }

  private currentDir(): string {
    return this.dirStack.length > 0 ? this.dirStack[this.dirStack.length - 1] : LibraryVM.rootUri();
  }

  refresh(): void {
    this.items = LibraryVM.childrenOf(this.currentDir());
    this.inFolder = this.dirStack.length > 0;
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
    return this.items.length > 0 && this.selected.length >= this.items.length;
  }

  private isSelected(uri: string): boolean {
    return this.selected.includes(uri);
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
      // 目录内顶部只留「返回 + 标题 + 搜索」，多选/排序/显示移到底部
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
      this.openPlayer(item);
    }
  }

  onItemTap(item: MediaItem): void {
    if (this.selecting) {
      this.toggleSelect(item.uri);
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

  openPlayer(item: MediaItem): void {
    const videos: MediaItem[] = this.items.filter((it: MediaItem) => it.kind === MediaKind.Video);
    let index: number = videos.findIndex((v: MediaItem) => v.uri === item.uri);
    if (index < 0) {
      videos.unshift(item);
      index = 0;
    }
    LibraryVM.recordPlay(item.uri);
    const params: Record<string, Object> = {
      'listJson': JSON.stringify(videos),
      'index': index,
      'resume': LibraryVM.progressOf(item.uri)
    };
    router.pushUrl({ url: 'pages/PlayerPage', params: params });
  }

  async doImport(): Promise<void> {
    try {
      const n: number = await ImportManager.pickFiles();
      const skipped: number = ImportManager.skipped;
      let msg: string = '';
      if (n > 0) {
        msg = '已导入 ' + n + ' 个视频';
      } else {
        msg = skipped > 0 ? '未导入：所选是应用工作目录或非视频文件' : '未选择视频文件';
      }
      if (n > 0 && skipped > 0) {
        msg += '，跳过 ' + skipped + ' 项';
      }
      this.getUIContext().getPromptAction().showToast({ message: msg });
      await LibraryVM.rescan();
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
    this.selectedCount = 0;
  }

  exitSelect(): void {
    this.selecting = false;
    this.selected = [];
    this.selectedCount = 0;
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
    this.selectedCount = next.length;
  }

  toggleSelectAll(): void {
    if (this.allSelected()) {
      this.selected = [];
      this.selectedCount = 0;
      return;
    }
    const next: string[] = [];
    for (const it of this.items) {
      next.push(it.uri);
    }
    this.selected = next;
    this.selectedCount = next.length;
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

  confirmDelete(): void {
    const count: number = this.selected.length;
    if (count === 0) {
      return;
    }
    if (this.inFolder) {
      // 目录内：只移除索引里的软连接，不删磁盘文件（避免误删片源）
      this.getUIContext().showAlertDialog({
        title: '从列表移除',
        message: '仅把所选 ' + count + ' 项移出索引（软连接），不会删除磁盘上的文件。',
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
      message: '将永久删除 ' + count + ' 项（文件夹会连同内部内容一起删除），删除后无法恢复。',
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
    // 目录内没有主 Dock，只给底部浮条留位置
    return this.inFolder ? DOCK_BOTTOM_MARGIN + 40 + 14 : this.bottomInset;
  }

  // 底部浮条在 Navigation 内容区，系统材质不生效范围；给同色系半透明白底 + 轻阴影，视觉与顶部胶囊一致
  // 内容区不生效系统材质：用「半透明 + 背景模糊」模拟沉浸光感的透明质感（不是完全透明）
  private dockPillFallback(): ResourceColor {
    return this.isDark ? '#33FFFFFF' : '#B3FFFFFF';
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
  glassTextButton(label: string, onTap: () => void) {
    Text(label)
      .fontSize(13)
      .fontWeight(FontWeight.Medium)
      .fontColor(pal(this.isDark).accent)
      .height(34)
      .padding({ left: 16, right: 16 })
      .borderRadius(17)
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
      .width(34)
      .height(34)
      .borderRadius(17)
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
        .width(34)
        .height(34)
        .borderRadius(17)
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
        AppStorage.setOrCreate('viewMode', this.viewMode === 'list' ? 'grid' : 'list');
      })
    }
    .width('100%')
    .height(HOME_ACTION_ROW_HEIGHT)
    .padding({ left: 20, right: 20 })
    .margin({ bottom: this.searchOpen ? HOME_ACTION_BOTTOM : HOME_ACTION_BOTTOM })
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
        })
      if (this.query.length > 0) {
        SymbolGlyph($r('sys.symbol.xmark_circle_fill'))
          .fontSize(16)
          .fontColor([pal(this.isDark).sub])
          .renderingStrategy(SymbolRenderingStrategy.SINGLE)
          .onClick(() => {
            this.query = '';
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

  // 排序下拉：原生 Menu/MenuItem（自动获得系统菜单的沉浸光感 + 弹出动效）
  // 目录内的底部浮条：多选 / 排序（当前方式） / 显示方式；与主 Dock 同套沉浸光感
  // 目录内底部：与顶部功能栏同款三件套（导入位换成「多选」），只是移到底部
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
      .onClick(() => {
        AppStorage.setOrCreate('viewMode', this.viewMode === 'list' ? 'grid' : 'list');
      })
      .accessibilityText('切换显示方式')
    }
    .width('100%')
    .height(40)
    .padding({ left: 24, right: 24 })
    // 底边与首页 Dock 对齐（24vp 基线）
    .margin({ bottom: DOCK_BOTTOM_MARGIN })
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
      Text(this.scanning ? '正在扫描 Download/YPlayer …' :
        (this.searchOpen && this.query.length > 0 ? '没有匹配的内容' :
          (this.inFolder ? '目录为空，或访问授权已失效（可重新导入该文件夹）' : '当前没有内容')))
        .fontSize(14)
        .fontColor(pal(this.isDark).sub)
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .padding({ top: this.headerHeight(), bottom: this.contentBottom() })
    .hitTestBehavior(HitTestMode.None)
  }

  @Builder
  listContent() {
    List() {
      ForEach(this.displayItems(), (it: MediaItem) => {
        ListItem() {
          MediaRow({
            item: it,
            selectMode: this.selecting,
            selected: this.isSelected(it.uri),
            progressMs: LibraryVM.progressOf(it.uri),
            durationMs: LibraryVM.durationOf(it.uri),
            finished: LibraryVM.isFinished(it.uri),
            onTap: (m: MediaItem) => this.onItemTap(m),
            onLongPress: (m: MediaItem) => this.onItemLongPress(m)
          })
        }
      }, (it: MediaItem) => it.uri + '|' + it.modifiedTime + '|' + (this.selecting ? '1' : '0') +
        (this.isSelected(it.uri) ? '1' : '0'))
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .padding({ top: this.headerHeight() + 6, bottom: this.contentBottom() })
  }

  @Builder
  gridContent() {
    Grid() {
      ForEach(this.displayItems(), (it: MediaItem) => {
        GridItem() {
          MediaGrid({
            item: it,
            selectMode: this.selecting,
            selected: this.isSelected(it.uri),
            progressMs: LibraryVM.progressOf(it.uri),
            durationMs: LibraryVM.durationOf(it.uri),
            finished: LibraryVM.isFinished(it.uri),
            onTap: (m: MediaItem) => this.onItemTap(m),
            onLongPress: (m: MediaItem) => this.onItemLongPress(m)
          })
        }
      }, (it: MediaItem) => it.uri + '|' + it.modifiedTime + '|' + (this.selecting ? '1' : '0') +
        (this.isSelected(it.uri) ? '1' : '0'))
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

        // 目录内：底部浮条（多选 / 排序 / 显示），主 Dock 已由外壳隐藏
        if (this.inFolder && !this.selecting) {
          Column() {
            Blank()
            this.folderDock()
          }
          .width('100%')
          .height('100%')
          .hitTestBehavior(HitTestMode.Transparent)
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