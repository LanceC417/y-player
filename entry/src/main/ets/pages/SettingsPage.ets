import { AppearanceCard } from '../components/AppearanceCard';
import { common } from '@kit.AbilityKit';
import { PiPWindow, uiMaterial } from '@kit.ArkUI';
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
//  · 主题与语言使用统一原生 Select；默认倍速沿用播放设置菜单：
//    文本 + 下三角触发，菜单里「最前方打勾」，不加任何底色；
//  · 「重新扫描索引 / 画中画·闪控窗」不是选项，改成矩形按钮（圆角 8 + 轻阴影），不再用箭头误导。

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
  sectionTitle(t: ResourceStr) {
    Text(t)
      .fontSize(13)
      .fontColor(pal(this.isDark).sub)
      .width('100%')
      .textAlign(TextAlign.Start)
      .margin({ bottom: 8 })
  }

  // 只读行：右侧灰色说明
  @Builder
  rowValue(title: ResourceStr, value: ResourceStr) {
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

  @Builder
  speedRow() {
    Row() {
      Text($r('app.string.ui_default_speed'))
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
      Text($r('app.string.ui_default_library_folder'))
        .fontSize(16)
        .fontColor(pal(this.isDark).text)
      Text($r('app.string.ui_uses_download_yplayer_first_keeps_an_existing_folder_when_it_contains_'))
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
        Text($r('app.string.ui_rescan_library'))
          .fontSize(16)
          .fontColor(pal(this.isDark).text)
        Text($r('app.string.ui_refresh_after_files_change_or_access_is_restored'))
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
        Text($r('app.string.ui_removed_items'))
          .fontSize(16)
          .fontColor(pal(this.isDark).text)
        Text($r('app.string.ui_restore_items_removed_from_the_library_files_on_disk_are_kept'))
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
        Text($r('app.string.ui_thumbnail_cache'))
          .fontSize(16)
          .fontColor(pal(this.isDark).text)
        Text($r('app.string.ui_clear_cached_thumbnails_they_will_be_generated_again_when_needed'))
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
      Text($r('app.string.ui_privacy_local_data'))
        .fontSize(16)
        .fontColor(pal(this.isDark).text)
      Blank()
      Text($r('app.string.ui_local_only_no_account'))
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
      Text($r('app.string.ui_picture_in_picture'))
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
    AppearanceCard({ initialTheme: this.themeMode, triggerAccent: this.isDark ? $r('app.color.brand_accent') : $r('app.color.appearance_trigger_text'), onThemeChanged: (mode: string) => {
      AppStorage.setOrCreate('themeMode', mode);
      void Prefs.setString('themeMode', mode);
      ThemeManager.apply(this.getUIContext().getHostContext() as common.UIAbilityContext);
    } })
  }

  @Builder
  playbackSection() {
    Column() {
      this.sectionTitle($r('app.string.ui_playback'))
      Column() {
        this.speedRow()
        this.rowValue($r('app.string.ui_hold_for_2'), $r('app.string.ui_enabled_release_to_restore_playback_speed'))
        this.rowValue($r('app.string.ui_volume'), $r('app.string.ui_system_volume_device_buttons_control_center'))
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
      this.sectionTitle($r('app.string.ui_import'))
      Column() {
        this.defaultDirRow()
        this.rowValue($r('app.string.ui_last_scan'), this.scanError.length > 0 ? '失败：' + this.scanError : '正常')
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
      this.sectionTitle($r('app.string.ui_mini_window_casting'))
      Column() {
        this.pipRow()
        // 投播尚未实现：不再虚标「播放器内入口」，与 docs/18 V2.0 规划一致（R3-P2-4）
        this.rowValue($r('app.string.ui_casting'), $r('app.string.ui_planned_for_a_future_release_v2_0'))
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
      this.sectionTitle($r('app.string.ui_about'))
      Column() {
        this.rowValue($r('app.string.ui_version'), $r('app.string.brand_version', VERSION))
        this.rowValue($r('app.string.ui_built_with'), 'ArkTS · ArkUI')
        this.rowValue($r('app.string.ui_playback_engine'), $r('app.string.ui_avplayer_mov_avi_planned_for_a_future_release'))
        this.rowValue($r('app.string.ui_data_network'), $r('app.string.ui_offline_no_network_requests'))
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

  @Builder
  PageHeader() {
    Row() {
        Text($r('app.string.ui_settings_4'))
          .fontSize(26)
          .fontWeight(FontWeight.Bold)
          .fontColor(pal(this.isDark).text)
      }
      .width('100%')
      .height(56)
      .padding({ left: 20, right: 20 })

  }

  build() {
    Stack() {
      Navigation() {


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
        .padding({ left: 20, right: 20, top: 64, bottom: this.bottomInset })
      }
      .height('100%')
      .scrollBar(BarState.Off)
      .align(Alignment.TopStart)
      }
      .width('100%')
      .height('100%')
      .title({ builder: this.PageHeader, height: 56 }, { barStyle: BarStyle.STACK,
        backgroundColor: Color.Transparent, systemMaterial: uiMaterial.Material.empty,
        scrollEffectOptions: { scrollEffectType: ScrollEffectType.GRADUAL_BLUR } })
      .hideBackButton(true).hideToolBar(true).mode(NavigationMode.Stack)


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
