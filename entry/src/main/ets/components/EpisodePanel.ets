import { MediaItem } from '../model/MediaItem';
import { MediaDataSource } from '../model/MediaDataSource';

// 选集：右侧悬浮单列列表。
// 语意：当前正在播放的集 = 浅白底 + 白字加粗 + 播放图标；已看完 = 灰字 + 「已看完」。
// 竖屏加宽、底板改为接近不透明，避免和播放画面/播控互相透叠；面板打开时页面会隐藏播控栏。
@Component
export struct EpisodePanel {
  @StorageLink('bp') bp: string = 'md';
  @StorageLink('safeTop') safeTop: number = 0;
  @StorageLink('safeBottom') safeBottom: number = 0;
  @StorageLink('finishedMap') finishedMap: Record<string, boolean> = {};
  items: MediaItem[] = [];
  currentIdx: number = 0;
  onPick: (idx: number) => void = () => {};
  onClose: () => void = () => {};
  private scroller: ListScroller = new ListScroller();
  // 选集也可能上百集：与首页一样用 LazyForEach，只实例化视口附近行（N-P2-13）
  private source: MediaDataSource = new MediaDataSource();

  aboutToAppear(): void {
    this.source.update(this.items);
    setTimeout(() => {
      try {
        this.scroller.scrollToIndex(this.currentIdx, false, ScrollAlign.CENTER);
      } catch (err) {
        // 列表尚未布局
      }
    }, 0);
  }

  private done(it: MediaItem, idx: number): boolean {
    return idx !== this.currentIdx && this.finishedMap[it.uri] === true;
  }

  build() {
    Column({ space: 4 }) {
      Row() {
        Text('选集')
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor('#FFFFFF')
          .layoutWeight(1)
        Text('收起')
          .fontSize(13)
          .fontColor('#A8ACB4')
          .padding({ left: 12, right: 4, top: 10, bottom: 10 })
          .onClick(() => this.onClose())
      }
      .padding({ left: 16, right: 12, top: 10 + this.safeTop, bottom: 6 })

      List({ scroller: this.scroller, space: 2 }) {
        LazyForEach(this.source, (it: MediaItem, idx: number) => {
          ListItem() {
            Row({ space: 8 }) {
              Text((idx + 1).toString())
                .fontSize(12)
                .fontColor(idx === this.currentIdx ? '#FFFFFF' : '#8F949C')
                .width(24)
                .textAlign(TextAlign.End)
              Text(it.name)
                .fontSize(14)
                .fontWeight(idx === this.currentIdx ? FontWeight.Medium : FontWeight.Regular)
                .fontColor(idx === this.currentIdx ? '#FFFFFF' : (this.done(it, idx) ? '#7C8088' : '#D7DAE0'))
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
              if (this.done(it, idx)) {
                Text('已看完')
                  .fontSize(9)
                  .fontColor('#6F747D')
              }
              if (idx === this.currentIdx) {
                SymbolGlyph($r('sys.symbol.play_fill'))
                  .fontSize(11)
                  .fontColor(['#FFFFFF'])
                  .renderingStrategy(SymbolRenderingStrategy.SINGLE)
              }
            }
            .width('100%')
            .padding({ left: 8, right: 8, top: 12, bottom: 12 })
            .borderRadius(8)
            .backgroundColor(idx === this.currentIdx ? '#1FFFFFFF' : Color.Transparent)
            .opacity(this.done(it, idx) ? 0.8 : 1)
            .onClick(() => this.onPick(idx))
          }
          .padding({ left: 6, right: 6 })
        }, (it: MediaItem, idx: number) => it.uri + '|' + idx)
      }
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .padding({ bottom: this.safeBottom })
    }
    // 竖屏加宽，避免长剧名被截断；横屏保持窄面板
    .width(this.bp === 'xs' || this.bp === 'sm' ? '62%' : '36%')
    .height('100%')
    // 接近不透明：不再与播放画面/播控文字互相透叠
    .backgroundColor('#F20B0C0F')
    .border({ width: 0.5, color: '#26FFFFFF' })
    .borderRadius({ topLeft: 18, bottomLeft: 18 })
    .clip(true)
  }
}
