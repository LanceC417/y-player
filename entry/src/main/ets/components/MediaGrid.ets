import { image } from '@kit.ImageKit';
import { pal } from '../common/Theme';
import { MediaItem, MediaKind } from '../model/MediaItem';
import { fmtClock, fmtDate } from '../common/Format';
import { ThumbnailService, THUMB_WIDTH, THUMB_HEIGHT } from '../service/ThumbnailService';

// 宫格项：视频封面（首帧）+ 名称 + 时间；有进度时在封面上加「继续」角标。
// 「已看完」灰化只属于播放页选集，首页宫格不再整体置灰（第一轮用户反馈）。
// 首页用 scope=true：选中态订阅 AppStorage，避免 LazyForEach 重建。
@Component
export struct MediaGrid {
  @StorageLink('isDark') isDark: boolean = true;
  @StorageLink('homeSelecting') homeSelecting: boolean = false;
  @StorageLink('homeSelectedUris') homeSelectedUris: string[] = [];
  item: MediaItem = {} as MediaItem;
  selectMode: boolean = false;
  selected: boolean = false;
  scope: boolean = false;
  progressMs: number = 0;
  durationMs: number = 0;
  finished: boolean = false;
  onTap: (item: MediaItem) => void = () => {};
  onLongPress: (item: MediaItem) => void = () => {};
  @State thumb: image.PixelMap | undefined = undefined;
  // 缩略图引用租约：显示期间不允许 LRU 释放正在显示的 PixelMap（N-P1-3）
  private refHeld: boolean = false;
  private alive: boolean = true;
  private thumbKey: string = '';

  aboutToAppear(): void {
    if (this.item.kind === MediaKind.Video) {
      const key: string = ThumbnailService.keyOf(this.item.uri, THUMB_WIDTH, THUMB_HEIGHT, this.item.modifiedTime);
      const hit: image.PixelMap | undefined = ThumbnailService.cached(
        this.item.uri, this.item.modifiedTime, THUMB_WIDTH, THUMB_HEIGHT);
      if (hit !== undefined) {
        this.thumb = hit;
        this.thumbKey = key;
        this.refHeld = true;
        return;
      }
      // 统一按 16:10 解码；显示端用 Contain：保持原比例，竖屏留左右、横屏留上下，不拉伸不裁切
      ThumbnailService.load(this.item.uri, THUMB_WIDTH, THUMB_HEIGHT, this.item.modifiedTime).then((pm: image.PixelMap | null) => {
        if (pm === null) {
          return;
        }
        if (!this.alive) {
          ThumbnailService.releaseKey(key);
          return;
        }
        this.thumb = pm;
        this.thumbKey = key;
        this.refHeld = true;
      });
    }
  }

  aboutToDisappear(): void {
    this.alive = false;
    if (this.refHeld) {
      ThumbnailService.releaseKey(this.thumbKey);
      this.refHeld = false;
      this.thumbKey = '';
    }
  }

  private inSelectMode(): boolean {
    return this.scope ? this.homeSelecting : this.selectMode;
  }

  private isSel(): boolean {
    return this.scope ? this.homeSelectedUris.includes(this.item.uri) : this.selected;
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
        .height('100%')
        .justifyContent(FlexAlign.Center)
      } else if (this.thumb !== undefined) {
        Image(this.thumb)
          .width('100%')
          .height('100%')
          .objectFit(ImageFit.Contain)
          .borderRadius(10)
          .backgroundColor(pal(this.isDark).surfaceAlt)
      } else {
        Column() {
          Text(this.item.ext.length > 0 ? this.item.ext.toUpperCase() : 'VID')
            .fontSize(11)
            .fontColor(pal(this.isDark).sub)
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .borderRadius(10)
        .backgroundColor(pal(this.isDark).surfaceAlt)
      }

      if (!this.inSelectMode() && this.badgeText().length > 0) {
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
    .aspectRatio(1.6)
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

        Text(this.item.unavailable === true
          ? '授权已失效'
          : (this.item.transient === true ? '仅本次 · ' + fmtDate(this.item.modifiedTime) : fmtDate(this.item.modifiedTime)))
          .fontSize(10)
          .fontColor(this.item.unavailable === true ? '#E84026' : pal(this.isDark).sub)
      }
      .width('100%')
      .alignItems(HorizontalAlign.Center)

      if (this.inSelectMode()) {
        SymbolGlyph(this.isSel() ? $r('sys.symbol.checkmark_circle_fill') : $r('sys.symbol.checkmark_circle'))
          .fontSize(22)
          .fontColor([this.isSel() ? pal(this.isDark).accent : pal(this.isDark).sub])
          .renderingStrategy(SymbolRenderingStrategy.SINGLE)
          .margin({ top: 2, right: 2 })
      }
    }
    .width('100%')
    .onClick(() => this.onTap(this.item))
    .gesture(LongPressGesture({ repeat: false, duration: 420 }).onAction(() => this.onLongPress(this.item)))
  }
}
