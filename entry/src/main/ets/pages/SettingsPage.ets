import { common } from '@kit.AbilityKit';
import { PiPWindow } from '@kit.ArkUI';
import { pal, ThemeManager } from '../common/Theme';
import { VERSION, SPEEDS } from '../common/Constants';
import { LibraryVM } from '../viewmodel/LibraryVM';
import { Prefs } from '../service/Prefs';
import { PrivacyPolicyPanel } from '../components/PrivacyPolicyPanel';
import { RemovedItemsPanel } from '../components/RemovedItemsPanel';
import { ThumbnailService } from '../service/ThumbnailService';
import { YLogger } from '../common/YLogger';

interface ToastSpec {
  message: string;
  duration?: number;
}

// 设置页严格「分类分行」：分类小标题左对齐在卡片上方，卡片内每行纯文字，
// 右侧只读灰字 / 下拉 / 按钮；行高 56，不加分隔线，靠留白分组。
//
// 轮次 7（用户反馈）：
//  · 主题 / 默认倍速不再用胶囊 Select（割裂），改成和首页排序一致的原生菜单：
//    文本 + 下三角触发，菜单里「最前方打勾」，不加任何底色；
//  · 「重新扫描索引 / 画中画·闪控窗」不是选项，改成矩形按钮（圆角 8 + 轻阴影），不再用箭头误导。
const THEME_MODES: string[] = ['system', 'light', 'dark'];
const THEME_LABELS: Record<string, string> = {
  'system': '跟随系统',
  'light': '浅色',
  'dark': '深色'
};

@Component
export struct SettingsPage {
  @StorageLink('isDark') isDark: boolean = true;
  @StorageLink('themeMode') themeMode: string = 'system';
  @StorageLink('defaultSpeedIdx') defaultSpeedIdx: number = 1;
  @StorageLink('scanError') scanError: string = '';
  @StorageLink('hiddenUris') hiddenUris: string[] = [];
  @Prop bottomInset: number = 88;
  @State showPolicy: boolean = false;
  @State showRemoved: boolean = false;

