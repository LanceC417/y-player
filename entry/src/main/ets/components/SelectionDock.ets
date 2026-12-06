import { DividerMode, HdsTabs, hdsMaterial } from '@kit.UIDesignKit';
import { pal } from '../common/Theme';
import {
  DOCK_BAR_HEIGHT,
  DOCK_BOTTOM_MARGIN,
  DOCK_ICON_SIZE,
  DOCK_ITEM_HEIGHT,
  DOCK_ITEM_WIDTH,
  DOCK_LABEL_SIZE
} from '../common/Constants';

// 多选态底部胶囊：只有「收藏 / 移除」两项。
// 仍然用 HdsTabs + barFloatingStyle 绘制（沉浸光感只在 Tabs 底部 TabBar 等范围内生效），
// 宿主高度 88、透明遮罩，与主 Dock 同一套参数，切换时观感一致。
// 只占自身高度：不再铺满全屏 + Transparent，避免点「收藏/删除」穿透到下层列表（P1-7）。
@Component
export struct SelectionDock {
  @StorageLink('isDark') isDark: boolean = true;
  onAction: (action: string) => void = () => {};

  @Builder
  item(label: string, symbol: Resource, act: string, isDanger: boolean) {
    Column({ space: 1 }) {
      SymbolGlyph(symbol)
        .fontSize(DOCK_ICON_SIZE)
        .renderingStrategy(SymbolRenderingStrategy.SINGLE)
        .fontColor([isDanger ? '#E84026' : pal(this.isDark).accent])
      Text(label)
        .fontSize(DOCK_LABEL_SIZE)
        .fontWeight(FontWeight.Medium)
        .fontColor(isDanger ? '#E84026' : pal(this.isDark).accent)
    }
    .width(DOCK_ITEM_WIDTH)
    .height(DOCK_ITEM_HEIGHT)
    .justifyContent(FlexAlign.Center)
    .onClick(() => this.onAction(act))
    .accessibilityText(label)
  }

  @Builder
  emptyContent() {
    Column()
      .width('100%')
      .height('100%')
      .backgroundColor(Color.Transparent)
  }

  build() {
    Column() {
      HdsTabs({ barPosition: BarPosition.End }) {
        TabContent() {
          this.emptyContent()
        }
        .backgroundColor(Color.Transparent)
        .tabBar(this.item('收藏', $r('sys.symbol.star_fill'), 'favorite', false))

        TabContent() {
          this.emptyContent()
        }
        .backgroundColor(Color.Transparent)
        // 默认动作是「移出片库」（不删文件）；删除磁盘文件在确认弹窗里作为显式次级操作
        .tabBar(this.item('移除', $r('sys.symbol.eye_slash'), 'remove', false))
      }
      .width('100%')
      .height(88)
      .backgroundColor(Color.Transparent)
      .barMode(BarMode.Fixed)
      .barHeight(DOCK_BAR_HEIGHT)
      .barOverlap(true)
      .barPosition(BarPosition.End)
      .divider({ mode: DividerMode.NONE })
      .vertical(false)
      .scrollable(false)
      .barFloatingStyle({
        barWidth: { smallWidth: 176, mediumWidth: 184, largeWidth: 192 },
        barBottomMargin: DOCK_BOTTOM_MARGIN,
        gradientMask: { maskColor: Color.Transparent, maskHeight: 88 },
        adaptToHandedness: false,
        systemMaterialEffect: {
          materialType: hdsMaterial.MaterialType.IMMERSIVE,
          materialLevel: hdsMaterial.MaterialLevel.EXQUISITE
        },
        thermoCtrl: true
      })
    }
    .width('100%')
    .height(88)
  }
}
