import { image } from '@kit.ImageKit';
import { pal } from '../common/Theme';
import { MediaItem, MediaKind } from '../model/MediaItem';
import { fmtClock, fmtDate } from './MediaRow';
import { ThumbnailService } from '../service/ThumbnailService';

// 宫格项：视频封面（首帧）+ 名称 + 时间；有进度/已看完时在封面上加角标并整体置灰。
@Component
export struct MediaGrid {
  @StorageLink('isDark') isDark: boolean = true;
  item: MediaItem = {} as MediaItem;
  selectMode: boolean = false;
  selected: boolean = false;
  progressMs: number = 0;
  durationMs: number = 0;
  finished: boolean = false;
  onTap: (item: MediaItem) => void = () => {};
  onLongPress: (item: MediaItem) => void = () => {};
  @State thumb: image.PixelMap | undefined = undefined;

  aboutToAppear(): void {
    if (this.item.kind === MediaKind.Video) {
      const hit: image.PixelMap | undefined = ThumbnailService.cached(this.item.uri);
      if (hit !== undefined) {
        this.thumb = hit;
        return;
      }
      ThumbnailService.load(this.item.uri, 220, 132).then((pm: image.PixelMap | null) => {
        if (pm !== null) {
          this.thumb = pm;
        }
      });
    }
  }

  // 文件目录列表不显示「已看完」；只看进度角标（播完灰化只属于播放页选集）
  private badgeText(): string {
    if (this.progressMs > 3000 && !this.finished) {
      return '继续 ' + fmtClock(this.progressMs);
    }
    return '';
  }

  @Builder
  cover() {
    Stack({ alignContent: Alignment.BottomStart }) {
      if (this.item.kind === MediaKind.Folder) {
        Column() {
          SymbolGlyph($r('sys.symbol.folder_fill'))
            .fontSize(66)
            .fontColor([pal(this.isDark).accent])
            .renderingStrategy(SymbolRenderingStrategy.SINGLE)
        }
        .width('100%')
        .height(64)
        .justifyContent(FlexAlign.Center)
      } else if (this.thumb !== undefined) {
        Image(this.thumb)
          .width('100%')
          .height(64)
          .objectFit(ImageFit.Cover)
          .borderRadius(10)
      } else {
        Column() {
          Text(this.item.ext.length > 0 ? this.item.ext.toUpperCase() : 'VID')
            .fontSize(11)
            .fontColor(pal(this.isDark).sub)
        }
        .width('100%')
        .height(64)
        .justifyContent(FlexAlign.Center)
        .borderRadius(10)
        .backgroundColor(pal(this.isDark).surfaceAlt)
      }

      if (!this.selectMode && this.badgeText().length > 0) {
        Text(this.badgeText())
          .fontSize(10)
          .fontColor('#FFFFFF')
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .borderRadius(6)
          .backgroundColor(this.finished ? '#99000000' : '#CC000000')
          .margin({ left: 6, bottom: 6 })
      }
    }
    .width('100%')
    .height(64)
    .clip(true)
  }

  build() {
    Stack({ alignContent: Alignment.TopEnd }) {
      Column({ space: 7 }) {
        this.cover()

        Text(this.item.name)
          .fontSize(12)
          .fontColor(pal(this.isDark).text)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .textAlign(TextAlign.Center)
          .width('100%')

        Text(fmtDate(this.item.modifiedTime))
          .fontSize(10)
          .fontColor(pal(this.isDark).sub)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Center)

      if (this.selectMode) {
        SymbolGlyph(this.selected ? $r('sys.symbol.checkmark_circle_fill') : $r('sys.symbol.checkmark_circle'))
          .fontSize(22)
          .fontColor([this.selected ? pal(this.isDark).accent : pal(this.isDark).sub])
          .renderingStrategy(SymbolRenderingStrategy.SINGLE)
          .margin({ top: 2, right: 2 })
      }
    }
    .width('100%')
    .onClick(() => this.onTap(this.item))
    .gesture(LongPressGesture({ repeat: false, duration: 420 }).onAction(() => this.onLongPress(this.item)))
  }
}