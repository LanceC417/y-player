import { AbilityConstant, UIAbility, Want, ConfigurationConstant, common, Configuration } from '@kit.AbilityKit';
import { window, display } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { YLogger } from '../common/YLogger';
import { ThemeManager } from '../common/Theme';
import { BreakpointManager } from '../common/Breakpoint';
import { ImportManager } from '../service/ImportManager';
import { SortMode, normalizeSort } from '../common/Constants';
import { MediaItem } from '../model/MediaItem';
import { Prefs } from '../service/Prefs';
import { LibraryVM } from '../viewmodel/LibraryVM';

const TAG: string = 'EntryAbility';

export default class EntryAbility extends UIAbility {
  private mainWindow?: window.Window;

  onCreate(want: Want, _launchParam: AbilityConstant.LaunchParam): void {
    // 持久化状态（本地 Preferences 底座）
    PersistentStorage.persistProp('themeMode', 'system');
    PersistentStorage.persistProp('appVolume', 100);
    PersistentStorage.persistProp('defaultSpeedIdx', 1);
    PersistentStorage.persistProp('sortMode', SortMode.Name);
    PersistentStorage.persistProp('viewMode', 'list');
    PersistentStorage.persistProp('favorites', [] as string[]);
    PersistentStorage.persistProp('progressMap', {} as Record<string, number>);
    PersistentStorage.persistProp('recentMap', {} as Record<string, number>);
    PersistentStorage.persistProp('externals', [] as string[]);
    PersistentStorage.persistProp('importFolders', [] as string[]);
    PersistentStorage.persistProp('hiddenUris', [] as string[]);
    PersistentStorage.persistProp('workDirUri', '');
    PersistentStorage.persistProp('workDirVer', 0);
    PersistentStorage.persistProp('library', [] as MediaItem[]);

    // 全屏安全区（进入页面前先给默认值，避免首帧跳动）
    AppStorage.setOrCreate('safeTop', 38);
    AppStorage.setOrCreate('safeBottom', 0);
    AppStorage.setOrCreate('refreshTick', 0);
    // 多选态 / 底部胶囊动作桥：每次冷启动复位（避免上次异常退出后底部停在「收藏 / 删除」）
    AppStorage.setOrCreate('homeSelecting', false);
    AppStorage.setOrCreate('homeSelectedCount', 0);
    AppStorage.setOrCreate('homeAction', '');
    AppStorage.setOrCreate('homeActionTick', 0);
    // 隐私同意状态：默认未就绪 + 未同意，读取落盘值后再放行 UI（避免首帧闪现弹窗）
    AppStorage.setOrCreate('privacyReady', false);
    AppStorage.setOrCreate('privacyAccepted', false);
    Prefs.init(this.context).then(() => {
      // 先把观看数据灌回内存，再放行 UI（避免首屏空列表/进度丢失）
      Prefs.getString('hiddenVer', '0').then((v: string) => {
        AppStorage.setOrCreate('hiddenVer', Number.parseInt(v));
      });
      LibraryVM.hydrate().then(() => {
        Prefs.getBool('privacyAccepted', false).then((accepted: boolean) => {
          AppStorage.setOrCreate('privacyAccepted', accepted);
          AppStorage.setOrCreate('privacyReady', true);
        });
      });
    });
    // 旧版本持久化过 nameAsc/nameDesc/modified，统一收敛到「名称 / 导入时间 / 类型」三档
    AppStorage.setOrCreate('sortMode', normalizeSort(AppStorage.get<string>('sortMode') ?? SortMode.Name));

    ThemeManager.detectSystemDark(this.context);
    ThemeManager.apply(this.context);
    ImportManager.fromShare(want);
    YLogger.info(`${TAG}: onCreate`);
  }

  onNewWant(want: Want, _launchParam: AbilityConstant.LaunchParam): void {
    ImportManager.fromShare(want);
  }

  // 回到前台时复位多选态：多选是临时操作，不应跨后台/恢复遗留（避免底部胶囊停在「收藏 / 删除」）
  onForeground(): void {
    AppStorage.setOrCreate('homeSelecting', false);
  }

