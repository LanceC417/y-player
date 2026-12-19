import { uiMaterial } from '@kit.ArkUI';
import { pal } from '../common/Theme';
import { MediaItem } from '../model/MediaItem';
import { LibraryVM, Playlist } from '../viewmodel/LibraryVM';
import { MediaRow } from '../components/MediaRow';
import { YLogger } from '../common/YLogger';

interface ToastSpec {
  message: string;
  duration?: number;
}

// 收藏：本地星标、零账号。作为外壳页的一个 Tab，不再自己持有 Dock。
@Component
export struct FavoritesPage {
  @StorageLink('isDark') isDark: boolean = true;
  @StorageLink('refreshTick') @Watch('onTick') refreshTick: number = 0;
  // 收藏列表本身是数据源：多选「收藏」/ 单条星标后要立刻反映到本页（否则切回来看不到）
  @StorageLink('favorites') @Watch('onTick') favorites: string[] = [];
  @State items: MediaItem[] = [];
  @Prop bottomInset: number = 104;

  private safeToast(opt: ToastSpec): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: opt.message, duration: opt.duration ?? 2000 });
    } catch (err) {
      YLogger.warn('FavoritesPage: toast failed ' + (err as Error).message);
    }
  }

  aboutToAppear(): void {
    this.reload();
  }

  onTick(): void {
    this.reload();
  }

  reload(): void {
    this.items = LibraryVM.favoriteItems();
  }

  // 收藏页内直接取消收藏：列表立刻移除，不进入播放页
  unfavorite(item: MediaItem): void {
    LibraryVM.toggleFavorite(item.uri);
    this.safeToast({ message: '已取消收藏' });
    this.reload();
  }

  async openPlayer(item: MediaItem): Promise<void> {
    // 收藏记录可以保留，但文件已被清除/移出索引时必须提示，不能继续播放
    if (!(await LibraryVM.isPlayable(item.uri))) {
      this.safeToast({ message: '文件已清除，无法播放' });
      return;
    }
    // 与首页一致的兄弟集播放列表：最近/收藏进入也能上/下集与自动连播（N-P1-1）
    const playlist: Playlist = LibraryVM.playlistOf(item);
    const params: Record<string, Object> = {
      'listJson': JSON.stringify(playlist.items),
      'index': playlist.index,
      'resume': LibraryVM.resumeOf(item.uri)
    };
    LibraryVM.recordPlay(item.uri);
    try {
      await this.getUIContext().getRouter().pushUrl({ url: 'pages/PlayerPage', params: params });
    } catch (err) {
      YLogger.warn('FavoritesPage: push player failed ' + (err as Error).message);
    }
  }

  @Builder
  PageHeader() {
    Row() {
          Text($r('app.string.ui_favorites'))
            .fontSize(26)
            .fontWeight(FontWeight.Bold)
            .fontColor(pal(this.isDark).text)
        }
        .width('100%')
        .height(56)
        .padding({ left: 20, right: 20 })

  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Navigation() {


        if (this.items.length > 0) {
          List() {
            ForEach(this.items, (it: MediaItem) => {
              ListItem() {
                MediaRow({
                  item: it,
                  isFavorite: true,
                  progressMs: LibraryVM.progressOf(it.uri),
                  durationMs: LibraryVM.durationOf(it.uri),
                  showFavorite: true,
                  favoriteTappable: true,
                  onTap: (m: MediaItem) => this.openPlayer(m),
                  onFavoriteTap: (m: MediaItem) => this.unfavorite(m)
                })
              }
            }, (it: MediaItem) => `${it.uri}-${it.modifiedTime}`)
          }
          .width('100%')
          .height('100%')
          .contentStartOffset(64)
          .scrollBar(BarState.Off)
          // List padding 不产生尾部滚动空间；contentEndOffset 才能让最后一行滚到 Dock 上方
          .contentEndOffset(this.bottomInset)
        }
      }
      .width('100%')
      .height('100%')
      .title({ builder: this.PageHeader, height: 56 }, { barStyle: BarStyle.STACK,
        backgroundColor: Color.Transparent, systemMaterial: uiMaterial.Material.empty,
        scrollEffectOptions: { scrollEffectType: ScrollEffectType.GRADUAL_BLUR } })
      .hideBackButton(true).hideToolBar(true).mode(NavigationMode.Stack)


      // 空态：整页居中，与首页/最近落点一致
      if (this.items.length === 0) {
        Column({ space: 14 }) {
          SymbolGlyph($r('sys.symbol.star_fill'))
            .fontSize(64)
            .fontColor([pal(this.isDark).sub])
            .fontWeight(FontWeight.Medium)
            .renderingStrategy(SymbolRenderingStrategy.SINGLE)
          Text($r('app.string.ui_no_favorites_yet'))
            .fontSize(14)
            .fontColor(pal(this.isDark).sub)
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .padding({ bottom: this.bottomInset })
        .hitTestBehavior(HitTestMode.None)
      }
    }
    .width('100%')
    .height('100%')
  }
}