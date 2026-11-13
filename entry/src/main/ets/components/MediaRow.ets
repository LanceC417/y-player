import { image } from '@kit.ImageKit';
import { pal } from '../common/Theme';
import { MediaItem, MediaKind } from '../model/MediaItem';
import { ThumbnailService } from '../service/ThumbnailService';

function fmtSize(bytes: number): string {
  if (bytes <= 0) {
    return '';
  }
  const mb: number = bytes / 1048576;
  return mb >= 1024 ? (mb / 1024).toFixed(1) + ' GB' : mb.toFixed(1) + ' MB';
}

export function fmtDate(ms: number): string {
  if (ms <= 0) {
    return '';
  }
  const d: Date = new Date(ms);
  const m: number = d.getMonth() + 1;
  const day: number = d.getDate();
  return d.getFullYear() + '/' + (m < 10 ? '0' + m : m) + '/' + (day < 10 ? '0' + day : day);
}

export function fmtClock(ms: number): string {
  const total: number = Math.max(0, Math.floor(ms / 1000));
  const h: number = Math.floor(total / 3600);
  const m: number = Math.floor((total % 3600) / 60);
  const s: number = total % 60;
  const mm: string = (m < 10 ? '0' : '') + m;
  const ss: string = (s < 10 ? '0' : '') + s;
  return h > 0 ? h + ':' + mm + ':' + ss : mm + ':' + ss;
}

export function metaOf(item: MediaItem): string {
  if (item.kind === MediaKind.Folder) {
    return fmtDate(item.modifiedTime);
  }
  const ext: string = item.ext.length > 0 ? item.ext.toUpperCase() : 'VIDEO';
  const size: string = fmtSize(item.size);
  const date: string = fmtDate(item.modifiedTime);
  return size.length > 0 ? ext + ' · ' + size + ' · ' + date : ext + ' · ' + date;
}

// 列表行：封面（视频首帧）+ 名称 + 元信息；
// 有进度显示「继续 03:21 / 45:00」，看完显示「已看完」并整体置灰；多选态左侧换成勾选圈。
@Component
export struct MediaRow {
  @StorageLink('isDark') isDark: boolean = true;
  item: MediaItem = {} as MediaItem;
  isFavorite: boolean = false;
  selectMode: boolean = false;
  selected: boolean = false;
  showFavorite: boolean = false;
  favoriteTappable: boolean = false;
  progressMs: number = 0;
  durationMs: number = 0;
  finished: boolean = false;
  onTap: (item: MediaItem) => void = () => {};
  onLongPress: (item: MediaItem) => void = () => {};
  onFavoriteTap: (item: MediaItem) => void = () => {};
  @State thumb: image.PixelMap | undefined = undefined;

  aboutToAppear(): void {
    if (this.item.kind === MediaKind.Video) {
      const hit: image.PixelMap | undefined = ThumbnailService.cached(this.item.uri);
      if (hit !== undefined) {
        this.thumb = hit;
        return;
      }
      ThumbnailService.load(this.item.uri, 160, 108).then((pm: image.PixelMap | null) => {
        if (pm !== null) {
          this.thumb = pm;
        }
      });
    }
  }

  private subText(): string {
    if (this.item.kind === MediaKind.Folder) {
      return fmtDate(this.item.modifiedTime);
    }
    if (this.progressMs > 3000) {
      const tail: string = this.durationMs > 0
        ? fmtClock(this.progressMs) + ' / ' + fmtClock(this.durationMs)
        : fmtClock(this.progressMs);
      return '继续 ' + tail + ' · ' + metaOf(this.item);
    }
    return metaOf(this.item);
  }

  @Builder
  cover() {
    if (this.item.kind === MediaKind.Folder) {
      // 文件夹只用图形本身，不铺灰色/彩色底板
      SymbolGlyph($r('sys.symbol.folder_fill'))
        .fontSize(44)
        .fontColor([pal(this.isDark).accent])
        .renderingStrategy(SymbolRenderingStrategy.SINGLE)
        .width(56)
        .height(40)
    } else {
      Stack() {
        if (this.thumb !== undefined) {
          Image(this.thumb)
            .width(56)
            .height(38)
            .objectFit(ImageFit.Cover)
            .borderRadius(9)
        } else {
          Text(this.item.ext.length > 0 ? this.item.ext.toUpperCase() : 'VID')
            .fontSize(10)
            .fontColor(pal(this.isDark).sub)
        }
      }
      .width(56)
      .height(38)
      .borderRadius(9)
      .backgroundColor(pal(this.isDark).surfaceAlt)
      .clip(true)
    }
  }

  build() {
    Row({ space: 14 }) {
      if (this.selectMode) {
        Stack() {
          SymbolGlyph(this.selected ? $r('sys.symbol.checkmark_circle_fill') : $r('sys.symbol.checkmark_circle'))
            .fontSize(22)
            .fontColor([this.selected ? pal(this.isDark).accent : pal(this.isDark).sub])
            .renderingStrategy(SymbolRenderingStrategy.SINGLE)
        }
        .width(24)
      }

      this.cover()

      Column({ space: 3 }) {
        Text(this.item.name)
          .fontSize(15)
          .fontColor(pal(this.isDark).text)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(this.subText())
          .fontSize(11)
          .fontColor(this.progressMs > 3000 ? pal(this.isDark).accent : pal(this.isDark).sub)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      if (!this.selectMode) {
        if (this.showFavorite && this.isFavorite) {
          if (this.favoriteTappable) {
            Stack() {
              SymbolGlyph($r('sys.symbol.star_fill'))
                .fontSize(20)
                .fontColor([pal(this.isDark).accent])
                .renderingStrategy(SymbolRenderingStrategy.SINGLE)
            }
            .width(44)
            .height(44)
            .borderRadius(22)
            .hitTestBehavior(HitTestMode.Block)
            .onClick(() => this.onFavoriteTap(this.item))
            .accessibilityText('取消收藏')
          }
        }
        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(13)
          .fontColor([pal(this.isDark).sub])
          .renderingStrategy(SymbolRenderingStrategy.SINGLE)
      }
    }
    .width('100%')
    .height(64)
    .padding({ left: 20, right: 20 })
    .onClick(() => this.onTap(this.item))
    .gesture(LongPressGesture({ repeat: false, duration: 420 }).onAction(() => this.onLongPress(this.item)))
  }
}