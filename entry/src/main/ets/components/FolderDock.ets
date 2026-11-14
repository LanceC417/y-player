import { pal } from '../common/Theme';
import {
  DOCK_BOTTOM_MARGIN,
  SORT_LABELS,
  SORT_ORDER,
  normalizeSort
} from '../common/Constants';
import { Prefs } from '../service/Prefs';

// 目录内底部三件套：多选 / 排序 / 显示。
//
// 参考系统文件管理的三个独立悬浮控件：
// - 不用 HdsTabs 胶囊/宿主，避免整行矩形和宿主阴影；
// - 每个控件是独立 Stack：底层 COMPONENT_ULTRA_THICK 背景模糊 + 半透明渐变高光，
//   上层放图标/文字，圆角裁切 + 细亮边 + 柔阴影，模拟液态玻璃；
// - 列表用 folderInset / contentEndOffset 让位，内容可以显示到屏幕底部。
@Component
export struct FolderDock {
  @StorageLink('isDark') isDark: boolean = true;
  @StorageLink('sortMode') sortMode: string = 'name';
  @StorageLink('viewMode') viewMode: string = 'list';
  @StorageLink('safeBottom') safeBottom: number = 0;

  private sortLabel(): string {
    return SORT_LABELS[normalizeSort(this.sortMode)] ?? '按名称排序';
  }

  private glassColors(): Array<[ResourceColor, number]> {
    if (this.isDark) {
      return [
        ['#40FFFFFF', 0],
        ['#14FFFFFF', 0.55],
        ['#26FFFFFF', 1]
      ];
    }
    return [
      ['#99FFFFFF', 0],
      ['#33FFFFFF', 0.55],
      ['#66FFFFFF', 1]
    ];
  }

  private edgeColor(): ResourceColor {
    return this.isDark ? '#66FFFFFF' : '#B3FFFFFF';
  }

  private pillShadow(): ResourceColor {
    return this.isDark ? '#33000000' : '#14000000';
  }

  private enterSelect(): void {
    AppStorage.setOrCreate('homeAction', 'select');
    AppStorage.setOrCreate('homeActionTick', (AppStorage.get<number>('homeActionTick') ?? 0) + 1);
  }

  private toggleView(): void {
    const next: string = this.viewMode === 'list' ? 'grid' : 'list';
    AppStorage.setOrCreate('viewMode', next);
    Prefs.setString('viewMode', next);
  }

  private applySort(mode: string): void {
    AppStorage.setOrCreate('sortMode', mode);
    Prefs.setString('sortMode', mode);
    AppStorage.setOrCreate('refreshTick', (AppStorage.get<number>('refreshTick') ?? 0) + 1);
  }

  @Builder
  sortMenu() {
    Menu() {
      ForEach(SORT_ORDER, (m: string) => {
        MenuItem({ content: SORT_LABELS[m] })
          .selected(normalizeSort(this.sortMode) === m)
          .selectIcon(true)
          .onClick(() => this.applySort(m))
      }, (m: string) => m)
    }
  }

  @Builder
  glassLayer() {
    Column()
      .width('100%')
      .height('100%')
      .backgroundBlurStyle(BlurStyle.COMPONENT_ULTRA_THICK)
      .linearGradient({ angle: 180, colors: this.glassColors() })
  }

  @Builder
  selectPill() {
    Stack() {
      this.glassLayer()
      Column() {
        SymbolGlyph($r('sys.symbol.checkmark_circle'))
          .fontSize(22)
          .fontColor([pal(this.isDark).text])
          .renderingStrategy(SymbolRenderingStrategy.SINGLE)
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)
    }
    .width(40)
    .height(40)
    .borderRadius(20)
    .clip(true)
    .border({ width: 0.5, color: this.edgeColor() })
    .shadow({ radius: 12, color: this.pillShadow(), offsetX: 0, offsetY: 4 })
    .onClick(() => this.enterSelect())
    .accessibilityText('多选')
  }

  @Builder
  sortPill() {
    Stack() {
      this.glassLayer()
      Row({ space: 6 }) {
        Text(this.sortLabel())
          .fontSize(14)
          .fontColor(pal(this.isDark).text)
          .maxLines(1)
        SymbolGlyph($r('sys.symbol.arrowtriangle_down_fill'))
          .fontSize(8)
          .fontColor([pal(this.isDark).text])
          .renderingStrategy(SymbolRenderingStrategy.SINGLE)
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)
    }
    .width(150)
    .height(40)
    .borderRadius(20)
    .clip(true)
    .border({ width: 0.5, color: this.edgeColor() })
    .shadow({ radius: 12, color: this.pillShadow(), offsetX: 0, offsetY: 4 })
    .bindMenu(this.sortMenu, { placement: Placement.Top })
    .accessibilityText('排序：' + this.sortLabel())
  }

  @Builder
  viewPill() {
    Stack() {
      this.glassLayer()
      Column() {
        SymbolGlyph(this.viewMode === 'list' ? $r('sys.symbol.list_bullet') : $r('sys.symbol.square_grid_2x2'))
          .fontSize(20)
          .fontColor([pal(this.isDark).text])
          .renderingStrategy(SymbolRenderingStrategy.SINGLE)
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Center)
    }
    .width(40)
    .height(40)
    .borderRadius(20)
    .clip(true)
    .border({ width: 0.5, color: this.edgeColor() })
    .shadow({ radius: 12, color: this.pillShadow(), offsetX: 0, offsetY: 4 })
    .onClick(() => this.toggleView())
    .accessibilityText('切换显示方式')
  }

  build() {
    Row() {
      this.selectPill()
      Blank()
      this.sortPill()
      Blank()
      this.viewPill()
    }
    .width('100%')
    .height(40)
    .padding({ left: 24, right: 24 })
    .margin({ bottom: Math.max(DOCK_BOTTOM_MARGIN, this.safeBottom + 8) })
    .hitTestBehavior(HitTestMode.Transparent)
  }
}