  private safeToast(opt: ToastSpec): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: opt.message, duration: opt.duration ?? 2000 });
    } catch (err) {
      YLogger.warn('SettingsPage: toast failed ' + (err as Error).message);
    }
  }

  private themeIndex(): number {
    const i: number = THEME_MODES.indexOf(this.themeMode);
    return i >= 0 ? i : 0;
  }

  private accentSurface(): ResourceColor {
    return this.isDark ? '#33FFB800' : '#1FF0A000';
  }

  private neutralSurface(): ResourceColor {
    return this.isDark ? '#1FFFFFFF' : '#0F000000';
  }

  private buttonShadow(): ShadowOptions {
    return {
      radius: 6,
      color: this.isDark ? 'rgba(0,0,0,0.55)' : 'rgba(20,30,60,0.16)',
      offsetX: 0,
      offsetY: 2
    };
  }

  @Builder
  sectionTitle(t: string) {
    Text(t)
      .fontSize(13)
      .fontColor(pal(this.isDark).sub)
      .width('100%')
      .textAlign(TextAlign.Start)
      .margin({ bottom: 8 })
  }

  // 只读行：右侧灰色说明
  @Builder
  rowValue(title: string, value: ResourceStr) {
    Row() {
      Text(title)
        .fontSize(16)
        .fontColor(pal(this.isDark).text)
      Blank()
      Text(value)
        .fontSize(13)
        .fontColor(pal(this.isDark).sub)
        .textAlign(TextAlign.End)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .constraintSize({ maxWidth: '62%' })
        .margin({ left: 12 })
    }
    .width('100%')
    .height(56)
    .padding({ left: 16, right: 16 })
  }

  // 下拉触发器：主题色高亮 = 明确「可点」；菜单绑在触发器自身并居中展开 → 与控件对齐，不再异位
  @Builder
  themeRow() {
    Row() {
      Text('主题')
        .fontSize(16)
        .fontColor(pal(this.isDark).text)
      Blank()
      Row({ space: 6 }) {
        Text(THEME_LABELS[this.themeMode])
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(pal(this.isDark).accent)
          .maxLines(1)
        SymbolGlyph($r('sys.symbol.arrowtriangle_down_fill'))
          .fontSize(8)
          .fontColor([pal(this.isDark).accent])
          .renderingStrategy(SymbolRenderingStrategy.SINGLE)
      }
      .height(32)
      .padding({ left: 8, right: 8 })
      .bindMenu(this.themeMenu, { placement: Placement.Bottom })
    }
    .width('100%')
    .height(56)
    .padding({ left: 16, right: 16 })
  }

  // 菜单：与首页排序完全一致（MenuItem.selected + selectIcon → 最前方打勾，无底色）
  @Builder
  themeMenu() {
    Menu() {
      ForEach(THEME_MODES, (m: string) => {
        MenuItem({ content: THEME_LABELS[m] })
          .selected(this.themeMode === m)
          .selectIcon(true)
          .onClick(() => {
            AppStorage.setOrCreate('themeMode', m);
            Prefs.setString('themeMode', m);
            ThemeManager.apply(this.getUIContext().getHostContext() as common.UIAbilityContext);
          })
      }, (m: string) => m)
    }
  }

  @Builder
  speedRow() {
    Row() {
      Text('默认倍速')
        .fontSize(16)
        .fontColor(pal(this.isDark).text)
      Blank()
      Row({ space: 6 }) {
        Text(SPEEDS[this.defaultSpeedIdx] + '×')
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(pal(this.isDark).accent)
          .maxLines(1)
        SymbolGlyph($r('sys.symbol.arrowtriangle_down_fill'))
          .fontSize(8)
          .fontColor([pal(this.isDark).accent])
          .renderingStrategy(SymbolRenderingStrategy.SINGLE)
      }
      .height(32)
      .padding({ left: 8, right: 8 })
      .bindMenu(this.speedMenu, { placement: Placement.Bottom })
    }
    .width('100%')
    .height(56)
    .padding({ left: 16, right: 16 })
  }

  @Builder
  speedMenu() {
    Menu() {
      ForEach(SPEEDS, (s: number, i: number) => {
        MenuItem({ content: s + '×' })
          .selected(this.defaultSpeedIdx === i)
          .selectIcon(true)
          .onClick(() => {
            AppStorage.setOrCreate('defaultSpeedIdx', i);
            Prefs.setString('defaultSpeedIdx', i.toString());
          })
      }, (s: number) => s.toString())
    }
  }

  // 动作行：矩形按钮 + 轻阴影（让用户一眼看出「这是按钮」，而不是特殊底色的属性）
  // 参考 antd primary button：实心主色 + 反色文字 + 12 圆角，矩形但不是胶囊
  @Builder
  actionButton(label: string, isPrimary: boolean, onTap: () => void) {
    Button(label)
      .type(ButtonType.Normal)
      .height(32)
      .padding({ left: 18, right: 18 })
      .borderRadius(8)
      .fontSize(13)
      .fontWeight(FontWeight.Medium)
      .fontColor(isPrimary ? pal(this.isDark).onAccent : pal(this.isDark).sub)
      .backgroundColor(isPrimary ? pal(this.isDark).accent : this.neutralSurface())
      .shadow(this.buttonShadow())
      .onClick(() => onTap())
  }

  @Builder
  defaultDirRow() {
    Column({ space: 3 }) {
      Text('默认工作目录')
        .fontSize(16)
        .fontColor(pal(this.isDark).text)
      Text('优先 Download/YPlayer；为空时沿用有片源的旧目录')
        .fontSize(11)
        .fontColor(pal(this.isDark).sub)
      Text('当前：' + LibraryVM.rootLabel())
        .fontSize(11)
        .fontColor(pal(this.isDark).sub)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 16, right: 16, top: 10, bottom: 10 })
  }

  @Builder
  rescanRow() {
    Row() {
      Column({ space: 3 }) {
        Text('重新扫描索引')
          .fontSize(16)
          .fontColor(pal(this.isDark).text)
        Text('文件变动 / 授权恢复后刷新片库')
          .fontSize(11)
          .fontColor(pal(this.isDark).sub)
      }
      .alignItems(HorizontalAlign.Start)
      Blank()
      this.actionButton('立即执行', true, () => this.rescan())
    }
    .width('100%')
    .height(64)
    .padding({ left: 16, right: 16 })
  }

  // 已移除条目恢复入口（N-P1-5）：只打开面板，列表/恢复/清空都在面板内完成
  @Builder
  removedRow() {
    Row() {
      Column({ space: 3 }) {
        Text('已移除的条目')
          .fontSize(16)
          .fontColor(pal(this.isDark).text)
        Text('「从列表移除」后可在这里找回；不会删除磁盘文件')
          .fontSize(11)
          .fontColor(pal(this.isDark).sub)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      Blank()
      this.actionButton('管理（' + this.hiddenUris.length + '）', false, () => {
        this.showRemoved = true;
      })
    }
    .width('100%')
    .height(64)
    .padding({ left: 16, right: 16 })
  }

  // 缩略图磁盘缓存清理入口（N-P2-11）
  @Builder
  thumbCacheRow() {
    Row() {
      Column({ space: 3 }) {
        Text('缩略图磁盘缓存')
          .fontSize(16)
          .fontColor(pal(this.isDark).text)
        Text('长期使用会累积；可手动清理，下次进入会重新生成')
          .fontSize(11)
          .fontColor(pal(this.isDark).sub)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      Blank()
      this.actionButton('清理', false, () => {
        this.clearThumbs();
      })
    }
    .width('100%')
    .height(64)
    .padding({ left: 16, right: 16 })
  }

  private async clearThumbs(): Promise<void> {
    try {
      const n: number = await ThumbnailService.clearDiskCache();
      this.safeToast({ message: n > 0 ? '已清理 ' + n + ' 个缩略图缓存' : '没有可清理的缩略图缓存' });
    } catch (err) {
      this.safeToast({ message: '清理失败：' + (err as Error).message });
    }
  }

  // 隐私政策入口：原来在「数据与存储」卡片里，删除重复分组后并入「关于」
  @Builder
  privacyRow() {
    Row() {
      Text('隐私与本地数据')
        .fontSize(16)
        .fontColor(pal(this.isDark).text)
      Blank()
      Text('纯本地 · 无账号')
        .fontSize(13)
        .fontColor(pal(this.isDark).sub)
        .margin({ left: 12, right: 6 })
      SymbolGlyph($r('sys.symbol.chevron_right'))
        .fontSize(15)
        .fontColor([pal(this.isDark).sub])
        .renderingStrategy(SymbolRenderingStrategy.SINGLE)
        .opacity(0.75)
    }
    .width('100%')
    .height(56)
    .padding({ left: 16, right: 16 })
    .onClick(() => { this.showPolicy = true; })
  }

  // 画中画已在播放页用 PiPWindow 实现：这里显示设备真实能力，而不是过期文案（P1-11 / P2-1）
  private pipSupported(): boolean {
    try {
      return PiPWindow.isPiPEnabled();
    } catch (err) {
      return false;
    }
  }

  @Builder
  pipRow() {
    Row() {
      Text('画中画 / 闪控窗')
        .fontSize(16)
        .fontColor(pal(this.isDark).text)
      Blank()
      this.actionButton(this.pipSupported() ? '已支持' : '当前设备不支持', false, () => {
        this.safeToast({
          message: this.pipSupported()
            ? '播放页点「小窗」，或上滑回桌面自动进入小窗'
            : '当前设备/系统未提供画中画能力'
        });
      })
    }
    .width('100%')
    .height(56)
    .padding({ left: 16, right: 16 })
  }

  async rescan(): Promise<void> {
    this.safeToast({ message: '正在重新扫描…' });
    const before: number = LibraryVM.library().length;
    await LibraryVM.rescan();
    const err: string = AppStorage.get<string>('scanError') ?? '';
    if (err.length > 0) {
      this.safeToast({ message: '扫描失败：' + err });
      return;
    }
    const after: number = LibraryVM.library().length;
    const revoked: number = AppStorage.get<number>('importRevoked') ?? 0;
    if (revoked > 0) {
      AppStorage.setOrCreate('importRevoked', 0);
    }
    let msg: string = '扫描完成：' + after + ' 项';
    if (after !== before) {
      msg += '（' + (after > before ? '新增 ' : '减少 ') + Math.abs(after - before) + '）';
    }
    if (revoked > 0) {
      msg += '；' + revoked + ' 个导入条目授权失效';
    }
    this.safeToast({ message: msg, duration: 2600 });
  }

  @Builder
  appearanceSection() {
    Column() {
      this.sectionTitle('外观')
      Column() {
        this.themeRow()
      }
      .width('100%')
      .borderRadius(18)
      .backgroundColor(pal(this.isDark).surface)
      .clip(true)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  playbackSection() {
    Column() {
      this.sectionTitle('播放')
      Column() {
        this.speedRow()
        this.rowValue('长按 2x', '开启 · 松手恢复原倍速')
        this.rowValue('音量', '系统音量（设备按键 / 播控中心）')
      }
      .width('100%')
      .borderRadius(18)
      .backgroundColor(pal(this.isDark).surface)
      .clip(true)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  importSection() {
    Column() {
      this.sectionTitle('导入')
      Column() {
        this.defaultDirRow()
        this.rowValue('最近扫描', this.scanError.length > 0 ? '失败：' + this.scanError : '正常')
        this.rescanRow()
        this.removedRow()
        this.thumbCacheRow()
      }
      .width('100%')
      .borderRadius(18)
      .backgroundColor(pal(this.isDark).surface)
      .clip(true)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  miniWindowSection() {
    Column() {
      this.sectionTitle('小窗与投播')
      Column() {
        this.pipRow()
        // 投播尚未实现：不再虚标「播放器内入口」，与 docs/18 V2.0 规划一致（R3-P2-4）
        this.rowValue('投播', '后续版本支持（V2.0 规划）')
      }
      .width('100%')
      .borderRadius(18)
      .backgroundColor(pal(this.isDark).surface)
      .clip(true)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  aboutSection() {
    Column() {
      this.sectionTitle('关于')
      Column() {
        this.rowValue('版本', $r('app.string.brand_version', VERSION))
        this.rowValue('技术栈', 'ArkTS · ArkUI')
        this.rowValue('播放内核', 'AVPlayer（MOV/AVI 后续版本支持）')
        this.rowValue('数据与网络', '本地离线，无网络请求')
        this.privacyRow()
      }
      .width('100%')
      .borderRadius(18)
      .backgroundColor(pal(this.isDark).surface)
      .clip(true)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    Stack() {
      Column() {
      Row() {
        Text('设置')
          .fontSize(26)
          .fontWeight(FontWeight.Bold)
          .fontColor(pal(this.isDark).text)
      }
      .width('100%')
      .height(44)
      .padding({ left: 20, right: 20 })
      .margin({ top: 6, bottom: 18 })

      Scroll() {
        Column({ space: 22 }) {
          this.appearanceSection()
          this.playbackSection()
          this.importSection()
          this.miniWindowSection()
          this.aboutSection()
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        // bottomInset = 胶囊上沿 + 12vp：滚到底最后一张卡片刚好停在胶囊上方一点点
        .padding({ left: 20, right: 20, bottom: this.bottomInset })
      }
      .layoutWeight(1)
      .scrollBar(BarState.Off)
      .align(Alignment.TopStart)
      }
      .width('100%')
      .height('100%')

      if (this.showPolicy) {
        Column() {
          PrivacyPolicyPanel({ onClose: () => { this.showPolicy = false; } })
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .backgroundColor('#66000000')
      }

      if (this.showRemoved) {
        Column() {
          RemovedItemsPanel({ onClose: () => { this.showRemoved = false; } })
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .backgroundColor('#99000000')
      }
    }
    .width('100%')
    .height('100%')
  }
}