  // 退到后台时统一落盘一次，保证退出应用不丢观看进度/收藏
  onBackground(): void {
    LibraryVM.persistAll();
    // 播放页据此：不支持 PiP 的设备退后台暂停（支持 PiP 的会自动进小窗继续播）
    AppStorage.setOrCreate('appBgTick', (AppStorage.get<number>('appBgTick') ?? 0) + 1);
  }


  onWindowStageCreate(windowStage: window.WindowStage): void {
    const mainWindow: window.Window = windowStage.getMainWindowSync();
    this.mainWindow = mainWindow;
    BreakpointManager.watch(mainWindow);
    this.enterFullScreen(mainWindow);
    windowStage.loadContent('pages/Index', (err: BusinessError) => {
      if (err.code) {
        YLogger.error(`${TAG}: loadContent failed ${err.message}`);
        return;
      }
      this.readInsets(mainWindow);
      YLogger.info(`${TAG}: windowStage ready`);
    });
  }

  // 真全屏：内容铺到状态栏/手势条之下，系统栏透明，内容颜色随深浅色切换。
  private enterFullScreen(win: window.Window): void {
    win.setWindowLayoutFullScreen(true).catch((err: BusinessError) => {
      YLogger.warn(`${TAG}: layoutFullScreen failed ${err.message}`);
    });
    this.applySystemBarStyle(win);
    this.readInsets(win);
    try {
      win.on('avoidAreaChange', () => this.readInsets(win));
    } catch (err) {
      YLogger.warn(`${TAG}: avoidAreaChange failed ${(err as Error).message}`);
    }
  }

  private applySystemBarStyle(win: window.Window): void {
    const isDark: boolean = AppStorage.get<boolean>('isDark') ?? true;
    const content: string = isDark ? '#FFFFFF' : '#000000';
    win.setWindowSystemBarProperties({
      statusBarColor: '#00000000',
      statusBarContentColor: content,
      navigationBarColor: '#00000000',
      navigationBarContentColor: content
    }).catch((err: BusinessError) => {
      YLogger.warn(`${TAG}: systemBarProperties failed ${err.message}`);
    });
  }

  // 安全区换算成 vp 写进 AppStorage，页面按 insets 让位（后台横竖屏/折叠变化时自动更新）。
  private readInsets(win: window.Window): void {
    let density: number = 1;
    try {
      const d = display.getDefaultDisplaySync();
      density = d.densityPixels > 0 ? d.densityPixels : 1;
    } catch (err) {
      YLogger.warn(`${TAG}: display failed ${(err as Error).message}`);
    }
    try {
      const top: number = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM).topRect.height;
      AppStorage.setOrCreate('safeTop', top / density);
    } catch (err) {
      YLogger.warn(`${TAG}: top inset failed ${(err as Error).message}`);
    }
    try {
      const bottom: number =
        win.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR).bottomRect.height;
      AppStorage.setOrCreate('safeBottom', bottom / density);
    } catch (err) {
      YLogger.warn(`${TAG}: bottom inset failed ${(err as Error).message}`);
    }
  }

  // 系统深浅色变化 → 刷新 isDark（跟随系统模式）+ 同步状态栏图标颜色
  onConfigurationUpdate(newConfig: Configuration): void {
    AppStorage.setOrCreate('sysDark', newConfig.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
    ThemeManager.refresh();
    if (this.mainWindow !== undefined) {
      this.applySystemBarStyle(this.mainWindow);
    }
  }

  // 应用接续（D7）：把当前播放状态带给对端；对端必须装同一 App（§设备适配 5.2）。
  onContinue(wantParam: Record<string, Object>): AbilityConstant.OnContinueResult {
    const uri: string = AppStorage.get<string>('continueUri') ?? '';
    if (uri.length > 0) {
      wantParam['uri'] = uri;
      wantParam['pos'] = AppStorage.get<number>('continuePos') ?? 0;
    }
    return AbilityConstant.OnContinueResult.AGREE;
  }

  onDestroy(): void {
    YLogger.info(`${TAG}: onDestroy`);
  }
}