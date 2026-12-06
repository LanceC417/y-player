import { pal } from '../common/Theme';
import { LibraryVM } from '../viewmodel/LibraryVM';
import { MediaScanner } from '../model/MediaScanner';
import { YLogger } from '../common/YLogger';

interface HiddenRow {
  uri: string;
  name: string;
}

interface ToastSpec {
  message: string;
  duration?: number;
}

// 设置页「已移除的条目」：软删除（N-P1-4）后的恢复入口（N-P1-5）。
// 恢复会解除 hiddenUris、重新激活外部授权并完整重扫；清空只清记录，不动磁盘。
@Component
export struct RemovedItemsPanel {
  @StorageLink('isDark') isDark: boolean = true;
  @StorageLink('hiddenUris') @Watch('onHiddenChanged') hiddenUris: string[] = [];
  @State rows: HiddenRow[] = [];
  @State busy: boolean = false;
  onClose: () => void = () => {};

  private safeToast(opt: ToastSpec): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: opt.message, duration: opt.duration ?? 2000 });
    } catch (err) {
      YLogger.warn('RemovedItemsPanel: toast failed ' + (err as Error).message);
    }
  }

  aboutToAppear(): void {
    this.reload();
  }

  onHiddenChanged(): void {
    this.reload();
  }

  private reload(): void {
    const next: HiddenRow[] = [];
    for (const uri of this.hiddenUris) {
      next.push({ uri: uri, name: MediaScanner.baseName(uri) });
    }
    this.rows = next;
  }

  private async restore(uris: string[]): Promise<void> {
    if (uris.length === 0 || this.busy) {
      return;
    }
    this.busy = true;
    try {
      const n: number = await LibraryVM.restoreHidden(uris);
      this.safeToast({
        message: n > 0 ? '已恢复 ' + n + ' 项' : '已解除移除记录；若授权已失效，请在列表中点按重新导入'
      });
    } catch (err) {
      this.safeToast({ message: '恢复失败：' + (err as Error).message });
    } finally {
      this.busy = false;
      this.reload();
    }
  }

  private async clearAll(): Promise<void> {
    if (this.busy) {
      return;
    }
    this.busy = true;
    try {
      await LibraryVM.clearHidden();
      this.safeToast({ message: '已清空移除记录并重新扫描' });
    } catch (err) {
      this.safeToast({ message: '清空失败：' + (err as Error).message });
    } finally {
      this.busy = false;
      this.reload();
    }
  }

  @Builder
  rowView(row: HiddenRow) {
    Row({ space: 10 }) {
      SymbolGlyph($r('sys.symbol.eye_slash'))
        .fontSize(18)
        .fontColor([pal(this.isDark).sub])
        .renderingStrategy(SymbolRenderingStrategy.SINGLE)
      Column({ space: 2 }) {
        Text(row.name)
          .fontSize(15)
          .fontColor(pal(this.isDark).text)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text('已移出片库 · 文件仍在磁盘上 · 重启后不会自动出现')
          .fontSize(10)
          .fontColor(pal(this.isDark).sub)
          .maxLines(1)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      Text('恢复')
        .fontSize(13)
        .fontColor(pal(this.isDark).accent)
        .height(40)
        .padding({ left: 12, right: 8 })
        .onClick(() => this.restore([row.uri]))
        .accessibilityText('恢复 ' + row.name)
    }
    .width('100%')
    .padding({ left: 16, right: 8, top: 8, bottom: 8 })
  }

  build() {
    Column() {
      Row() {
        Text('已移除的条目')
          .fontSize(18)
          .fontWeight(FontWeight.Bold)
          .fontColor(pal(this.isDark).text)
          .layoutWeight(1)
        Text('关闭')
          .fontSize(13)
          .fontColor(pal(this.isDark).sub)
          .height(40)
          .padding({ left: 12, right: 8 })
          .onClick(() => this.onClose())
          .accessibilityText('关闭已移除条目')
      }
      .width('100%')
      .padding({ left: 16, right: 8, top: 6 })

      Text('这里只记录「移出片库」的条目，不会删除磁盘文件。重启后不会自动恢复；点「恢复」手动加入片库。外部目录若授权已失效，会显示「点按重新导入」。')
        .fontSize(11)
        .lineHeight(17)
        .fontColor(pal(this.isDark).sub)
        .padding({ left: 16, right: 16, top: 6, bottom: 10 })

      if (this.rows.length > 0) {
        List() {
          ForEach(this.rows, (row: HiddenRow) => {
            ListItem() {
              this.rowView(row)
            }
          }, (row: HiddenRow) => row.uri)
        }
        .width('100%')
        .layoutWeight(1)
        .scrollBar(BarState.Off)

        Row({ space: 12 }) {
          Button(this.busy ? '处理中…' : '全部恢复')
            .type(ButtonType.Normal)
            .height(38)
            .borderRadius(19)
            .fontSize(13)
            .fontColor(pal(this.isDark).onAccent)
            .backgroundColor(pal(this.isDark).accent)
            .enabled(!this.busy)
            .onClick(() => this.restore(this.hiddenUris.slice()))
          Button('清空记录并重扫')
            .type(ButtonType.Normal)
            .height(38)
            .borderRadius(19)
            .fontSize(13)
            .fontColor(pal(this.isDark).sub)
            .backgroundColor(this.isDark ? '#1FFFFFFF' : '#0F000000')
            .enabled(!this.busy)
            .onClick(() => this.clearAll())
        }
        .width('100%')
        .justifyContent(FlexAlign.End)
        .padding({ left: 16, right: 16, top: 6, bottom: 12 })
      } else {
        Column({ space: 10 }) {
          SymbolGlyph($r('sys.symbol.checkmark_circle'))
            .fontSize(44)
            .fontColor([pal(this.isDark).sub])
            .renderingStrategy(SymbolRenderingStrategy.SINGLE)
          Text('没有已移除的条目')
            .fontSize(13)
            .fontColor(pal(this.isDark).sub)
        }
        .width('100%')
        .layoutWeight(1)
        .justifyContent(FlexAlign.Center)
        .padding({ bottom: 24 })
      }
    }
    .width('88%')
    .constraintSize({ maxWidth: 560, maxHeight: '72%' })
    .borderRadius(20)
    .backgroundColor(pal(this.isDark).surface)
    .clip(true)
  }
}
