import { AppearanceSettings } from '../common/AppearanceSettings';
import { AbilityConstant, UIAbility, Want, ConfigurationConstant, common, Configuration } from '@kit.AbilityKit';
import { window, display } from '@kit.ArkUI';
import { BusinessError, deviceInfo, SuppressWarnings, SuppressWarningsType } from '@kit.BasicServicesKit';
import { YLogger } from '../common/YLogger';
import { ThemeManager } from '../common/Theme';
import { BreakpointManager } from '../common/Breakpoint';
import { AppSession } from '../service/AppSession';
import { SortMode, normalizeSort } from '../common/Constants';
import { Prefs } from '../service/Prefs';
import { LibraryVM } from '../viewmodel/LibraryVM';

const TAG: string = 'EntryAbility';

export default class EntryAbility extends UIAbility {
  private mainWindow?: window.Window;

  onCreate(want: Want, _launchParam: AbilityConstant.LaunchParam): void {
    // 只设首帧默认值；真正持久化统一走 Prefs（LibraryVM.hydrate 回灌，P2-3 / N-P2-2）。
    // library 是扫描结果，可由文件系统重建，不再持久化（N-P2-2）。
    AppStorage.setOrCreate('themeMode', 'system');
    AppStorage.setOrCreate('defaultSpeedIdx', 1);
    AppStorage.setOrCreate('sortMode', SortMode.Name);
    AppStorage.setOrCreate('viewMode', 'list');
    AppStorage.setOrCreate('favorites', [] as string[]);
    AppStorage.setOrCreate('progressMap', {} as Record<string, number>);
    AppStorage.setOrCreate('recentMap', {} as Record<string, number>);
    AppStorage.setOrCreate('durationMap', {} as Record<string, number>);
    AppStorage.setOrCreate('finishedMap', {} as Record<string, boolean>);
    AppStorage.setOrCreate('externals', [] as string[]);
    AppStorage.setOrCreate('importFolders', [] as string[]);
    AppStorage.setOrCreate('hiddenUris', [] as string[]);
    AppStorage.setOrCreate('workDirUri', '');
    AppStorage.setOrCreate('workDirVer', 0);

    // 全屏安全区（进入页面前先给默认值，避免首帧跳动）
    AppStorage.setOrCreate('safeTop', 38);
    AppStorage.setOrCreate('safeBottom', 0);
    AppStorage.setOrCreate('refreshTick', 0);
    // 多选态 / 底部胶囊动作桥：每次冷启动复位（避免上次异常退出后底部停在「收藏 / 删除」）
    AppStorage.setOrCreate('homeSelecting', false);
    AppStorage.setOrCreate('homeSelectedUris', [] as string[]);
    AppStorage.setOrCreate('sessionOnlyUris', [] as string[]);
    AppStorage.setOrCreate('homeAction', '');
    AppStorage.setOrCreate('homeActionTick', 0);
    AppStorage.setOrCreate('homeDirDepth', 0);
    AppStorage.setOrCreate('continueRequest', '');
    AppStorage.setOrCreate('scanError', '');
    AppStorage.setOrCreate('scanTruncated', 0);
    AppStorage.setOrCreate('homeBackTick', 0);
    AppStorage.setOrCreate('foregroundTick', 0);
    AppStorage.setOrCreate('continueTick', 0);
    // 前后台信号：播放页用 appInBackground + appBgTick/appFgTick 判断 PiP 是否真的接管（N-P1-6 / R3-P2-3）
    AppStorage.setOrCreate('appInBackground', false);
    AppStorage.setOrCreate('appFgTick', 0);
    // 隐私同意状态：默认未就绪 + 未同意，读取落盘值后再放行 UI（避免首帧闪现弹窗）
    AppStorage.setOrCreate('privacyReady', false);
    AppStorage.setOrCreate('privacyAccepted', false);
    AppStorage.setOrCreate('cacheDir', this.context.cacheDir);
    AppStorage.setOrCreate('bundleName', this.context.abilityInfo.bundleName);

    // 旧版本持久化过 nameAsc/nameDesc/modified，统一收敛到「名称 / 时间 / 类型」三档
    AppStorage.setOrCreate('sortMode', normalizeSort(AppStorage.get<string>('sortMode') ?? SortMode.Name));

    ThemeManager.detectSystemDark(this.context);
    ThemeManager.apply(this.context);

    // 冷启动流程统一进 AppSession.ready：Prefs → hydrate → 隐私校验 → 分享/接续
    AppSession.ready = this.bootstrap(want);
    YLogger.info(`${TAG}: onCreate`);
  }

