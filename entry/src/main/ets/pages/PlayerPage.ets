import { window, PiPWindow } from '@kit.ArkUI';
import { common, Want, wantConstant } from '@kit.AbilityKit';
import { deviceInfo, SuppressWarnings, SuppressWarningsType } from '@kit.BasicServicesKit';
import { SPEEDS, LONG_PRESS_SPEED, AUTO_HIDE_MS } from '../common/Constants';
import { fmtClock } from '../common/Format';
import { MediaItem } from '../model/MediaItem';
import { PlayerController } from '../service/PlayerController';
import { DemuxPlayer } from '../service/DemuxPlayer';

import { LibraryVM } from '../viewmodel/LibraryVM';
import { ImmersiveButton } from '../components/ImmersiveButton';
import { EpisodePanel } from '../components/EpisodePanel';
import { YLogger } from '../common/YLogger';

interface ToastSpec {
  message: string;
  duration?: number;
}

// 播放页：点击呼出上下栏 / 5s 自动隐藏 / 可拖进度条 / 四档倍速 + 长按 2x（下滑锁定、再下滑取消）
// / 选集悬浮半透明列表 / 双音量 / 自动连播（最后一集停止）/ MOV·AVI 明确报因（绝不静默失败）。
@Entry
@Component
struct PlayerPage {
  @StorageLink('isDark') isDark: boolean = true;
  @StorageLink('bp') bp: string = 'md';
  @StorageLink('safeTop') safeTop: number = 0;
  @StorageLink('safeBottom') safeBottom: number = 0;
  @StorageLink('appBgTick') @Watch('onAppBg') appBgTick: number = 0;
  @StorageLink('appFgTick') @Watch('onAppFg') appFgTick: number = 0;
  @State surfaceId: string = '';
  @State playing: boolean = false;
  @State showControls: boolean = true;
  @State curTime: number = 0;
  @State durMs: number = 1;
  @State dragging: boolean = false;
  @State speedIdx: number = 1;
  @State boosting: boolean = false;
  @State boostText: string = '';
  @State locked: boolean = false;
  @State panelOpen: boolean = false;
  @State errorMsg: string = '';
  // 全屏 = 强制横屏；页面退出时恢复竖屏
  @State landscape: boolean = false;
  @State title: string = '';
  @State fav: boolean = false;
  @State list: MediaItem[] = [];
  @State idx: number = 0;
  private ctrl: PlayerController = new PlayerController();
  private xc: XComponentController = new XComponentController();
  private hideTimer: number = -1;
  private lastSavedMs: number = 0;
  private pendingLoad: boolean = false;
  private resumeMs: number = 0;
  // 加载令牌：快速切集时只有最后一次 load 能提交结果（P1-2）
  private loadToken: number = 0;
  // 本集是否已经成功 load：没有成功过就不要覆盖旧进度（P1-17）
  private loadedOnce: boolean = false;
  // 控件点击与「点击画面呼出/隐藏控件」的隔离时间戳：
  // 播控层容器会拦截/传递事件，子控件点击会同时落到下层手势层，
  // 不隔离会导致「点选集 → 面板刚打开又被画面点击关掉」。
  private lastUiTap: number = 0;
  // 画中画控制器（首次点「小窗」时创建并复用）
  private pip: PiPWindow.PiPController | undefined = undefined;
  // PiP 是否真的进入 STARTED：仅创建控制器不代表已接管画面（N-P1-6）
  private pipStarted: boolean = false;
  // 「点小窗后 180ms 把应用退后台」的定时器（R3-P2-3）
  private pipBgTimer: number = -1;
  // 退后台后等待系统自动 PiP 真正 STARTED 的兜底定时器（N-P1-6）
  private bgPipTimer: number = -1;
  private destroyed: boolean = false;

