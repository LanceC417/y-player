import { MediaItem } from '../model/MediaItem';
import { GLASS_THIN } from '../common/Glass';

// 选集：右侧悬浮单列列表（悬浮层，非全屏）。
// 语意只有一条：当前正在播放的集 = 整行浅白底 + 白字加粗 + 播放图标；
// 不再显示进度条/已看完（进度与完成状态属于播放页列表之外的信息，避免和选中态混淆）。
@Component
export struct EpisodePanel {
  @StorageLink('bp') bp: string = 'md';
  @StorageLink('safeBottom') safeBottom: number = 0;
  items: MediaItem[] = [];
  currentIdx: number = 0;
  onPick: (idx: number) => void = () => {};
  onClose: () => void = () => {};

  build() {
    Column({ space: 4 }) {
      Row() {
        Text('选集')
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor('#FFFFFF')
          .layoutWeight(1)
        Text('收起')
          .fontSize(13)
          .fontColor('#A8ACB4')
          .onClick(() => this.onClose())
      }
      .padding({ left: 14, right: 14, top: 12, bottom: 8 })

      List({ space: 2 }) {
        ForEach(this.items, (it: MediaItem, idx: number) => {
          ListItem() {
            Row({ space: 8 }) {
              Text((idx + 1).toString())
                .fontSize(12)
                .fontColor(idx === this.currentIdx ? '#FFFFFF' : '#8F949C')
                .width(22)
                .textAlign(TextAlign.End)
              Text(it.name)
                .fontSize(13)
                .fontWeight(idx === this.currentIdx ? FontWeight.Medium : FontWeight.Regular)
                .fontColor(idx === this.currentIdx ? '#FFFFFF' : '#D7DAE0')
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
              if (idx === this.currentIdx) {
                SymbolGlyph($r('sys.symbol.play_fill'))
                  .fontSize(11)
                  .fontColor(['#FFFFFF'])
                  .renderingStrategy(SymbolRenderingStrategy.SINGLE)
              }
            }
            .width('100%')
            .padding({ left: 8, right: 8, top: 11, bottom: 11 })
            .borderRadius(8)
            .backgroundColor(idx === this.currentIdx ? '#1FFFFFFF' : Color.Transparent)
            .onClick(() => this.onPick(idx))
          }
          .padding({ left: 6, right: 6 })
        }, (it: MediaItem, idx: number) => it.uri + idx)
      }
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .padding({ bottom: this.safeBottom })
    }
    .width(this.bp === 'xs' || this.bp === 'sm' ? '46%' : '36%')
    .height('100%')
    .backgroundColor('#80000000')
    .border({ width: 0.5, color: '#26FFFFFF' })
    .systemMaterial(GLASS_THIN)
  }
}