  // 启动初始化：所有「需要落盘状态」的动作都必须排在它之后（P0-7 / P1-12）
  private async bootstrap(want: Want): Promise<void> {
    try {
      await Prefs.init(this.context);
      const hiddenVer: string = await Prefs.getString('hiddenVer', '0');
      AppStorage.setOrCreate('hiddenVer', Number.parseInt(hiddenVer) || 0);
      await LibraryVM.hydrate();
    } catch (err) {
      YLogger.warn(`${TAG}: hydrate failed ${(err as Error).message}`);
    }

    // 冷启动恢复小设置：统一从 Prefs 读回（唯一持久化通道，P2-3）
    try {
      const themeRaw: string = await Prefs.getString('themeMode', '');
      if (themeRaw.length > 0) {
        AppStorage.setOrCreate('themeMode', themeRaw);
        ThemeManager.apply(this.context);
      }
      const sortRaw: string = await Prefs.getString('sortMode', '');
      if (sortRaw.length > 0) {
        AppStorage.setOrCreate('sortMode', normalizeSort(sortRaw));
      }
      const viewRaw: string = await Prefs.getString('viewMode', '');
      if (viewRaw.length > 0) {
        AppStorage.setOrCreate('viewMode', viewRaw);
      }
      const speedRaw: string = await Prefs.getString('defaultSpeedIdx', '');
      if (speedRaw.length > 0) {
        const speed: number = Number.parseInt(speedRaw);
        if (!Number.isNaN(speed)) {
          AppStorage.setOrCreate('defaultSpeedIdx', speed);
        }
      }
    } catch (err) {
      YLogger.warn(`${TAG}: restore settings failed ${(err as Error).message}`);
    }

    let accepted: boolean = false;
    try {
      accepted = await AppSession.readPrivacyAccepted();
    } catch (err) {
      accepted = false;
    }
    AppStorage.setOrCreate('privacyAccepted', accepted);
    AppStorage.setOrCreate('privacyReady', true);

    // 分享 / 接续：同意前只缓存，不读文件、不建目录
    await AppSession.handleWant(want);
  }

  onNewWant(want: Want, _launchParam: AbilityConstant.LaunchParam): void {
    AppSession.handleWant(want).catch((err: Error) => {
      YLogger.warn(`${TAG}: onNewWant failed ${err.message}`);
    });
  }

  // 回到前台时复位多选态：多选是临时操作，不应跨后台/恢复遗留（避免底部胶囊停在「收藏 / 删除」）
  onForeground(): void {
    AppStorage.setOrCreate('homeSelecting', false);
    AppStorage.setOrCreate('appInBackground', false);
    // 播放页据此取消「退后台后等待 PiP STARTED」的兜底定时器（R3-P2-3）
    AppStorage.setOrCreate('appFgTick', (AppStorage.get<number>('appFgTick') ?? 0) + 1);
    // 首页据此做一次节流 rescan（P1-19：外部新增文件回到前台能看到）
    AppStorage.setOrCreate('foregroundTick', (AppStorage.get<number>('foregroundTick') ?? 0) + 1);
  }

  // 退到后台时统一落盘一次，保证退出应用不丢观看进度/收藏
  onBackground(): void {
    AppStorage.setOrCreate('appInBackground', true);
    LibraryVM.persistAll();
    // 播放页据此：PiP 不可用/未真正 STARTED 时退后台暂停（见 PlayerPage.onAppBg）
    AppStorage.setOrCreate('appBgTick', (AppStorage.get<number>('appBgTick') ?? 0) + 1);
  }


  onWindowStageCreate(windowStage: window.WindowStage): void {
    let mainWindow: window.Window | undefined = undefined;
    try {
      mainWindow = windowStage.getMainWindowSync();
    } catch (err) {
      YLogger.warn(`${TAG}: getMainWindowSync failed ${(err as Error).message}`);
    }
    if (mainWindow !== undefined) {
      this.mainWindow = mainWindow;
      BreakpointManager.watch(mainWindow);
      this.enterFullScreen(mainWindow);
    }
    const mainWin: window.Window | undefined = mainWindow;
    windowStage.loadContent('pages/Index', (err: BusinessError) => {
      if (err.code) {
        YLogger.error(`${TAG}: loadContent failed ${err.message}`);
        return;
      }
      if (mainWin !== undefined) {
        this.readInsets(mainWin);
      }
      AppearanceSettings.restore(this.context);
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

  // 已按 deviceInfo.DeviceTypes.TYPE_2IN1 做了运行时短路，静态多设备检查可安全抑制
  @SuppressWarnings({ rules: [SuppressWarningsType.SYSCAP, SuppressWarningsType.COMPATIBILITY] })
  private applySystemBarStyle(win: window.Window): void {
    // 2in1（PC 形态）没有系统状态栏/导航栏，该 API 在其上不可用：直接跳过，不再调用后 catch
    if (deviceInfo.deviceType === deviceInfo.DeviceTypes.TYPE_2IN1) {
      return;
    }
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

  // 应用接续（D7）：把当前播放状态带给对端；没有可接续数据时明确拒绝，而不是无条件 AGREE。
  onContinue(wantParam: Record<string, Object>): AbilityConstant.OnContinueResult {
    const uri: string = AppStorage.get<string>('continueUri') ?? '';
    if (uri.length === 0) {
      return AbilityConstant.OnContinueResult.REJECT;
    }
    wantParam['continueUri'] = uri;
    wantParam['continuePos'] = AppStorage.get<number>('continuePos') ?? 0;
    return AbilityConstant.OnContinueResult.AGREE;
  }

  onDestroy(): void {
    YLogger.info(`${TAG}: onDestroy`);
  }
}