  private safeToast(opt: ToastSpec): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: opt.message, duration: opt.duration ?? 2000 });
    } catch (err) {
      YLogger.warn('PlayerPage: toast failed ' + (err as Error).message);
    }
  }

  aboutToAppear(): void {
    const p = this.getUIContext().getRouter().getParams() as Record<string, Object>;
    const listJson = p['listJson'];
    const idx = p['index'];
    const resume = p['resume'];
    this.list = JSON.parse(typeof listJson === 'string' ? listJson : '[]') as MediaItem[];
    this.idx = typeof idx === 'number' ? idx : 0;
    this.resumeMs = typeof resume === 'number' ? resume : 0;
    // 设置页「默认倍速」：首次进入播放页按该档位起播（之后用户手动切档以本次为准）
    const defSpeed: number = AppStorage.get<number>('defaultSpeedIdx') ?? 1;
    this.speedIdx = defSpeed >= 0 && defSpeed < SPEEDS.length ? defSpeed : 1;
    this.bindCallbacks();
    this.goImmersive();
    if (this.surfaceId.length > 0) {
      this.loadCurrent(this.resumeMs);
    } else {
      this.pendingLoad = true;
    }
    this.scheduleHide();
  }

  // 页面重新可见时同步一次 surface（部分机型进入播放页后 surface 会换 id）
  onPageShow(): void {
    this.syncSurface();
  }

  private syncSurface(): void {
    if (this.destroyed) {
      return;
    }
    try {
      const id: string = this.xc.getXComponentSurfaceId();
      if (id.length > 0) {
        this.surfaceId = id;
        this.ctrl.updateSurface(id);
      }
    } catch (err) {
      // XComponent 尚未就绪
    }
  }

  aboutToDisappear(): void {
    // 先标记销毁：所有延迟回调（自动隐藏 / 退后台 / PiP 转场）都不再操作页面（R3-P2-3）
    this.destroyed = true;
    this.cancelHide();
    this.cancelPipTimers();
    this.panelOpen = false;
    this.persistProgress(false);
    this.ctrl.release().catch(() => {});
    this.exitImmersive();
    this.restoreOrientation();
    if (this.pip !== undefined) {
      // 先关自动小窗再 stop：否则页面销毁瞬间系统仍可能自动拉起一个空窗口
      this.pipStarted = false;
      this.pip.setAutoStartEnabled(false);
      this.pip.stopPiP().catch(() => {});
      this.pip = undefined;
    }
  }

  private cancelPipTimers(): void {
    if (this.pipBgTimer >= 0) {
      clearTimeout(this.pipBgTimer);
      this.pipBgTimer = -1;
    }
    if (this.bgPipTimer >= 0) {
      clearTimeout(this.bgPipTimer);
      this.bgPipTimer = -1;
    }
  }

  private bindCallbacks(): void {
    this.ctrl.cb = {
      onState: (s: string) => {
        this.playing = s === 'playing';
        // 只有真正在播放时才允许系统自动小窗；暂停/播完/出错时关掉。
        // 否则从后台退出（包括返回键退出）会留下一个无内容的 PiP 窗口。
        if (this.pip !== undefined) {
          this.pip.setAutoStartEnabled(this.playing);
        }
        if (s === 'prepared') {
          this.ctrl.setSpeed(SPEEDS[this.speedIdx]);
          // 控制器建好后按当前播放状态决定是否自动小窗（onState 里已同步）
          this.prepareAutoPiP();
        }
      },
      onTime: (t: number) => {
        if (!this.dragging) {
          this.curTime = t;
        }
        if (t - this.lastSavedMs > 5000) {
          this.persistProgress(true);
        }
      },
      onDuration: (d: number) => {
        this.durMs = d > 0 ? d : 1;
        if (this.list.length > 0) {
          LibraryVM.saveDuration(this.list[this.idx].uri, this.durMs);
        }
      },
      onComplete: () => this.onEnded(),
      onError: (m: string) => {
        // 出错必须停止并释放播放器：否则解码失败/格式不支持时旧音频仍在播（N-P2-10 / R3-P1-1）
        this.errorMsg = PlayerPage.friendlyError(m);
        this.showControls = true;
        this.playing = false;
        this.persistProgress(false);
        if (this.pip !== undefined) {
          this.pipStarted = false;
          this.pip.setAutoStartEnabled(false);
        }
        this.ctrl.release().catch(() => {});
      },
      onNext: () => this.nextEpisode(),
      onPrev: () => this.prevEpisode()
    };
  }

  // AVPlayer 的原始错误对用户没有意义：转成可操作的中文提示
  private static friendlyError(m: string): string {
    const lower: string = m.toLowerCase();
    if (lower.includes('prepare') || lower.includes('error status') || lower.includes('unsupported')) {
      return '文件可能已损坏，或编码/容器不受系统支持。可点「用系统播放器打开」试试。';
    }
    return m;
  }

  private async loadCurrent(resume: number): Promise<void> {
    const token: number = ++this.loadToken;
    if (this.list.length === 0) {
      this.errorMsg = '没有可播放的片源';
      return;
    }
    const item: MediaItem = this.list[this.idx];
    this.title = item.name;
    this.fav = LibraryVM.isFavorite(item.uri);
    const chk = DemuxPlayer.check(item.ext);
    if (!chk.supported) {
      // R3-P1-1：旧播放器必须先释放，否则旧集音频继续响、timeUpdate 还会把旧进度写进新集。
      // 此时 idx 已指向新集但 loadedOnce=false，任何 timeUpdate 都不会被保存。
      this.playing = false;
      this.errorMsg = chk.message;
      this.showControls = true;
      this.loadedOnce = false;
      this.resumeMs = 0;
      this.curTime = 0;
      this.durMs = 1;
      this.lastSavedMs = 0;
      this.pipStarted = false;
      if (this.pip !== undefined) {
        this.pip.setAutoStartEnabled(false);
      }
      await this.ctrl.release();
      return;
    }
    this.errorMsg = '';
    this.loadedOnce = false;
    this.resumeMs = resume;
    this.curTime = resume;
    // 切集时先用目标集自己的片长，避免进度条沿用旧集长度（N-P2-9）
    this.durMs = Math.max(1, LibraryVM.durationOf(item.uri));
    this.lastSavedMs = 0;
    try {
      await this.ctrl.load(item.uri, this.surfaceId, resume);
      if (token !== this.loadToken) {
        return;
      }
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      await this.ctrl.initSession(ctx, item);
      if (token !== this.loadToken) {
        return;
      }
      LibraryVM.recordPlay(item.uri);
      this.loadedOnce = true;
    } catch (err) {
      if (token === this.loadToken) {
        this.errorMsg = '无法打开该文件：' + (err as Error).message;
        this.playing = false;
        this.ctrl.release().catch(() => {});
      }
    }
  }

  private onXcLoad(): void {
    if (this.destroyed) {
      return;
    }
    const id: string = this.xc.getXComponentSurfaceId();
    this.surfaceId = id;
    if (this.pendingLoad) {
      this.pendingLoad = false;
      this.loadCurrent(this.resumeMs);
    } else {
      // 横竖屏 / 折叠开合会重建 Surface：必须重新绑定，否则有声音没画面（P1-20）
      this.ctrl.updateSurface(id);
    }
  }

  // force=true 时允许把进度写成 0（播完最后一集）；否则 0 进度不覆盖旧续播点（P1-17）
  private persistProgress(force: boolean): void {
    if (this.list.length === 0) {
      return;
    }
    const uri: string = this.list[this.idx].uri;
    if (!this.loadedOnce && !force) {
      return;
    }
    if (this.curTime <= 0 && !force) {
      return;
    }
    LibraryVM.saveProgress(uri, this.curTime);
    // 进度到 98% 以上视为看完（列表置灰）；从头重看时再取消
    const nearEnd: boolean = this.durMs > 10000 && this.curTime >= this.durMs * 0.98;
    if (nearEnd) {
      LibraryVM.markFinished(uri, true);
    } else if (this.curTime < 5000) {
      LibraryVM.markFinished(uri, false);
    }
    AppStorage.setOrCreate('continueUri', uri);
    AppStorage.setOrCreate('continuePos', this.curTime);
    this.lastSavedMs = this.curTime;
  }

  private onEnded(): void {
    this.playing = false;
    this.pipStarted = false;
    if (this.pip !== undefined) {
      this.pip.setAutoStartEnabled(false);
    }
    this.persistProgress(true);
    if (this.list.length > 0) {
      LibraryVM.markFinished(this.list[this.idx].uri, true);
    }
    // 先清接续点：旧实现 persistProgress(true) 会把 continuePos 留在片尾，
    // 下次「继续播放 / 接续」从片尾起播又立刻播完（R3-P3-6）。
    this.clearContinue();
    if (this.idx < this.list.length - 1) {
      this.switchTo(this.idx + 1, 0);
    } else {
      LibraryVM.saveProgress(this.list[this.idx].uri, 0);
      this.safeToast({ message: '已是最后一集' });
    }
  }

  private clearContinue(): void {
    AppStorage.setOrCreate('continueUri', '');
    AppStorage.setOrCreate('continuePos', 0);
  }

  private hasPrev(): boolean {
    return this.idx > 0;
  }

  private hasNext(): boolean {
    return this.idx < this.list.length - 1;
  }

  // 上一集 / 下一集：边界禁用；切集时恢复该集自己的上次进度
  private prevEpisode(): void {
    if (!this.hasPrev()) {
      return;
    }
    this.persistProgress(true);
    const target: number = this.idx - 1;
    this.switchTo(target, LibraryVM.resumeOf(this.list[target].uri));
  }

  private nextEpisode(): void {
    if (!this.hasNext()) {
      return;
    }
    this.persistProgress(true);
    const target: number = this.idx + 1;
    this.switchTo(target, LibraryVM.resumeOf(this.list[target].uri));
  }

  // 提前创建 PiP 控制器并打开 autoStart：上滑回桌面时系统自动进入小窗
  private async prepareAutoPiP(): Promise<void> {
    if (this.destroyed || this.pip !== undefined || !PiPWindow.isPiPEnabled()) {
      return;
    }
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const config: PiPWindow.PiPConfiguration = {
        context: ctx,
        componentController: this.xc,
        templateType: PiPWindow.PiPTemplateType.VIDEO_PLAY,
        controlGroups: [PiPWindow.VideoPlayControlGroup.VIDEO_PREVIOUS_NEXT]
      };
      if (this.ctrl.videoWidth > 0 && this.ctrl.videoHeight > 0) {
        config.contentWidth = this.ctrl.videoWidth;
        config.contentHeight = this.ctrl.videoHeight;
      }
      const controller: PiPWindow.PiPController = await PiPWindow.create(config);
      if (this.destroyed) {
        // 页面在创建期间退出：不要留下一个无人管理的 PiP 控制器
        controller.stopPiP().catch(() => {});
        return;
      }
      this.pipStarted = false;
      // 不在 prepared 时无条件开启：只有 playing 才允许上滑自动小窗
      controller.setAutoStartEnabled(this.playing);
      controller.on('stateChange', (state: PiPWindow.PiPState) => {
        if (this.destroyed) {
          return;
        }
        if (state === PiPWindow.PiPState.STOPPED) {
          // 用户点小窗上的 X：必须停止播放，否则后台还在出声
          this.pipStarted = false;
          this.persistProgress(true);
          this.ctrl.pause();
        } else if (state === PiPWindow.PiPState.STARTED) {
          // 真正接管画面：取消「退后台等待 STARTED」的兜底暂停（N-P1-6）
          this.pipStarted = true;
          if (this.bgPipTimer >= 0) {
            clearTimeout(this.bgPipTimer);
            this.bgPipTimer = -1;
          }
          this.syncSurface();
        }
      });
      controller.on('controlEvent', (event: PiPWindow.ControlEventParam) => {
        if (event.controlType === PiPWindow.PiPControlType.VIDEO_PLAY_PAUSE) {
          this.ctrl.toggle();
        } else if (event.controlType === PiPWindow.PiPControlType.VIDEO_PREVIOUS) {
          this.prevEpisode();
        } else if (event.controlType === PiPWindow.PiPControlType.VIDEO_NEXT) {
          this.nextEpisode();
        }
      });
      this.pip = controller;
    } catch (err) {
      // 不支持自动 PiP：退后台时暂停（见 onAppBg）
      this.pip = undefined;
    }
  }

  onAppFg(): void {
    // 回前台：取消「等待 PiP STARTED」的兜底暂停，避免用户很快回来却被暂停（R3-P2-3）
    if (this.bgPipTimer >= 0) {
      clearTimeout(this.bgPipTimer);
      this.bgPipTimer = -1;
    }
  }

  // 兜底：只有播放中且 PiP 真正 STARTED 才允许后台继续出声；
  // 控制器已创建但系统没有真正进入小窗时，退后台 900ms 后仍未 STARTED 就暂停（N-P1-6）。
  onAppBg(): void {
    if (this.destroyed) {
      return;
    }
    if (this.bgPipTimer >= 0) {
      clearTimeout(this.bgPipTimer);
      this.bgPipTimer = -1;
    }
    if (!this.playing) {
      if (this.pip !== undefined) {
        this.pip.setAutoStartEnabled(false);
      }
      this.ctrl.pause();
      return;
    }
    if (this.pip === undefined) {
      this.ctrl.pause();
      return;
    }
    this.bgPipTimer = setTimeout(() => {
      this.bgPipTimer = -1;
      if (this.destroyed || !this.playing || this.pipStarted) {
        return;
      }
      // 已经回到前台（appFgTick 可能丢失）：不在这里暂停
      if (!(AppStorage.get<boolean>('appInBackground') ?? false)) {
        return;
      }
      // 系统没有真正进入小窗：立即暂停，避免「无小窗但有声音」
      if (this.pip !== undefined) {
        this.pip.setAutoStartEnabled(false);
      }
      this.ctrl.pause();
    }, 900);
  }

  // 画中画：系统 PiPWindow（手机/平板支持；不支持时如实提示）
  // 已按 is2in1() 做运行时短路，静态多设备检查可安全抑制
  @SuppressWarnings({ rules: [SuppressWarningsType.SYSCAP, SuppressWarningsType.COMPATIBILITY] })
  private async enterPiP(): Promise<void> {
    try {
      if (!PiPWindow.isPiPEnabled()) {
        this.safeToast({ message: '当前设备不支持画中画' });
        return;
      }
      if (this.pip === undefined) {
        await this.prepareAutoPiP();
      }
      if (this.destroyed) {
        return;
      }
      if (this.pip === undefined) {
        this.safeToast({ message: '当前设备不支持画中画' });
        return;
      }
      await this.pip.startPiP();
      this.pipStarted = true;
      this.scheduleHide();
      // 起小窗后把应用退到后台（“推出到上一级”），小窗留在桌面上继续播放；
      // 之前不退后台 → 页面还停在播放页且画面被小窗拿走，看起来就是黑屏，返回还会把 PiP 关掉。
      // 句柄必须保存：页面在 180ms 内退出时不能把整个 Ability 意外退后台（R3-P2-3）。
      if (this.pipBgTimer >= 0) {
        clearTimeout(this.pipBgTimer);
      }
      this.pipBgTimer = setTimeout(() => {
        this.pipBgTimer = -1;
        if (this.destroyed || !this.pipStarted || this.pip === undefined) {
          return;
        }
        if (this.is2in1()) {
          return;
        }
        const ctx2 = this.getUIContext().getHostContext() as common.UIAbilityContext;
        ctx2.moveAbilityToBackground().catch(() => {});
      }, 180);
    } catch (err) {
      this.safeToast({
        message: '画中画启动失败：' + (err as Error).message
      });
    }
  }

  private switchTo(i: number, resume: number): void {
    this.idx = i;
    // 切集状态重置：进度条用目标集片长，保存节流从 0 重新计时（N-P2-9）
    this.curTime = resume > 0 ? resume : 0;
    this.durMs = Math.max(1, LibraryVM.durationOf(this.list[i].uri));
    this.lastSavedMs = 0;
    this.loadedOnce = false;
    this.playing = false;
    this.pipStarted = false;
    this.loadToken++;
    this.loadCurrent(resume);
    this.scheduleHide();
  }

  // 2in1（PC 形态）没有系统栏、没有屏幕方向、也没有「退到后台」这回事：
  // 相关 window / UIAbilityContext API 在其上不可用，调用前统一短路，避免抛异常。
  private is2in1(): boolean {
    return deviceInfo.deviceType === deviceInfo.DeviceTypes.TYPE_2IN1;
  }

  private cancelHide(): void {
    if (this.hideTimer >= 0) {
      clearTimeout(this.hideTimer);
      this.hideTimer = -1;
    }
  }

  private scheduleHide(): void {
    if (this.destroyed) {
      return;
    }
    this.cancelHide();
    this.hideTimer = setTimeout(() => {
      if (this.destroyed) {
        return;
      }
      this.showControls = false;
      // 选集面板跟随控件一起收起（P2-23）
      this.panelOpen = false;
    }, AUTO_HIDE_MS);
  }

  private markUiTap(): void {
    this.lastUiTap = Date.now();
  }

  private onTapSurface(): void {
    if (Date.now() - this.lastUiTap < 300) {
      return;
    }
    if (this.locked) {
      return;
    }
    if (this.panelOpen) {
      this.panelOpen = false;
      return;
    }
    this.showControls = !this.showControls;
    this.scheduleHide();
  }

  private startBoost(): void {
    if (this.locked || this.errorMsg.length > 0) {
      return;
    }
    // 控件上的长按不应该触发 2x（P1-7）
    if (Date.now() - this.lastUiTap < 300) {
      return;
    }
    this.boosting = true;
    this.boostText = LONG_PRESS_SPEED.toFixed(1) + '× 快进中';
    this.ctrl.beginLongPressBoost();
  }

  private endBoost(): void {
    if (!this.boosting) {
      return;
    }
    this.boosting = false;
    this.boostText = '';
    this.ctrl.endLongPressBoost(this.locked);
  }

  private onPan(offsetY: number): void {
    if (this.boosting && offsetY > 80 && !this.locked) {
      this.locked = true;
      this.safeToast({ message: '已锁定 2.0×' });
    } else if (this.locked && offsetY > 80 && !this.boosting) {
      this.locked = false;
      this.ctrl.endLongPressBoost(false);
      this.safeToast({ message: '已取消锁定' });
    }
  }

  // 已按 is2in1() 做运行时短路，静态多设备检查可安全抑制
  @SuppressWarnings({ rules: [SuppressWarningsType.SYSCAP, SuppressWarningsType.COMPATIBILITY] })
  private async goImmersive(): Promise<void> {
    if (this.is2in1()) {
      return;
    }
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const w = await window.getLastWindow(ctx);
      await w.setWindowLayoutFullScreen(true);
      await w.setWindowSystemBarEnable([]);
    } catch (err) {
      // 部分设备不支持系统栏控制：沉浸失败不阻塞播放
    }
  }

  // 退出播放页只恢复系统栏，**不退出全屏布局**：
  // 之前把 layoutFullScreen 关掉，会让 Index 顶部多出一条白边、底部 Dock 整体上移（用户反馈第 6 条）。
  // 已按 is2in1() 做运行时短路，静态多设备检查可安全抑制
  @SuppressWarnings({ rules: [SuppressWarningsType.SYSCAP, SuppressWarningsType.COMPATIBILITY] })
  private async toggleFullscreen(): Promise<void> {
    if (this.is2in1()) {
      this.safeToast({ message: '电脑端由窗口系统管理，无需强制横屏' });
      return;
    }
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const w = await window.getLastWindow(ctx);
      if (this.landscape) {
        await w.setPreferredOrientation(window.Orientation.PORTRAIT);
        this.landscape = false;
      } else {
        await w.setPreferredOrientation(window.Orientation.LANDSCAPE);
        this.landscape = true;
      }
      this.scheduleHide();
    } catch (err) {
      // 设备不支持强制旋转：保持当前方向
      this.safeToast({ message: '当前设备不支持强制旋转' });
    }
  }

  // 离开播放页恢复竖屏，避免影响列表页
  // 已按 is2in1() 做运行时短路，静态多设备检查可安全抑制
  @SuppressWarnings({ rules: [SuppressWarningsType.SYSCAP, SuppressWarningsType.COMPATIBILITY] })
  private restoreOrientation(): void {
    if (this.is2in1()) {
      return;
    }
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      window.getLastWindow(ctx).then((w: window.Window) => {
        w.setPreferredOrientation(window.Orientation.PORTRAIT).catch(() => {});
      }).catch(() => {});
    } catch (err) {
      // 忽略
    }
  }

  // 已按 is2in1() 做运行时短路，静态多设备检查可安全抑制
  @SuppressWarnings({ rules: [SuppressWarningsType.SYSCAP, SuppressWarningsType.COMPATIBILITY] })
  private async exitImmersive(): Promise<void> {
    if (this.is2in1()) {
      return;
    }
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const w = await window.getLastWindow(ctx);
      await w.setWindowSystemBarEnable(['status', 'navigation']);
      w.setWindowSystemBarProperties({
        statusBarColor: '#00000000',
        statusBarContentColor: AppStorage.get<boolean>('isDark') ? '#FFFFFF' : '#000000',
        navigationBarColor: '#00000000',
        navigationBarContentColor: AppStorage.get<boolean>('isDark') ? '#FFFFFF' : '#000000'
      });
    } catch (err) {
      // 忽略
    }
  }

  // 系统播放器兜底：MOV/AVI 内置内核未接入时，用户至少能用系统播放器打开（P0-5）
  private async openWithSystem(): Promise<void> {
    if (this.list.length === 0) {
      return;
    }
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const want: Want = {
        action: 'ohos.want.action.viewData',
        uri: this.list[this.idx].uri,
        type: 'video/*',
        // 显式把读 URI 授权传给系统播放器，避免对方拿不到文件（N-P2-10）
        flags: wantConstant.Flags.FLAG_AUTH_READ_URI_PERMISSION
      };
      await ctx.startAbility(want);
    } catch (err) {
      this.safeToast({ message: '没有可打开该格式的系统应用' });
    }
  }

  // 播控层的圆形按钮：系统材质在播放页（普通页面）不生效，这里用半透明底 + 描边，
  // 保证在任意画面上都能看清轮廓；尺寸 44，整块可点。
  @Builder
  glassIcon(symbol: Resource, filled: boolean, onTap: () => void, label: string) {
    Stack() {
      SymbolGlyph(symbol)
        .fontSize(22)
        .fontColor([filled ? '#FFD24D' : '#FFFFFF'])
        .renderingStrategy(SymbolRenderingStrategy.SINGLE)
    }
    .width(44)
    .height(44)
    .borderRadius(22)
    // 深色半透明 + 细白边：在亮/暗画面上都能看清轮廓（系统材质在播放页不生效范围）
    .backgroundColor('#59000000')
    .border({ width: 0.8, color: '#4DFFFFFF' })
    .onClick(() => {
      this.markUiTap();
      onTap();
    })
    .accessibilityText(label)
  }

  private toggleFav(): void {
    if (this.list.length === 0) {
      return;
    }
    const uri: string = this.list[this.idx].uri;
    LibraryVM.toggleFavorite(uri);
    this.fav = LibraryVM.isFavorite(uri);
    this.safeToast({ message: this.fav ? '已收藏' : '已取消收藏' });
  }

  @Builder
  topBar() {
    Row({ space: 12 }) {
      this.glassIcon($r('sys.symbol.chevron_left'), false, () => this.getUIContext().getRouter().back(), '返回')
      Text(this.title)
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .fontColor('#FFFFFF')
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      if (this.fav) {
        this.glassIcon($r('sys.symbol.star_fill'), true, () => this.toggleFav(), '取消收藏')
      } else {
        this.glassIcon($r('sys.symbol.star'), false, () => this.toggleFav(), '收藏')
      }
    }
    .padding({ left: 16, right: 16, top: 22 + this.safeTop, bottom: 10 })
    .width('100%')
    // 触控按下即打时间戳：控件点击/长按不会穿透成「点画面」或长按 2x（P1-7）
    .onTouch((e: TouchEvent) => {
      if (e.type === TouchType.Down || e.type === TouchType.Up) {
        this.markUiTap();
      }
    })
  }

  @Builder
  bottomBar() {
    Column({ space: 6 }) {
      // 音量交给系统（设备音量键 / 播控中心），不再自绘「应用音量」滑杆（按用户反馈恢复）
      // 第一行：进度条（未播放轨道加深，当前进度更清楚）
      Row({ space: 8 }) {
        Text(fmtClock(this.curTime)).fontSize(11).fontColor('#DDDDDD')
        Slider({ value: this.curTime, min: 0, max: this.durMs, style: SliderStyle.OutSet })
          .layoutWeight(1)
          .selectedColor('#3D8BFF')
          .trackColor('#4DFFFFFF')
          .blockColor('#FFFFFF')
          .onChange((v: number, mode: SliderChangeMode) => {
            if (mode === SliderChangeMode.Begin) {
              this.dragging = true;
              // 拖动超过 5s 时控件不能自动隐藏（P1-7）
              this.cancelHide();
            } else if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
              this.dragging = false;
              this.curTime = v;
              this.ctrl.seek(v);
              this.scheduleHide();
            } else {
              this.curTime = v;
            }
          })
        Text(fmtClock(this.durMs)).fontSize(11).fontColor('#DDDDDD')
      }
      .width('100%')

      // 第二行：上一集 / 播放暂停 / 下一集 / 倍速 / 选集 / 小窗 / 全屏
      Row({ space: 8 }) {
        Stack() {
          SymbolGlyph($r('sys.symbol.backward_end_fill'))
            .fontSize(26)
            .fontColor([this.hasPrev() ? '#FFFFFF' : '#4DFFFFFF'])
            .renderingStrategy(SymbolRenderingStrategy.SINGLE)
        }
        .width(40)
        .height(40)
        .onClick(() => {
          this.markUiTap();
          this.prevEpisode();
        })
        .accessibilityText('上一集')

        Stack() {
          SymbolGlyph(this.playing ? $r('sys.symbol.pause_fill') : $r('sys.symbol.play_fill'))
            .fontSize(28)
            .fontColor(['#FFFFFF'])
            .renderingStrategy(SymbolRenderingStrategy.SINGLE)
        }
        .width(46)
        .height(46)
        .borderRadius(23)
        .backgroundColor('#33000000')
        .onClick(() => {
          this.markUiTap();
          this.ctrl.toggle();
        })
        .accessibilityText(this.playing ? '暂停' : '播放')

        Stack() {
          SymbolGlyph($r('sys.symbol.forward_end_fill'))
            .fontSize(26)
            .fontColor([this.hasNext() ? '#FFFFFF' : '#4DFFFFFF'])
            .renderingStrategy(SymbolRenderingStrategy.SINGLE)
        }
        .width(40)
        .height(40)
        .onClick(() => {
          this.markUiTap();
          this.nextEpisode();
        })
        .accessibilityText('下一集')

        Blank()

        // 文本按钮统一 44 高，热区不小于 44vp（P2-9）
        Text(SPEEDS[this.speedIdx] + '×')
          .fontSize(14)
          .fontColor('#FFFFFF')
          .height(44)
          .padding({ left: 8, right: 8 })
          .onClick(() => this.markUiTap())
          .bindMenu(this.speedMenuBuilder)
          .accessibilityText('倍速')
        Text('选集')
          .fontSize(14)
          .fontColor('#FFFFFF')
          .height(44)
          .padding({ left: 8, right: 8 })
          .onClick(() => {
            this.markUiTap();
            this.panelOpen = !this.panelOpen;
            this.scheduleHide();
          })
          .accessibilityText('选集')
        Text('小窗')
          .fontSize(14)
          .fontColor('#FFFFFF')
          .height(44)
          .padding({ left: 8, right: 8 })
          .onClick(() => {
            this.markUiTap();
            this.enterPiP();
          })
          .accessibilityText('画中画')
        if (!this.is2in1()) {
          Stack() {
            SymbolGlyph(this.landscape ? $r('sys.symbol.exit_full_screen') : $r('sys.symbol.fullscreen'))
              .fontSize(21)
              .fontColor(['#FFFFFF'])
              .renderingStrategy(SymbolRenderingStrategy.SINGLE)
          }
          .width(44)
          .height(44)
          .borderRadius(22)
          .onClick(() => {
            this.markUiTap();
            this.toggleFullscreen();
          })
          .accessibilityText(this.landscape ? '退出全屏' : '全屏')
        }
      }
      .width('100%')
    }
    // 左右各留 22vp，避开屏幕圆角；播放/倍速等文字大一号
    .padding({ left: 22, right: 22, top: 8, bottom: 10 + this.safeBottom })
    .width('100%')
    .linearGradient({ angle: 180, colors: [['#00000000', 0], ['#CC000000', 1]] })
    .onTouch((e: TouchEvent) => {
      if (e.type === TouchType.Down || e.type === TouchType.Up) {
        this.markUiTap();
      }
    })
  }

  @Builder
  speedMenuBuilder() {
    Menu() {
      ForEach(SPEEDS, (s: number) => {
        MenuItem({
          content: (s === SPEEDS[this.speedIdx] ? '✓  ' : '') + s + '×'
        }).onClick(() => {
          this.speedIdx = SPEEDS.indexOf(s);
          this.ctrl.setSpeed(s);
        })
      }, (s: number) => s.toString())
    }
  }

  build() {
    Stack() {
      // 视频 Surface（播放画面不施加沉浸材质，输出=片源解码结果）
      Column() {
        XComponent({ id: 'yvideo-surface', type: XComponentType.SURFACE, controller: this.xc })
          .width('100%')
          .height('100%')
          .onLoad(() => this.onXcLoad())
      }
      .width('100%')
      .height('100%')
      .backgroundColor('#000000')

      // 手势层：点击呼出 / 长按 2x / 下滑锁定（并行手势组）
      Column()
        .width('100%')
        .height('100%')
        .gesture(
          GestureGroup(GestureMode.Parallel,
            TapGesture({ count: 1 }).onAction(() => this.onTapSurface()),
            LongPressGesture({ duration: 500, repeat: false })
              .onAction(() => this.startBoost())
              .onActionEnd(() => this.endBoost())
              .onActionCancel(() => this.endBoost()),
            PanGesture({ direction: PanDirection.Vertical, fingers: 1, distance: 40 })
              .onActionStart((e: PanGestureEvent) => this.onPan(e.offsetY))
              .onActionUpdate((e: PanGestureEvent) => this.onPan(e.offsetY))
              .onActionEnd(() => this.endBoost())
          )
        )

      // 顶部栏 / 底部播控：容器满幅且 Transparent（空白区点击可呼出/隐藏），
      // 控件条自身 Block，避免点控件时穿透到下层手势层（P1-7）。
      if (this.showControls && !this.locked && !this.panelOpen) {
        Column() {
          this.topBar()
          Blank()
          this.bottomBar()
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.SpaceBetween)
        .hitTestBehavior(HitTestMode.Transparent)
      }

      // 长按 2x 中性提示（不做特殊颜色/教学标识）
      if (this.boosting) {
        Column() {
          Text(this.boostText)
            .fontSize(16)
            .fontColor('#FFFFFF')
            .padding({ left: 16, right: 16, top: 10, bottom: 10 })
            .borderRadius(12)
            .backgroundColor('#66000000')
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .hitTestBehavior(HitTestMode.None)
      }

      // 锁定层
      if (this.locked) {
        Column() {
          Text('已锁定 · 下滑解锁')
            .fontSize(13)
            .fontColor('#FFFFFF')
            .padding({ left: 14, right: 14, top: 8, bottom: 8 })
            .borderRadius(16)
            .backgroundColor('#66000000')
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .gesture(
          PanGesture({ direction: PanDirection.Vertical, fingers: 1, distance: 60 })
            .onActionStart((e: PanGestureEvent) => this.onPan(e.offsetY))
            .onActionUpdate((e: PanGestureEvent) => this.onPan(e.offsetY))
        )
      }

      // 选集悬浮层：宽度只占面板，不铺满整屏
      if (this.panelOpen && !this.locked) {
        Column() {
          EpisodePanel({
            items: this.list,
            currentIdx: this.idx,
            onPick: (i: number) => {
              this.panelOpen = false;
              if (i !== this.idx) {
                this.persistProgress(true);
                // 选集切集与上/下集按钮一致，恢复该集自己的进度（N-P1-2）
                this.switchTo(i, LibraryVM.resumeOf(this.list[i].uri));
              }
            },
            onClose: () => this.panelOpen = false
          })
        }
        // 恢复为原本验证过的选集布局：整屏容器 + 右对齐，面板宽度由 EpisodePanel 自己决定
        .width('100%')
        .height('100%')
        .alignItems(HorizontalAlign.End)
        .hitTestBehavior(HitTestMode.None)
      }

      // 错误明示（绝不静默失败）：返回 + 系统播放器兜底 + 中间大字提示原因
      if (this.errorMsg.length > 0) {
        Stack({ alignContent: Alignment.TopStart }) {
          Column({ space: 12 }) {
            SymbolGlyph($r('sys.symbol.exclamationmark_circle'))
              .fontSize(44)
              .fontColor(['#FFFFFF'])
              .renderingStrategy(SymbolRenderingStrategy.SINGLE)
              .opacity(0.9)
            Text('无法播放')
              .fontSize(24)
              .fontWeight(FontWeight.Bold)
              .fontColor('#FFFFFF')
            Text(this.errorMsg)
              .fontSize(15)
              .lineHeight(22)
              .fontColor('#CCCCCC')
              .textAlign(TextAlign.Center)
              .padding({ left: 32, right: 32 })
            Row({ space: 12 }) {
              Button('用系统播放器打开')
                .type(ButtonType.Normal)
                .height(44)
                .borderRadius(22)
                .fontSize(14)
                .fontColor('#FFFFFF')
                .backgroundColor('#33FFFFFF')
                .onClick(() => this.openWithSystem())
              Button('返回')
                .type(ButtonType.Normal)
                .height(44)
                .borderRadius(22)
                .fontSize(14)
                .fontColor('#FFFFFF')
                .backgroundColor('#1FFFFFFF')
                .onClick(() => this.getUIContext().getRouter().back())
            }
            .margin({ top: 8 })
          }
          .width('100%')
          .height('100%')
          .justifyContent(FlexAlign.Center)
          .padding({ bottom: this.safeBottom })

          // 左上角返回必须最后声明（Stack 后声明的在上层），否则会被整屏错误信息层挡住
          Row({ space: 10 }) {
            ImmersiveButton({ glyph: '‹', btnSize: 44, onTap: () => this.getUIContext().getRouter().back() })
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 12 + this.safeTop })
        }
        .width('100%')
        .height('100%')
        .backgroundColor('#E6000000')
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#000000')
    .alignContent(Alignment.Center)
  }
}
