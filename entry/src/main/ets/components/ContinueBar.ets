import { pal } from '../common/Theme';
import { MediaItem } from '../model/MediaItem';

// 续播条：片名 + 进度线 + 一键继续（无续播记录时不显示）。
@Component
export struct ContinueBar {
  @StorageLink('isDark') isDark: boolean = true;
  item: MediaItem = {} as MediaItem;
  progressMs: number = 0;
  onContinue: () => void = () => {};

  build() {
    Column({ space: 8 }) {
      Row() {
        Text(this.item.name)
          .fontSize(14)
          .fontColor(pal(this.isDark).text)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Text('继续播放')
          .fontSize(13)
          .fontColor(pal(this.isDark).onAccent)
          .backgroundColor(pal(this.isDark).accent)
          .borderRadius(14)
          .padding({ left: 12, right: 12, top: 5, bottom: 5 })
          .onClick(() => this.onContinue())
      }
      .width('100%')

      Progress({ value: this.progressMs > 0 ? 1 : 0, total: 1, type: ProgressType.Linear })
        .color(pal(this.isDark).accent)
        .width('100%')
    }
    .padding(12)
    .borderRadius(14)
    .backgroundColor(pal(this.isDark).surface)
    .border({ width: 0.5, color: pal(this.isDark).line })
    .width('100%')
  }
}
