import { window, router, PiPWindow } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { AVVolumePanel } from '@kit.AudioKit';
import { SPEEDS, LONG_PRESS_SPEED, AUTO_HIDE_MS } from '../common/Constants';
import { MediaItem } from '../model/MediaItem';
import { PlayerController } from '../service/PlayerController';
import { DemuxPlayer } from '../service/DemuxPlayer';

import { LibraryVM } from '../viewmodel/LibraryVM';
import { ImmersiveButton } from '../components/ImmersiveButton';
import { EpisodePanel } from '../components/EpisodePanel';

// 播放页：点击呼出上下栏 / 5s 自动隐藏 / 可拖进度条 / 四档倍速 + 长按 2x（下滑锁定、再下滑取消）
// / 选集悬浮半透明列表 / 双音量 / 自动连播（最后一集停止）/ MOV·AVI 明确报因（绝不静默失败）。
@Entry
@Component
struct PlayerPage {
  @StorageLink('isDark') isDark: boolean = true;
  @StorageLink('bp') bp: string = 'md';
  @StorageLink('appVolume') appVolume: number = 100;
  @StorageLink('safeTop') safeTop: number = 0;
  @StorageLink('safeBottom') safeBottom: number = 0;
  @StorageLink('appBgTick') @Watch('onAppBg') appBgTick: number = 0;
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
  // 控件点击与「点击画面呼出/隐藏控件」的隔离时间戳：
  // 播控层容器是 Transparent 命中模式，子控件点击会同时落到下层手势层，
  // 不隔离会导致「点选集 → 面板刚打开又被画面点击关掉」。
  private lastUiTap: number = 0;
  // 画中画控制器（首次点「小窗」时创建并复用）
  private pip: PiPWindow.PiPController | undefined = undefined;

  aboutToAppear(): void {
    const p = router.getParams() as Record<string, Object>;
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
    this.persistProgress();
    this.ctrl.release();
    this.exitImmersive();
    this.restoreOrientation();
    if (this.pip !== undefined) {
      this.pip.stopPiP().catch(() => {});
      this.pip = undefined;
    }
  }

  private bindCallbacks(): void {
    this.ctrl.cb = {
      onState: (s: string) => {
        this.playing = s === 'playing';
        if (s === 'prepared') {
          this.ctrl.setSpeed(SPEEDS[this.speedIdx]);
          // 建好 PiP 控制器并开启自动小窗：用户从底部上滑退到桌面时自动进小窗继续播放
          this.prepareAutoPiP();
        }
      },
      onTime: (t: number) => {
        if (!this.dragging) {
          this.curTime = t;
        }
        if (t - this.lastSavedMs > 5000) {
          this.persistProgress();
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
        this.errorMsg = m;
        this.showControls = true;
      }
    };
  }

  private currentItem(): MediaItem {
    return this.list[this.idx];
  }

  private async loadCurrent(resume: number): Promise<void> {
    if (this.list.length === 0) {
      this.errorMsg = '没有可播放的片源';
      return;
    }
    const item: MediaItem = this.list[this.idx];
    this.title = item.name;
    this.fav = LibraryVM.isFavorite(item.uri);
    const chk = DemuxPlayer.check(item.ext);
    if (!chk.supported) {
      this.errorMsg = chk.message;
      return;
    }
    this.errorMsg = '';
    try {
      const ctx = getContext(this) as common.UIAbilityContext;
      await this.ctrl.load(item.uri, this.surfaceId, resume);
      await this.ctrl.initSession(ctx, item.name);
      LibraryVM.recordPlay(item.uri);
    } catch (err) {
      this.errorMsg = `无法打开该文件：${(err as Error).message}`;
    }
  }

  private onXcLoad(): void {
    this.surfaceId = this.xc.getXComponentSurfaceId();
    if (this.pendingLoad) {
      this.pendingLoad = false;
      this.loadCurrent(this.resumeMs);
    }
  }

  private persistProgress(): void {
    if (this.list.length > 0) {
      const uri: string = this.list[this.idx].uri;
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
  }

  private onEnded(): void {
    this.persistProgress();
    if (this.list.length > 0) {
      LibraryVM.markFinished(this.list[this.idx].uri, true);
    }
    if (this.idx < this.list.length - 1) {
      this.switchTo(this.idx + 1, 0);
    } else {
      LibraryVM.saveProgress(this.list[this.idx].uri, 0);
      this.getUIContext().getPromptAction().showToast({ message: '已是最后一集' });
    }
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
    this.persistProgress();
    const target: number = this.idx - 1;
    this.switchTo(target, LibraryVM.progressOf(this.list[target].uri));
  }

  private nextEpisode(): void {
    if (!this.hasNext()) {
      return;
    }
    this.persistProgress();
    const target: number = this.idx + 1;
    this.switchTo(target, LibraryVM.progressOf(this.list[target].uri));
  }

  // 提前创建 PiP 控制器并打开 autoStart：上滑回桌面时系统自动进入小窗
  private async prepareAutoPiP(): Promise<void> {
    if (this.pip !== undefined || !PiPWindow.isPiPEnabled()) {
      return;
    }
    try {
      const ctx = getContext(this) as common.UIAbilityContext;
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
      controller.setAutoStartEnabled(true);
      controller.on('stateChange', (state: PiPWindow.PiPState) => {
        if (state === PiPWindow.PiPState.STOPPED) {
          // 用户点小窗上的 X：必须停止播放，否则后台还在出声
          this.persistProgress();
          this.ctrl.pause();
        } else if (state === PiPWindow.PiPState.STARTED) {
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

  // 兜底：设备不支持 PiP 时，退到后台就暂停，避免「退出了还在放」
  onAppBg(): void {
    if (!PiPWindow.isPiPEnabled() && this.playing) {
      this.ctrl.pause();
    }
  }

  // 画中画：系统 PiPWindow（手机/平板支持；不支持时如实提示）
  private async enterPiP(): Promise<void> {
    try {
      if (!PiPWindow.isPiPEnabled()) {
        this.getUIContext().getPromptAction().showToast({ message: '当前设备不支持画中画' });
        return;
      }
      if (this.pip === undefined) {
        await this.prepareAutoPiP();
      }
      if (this.pip === undefined) {
        this.getUIContext().getPromptAction().showToast({ message: '当前设备不支持画中画' });
        return;
      }
      await this.pip.startPiP();
      this.scheduleHide();
      // 关键：起小窗后把应用退到后台（“推出到上一级”），小窗留在桌面上继续播放；
      // 之前不退后台 → 页面还停在播放页且画面被小窗拿走，看起来就是黑屏，返回还会把 PiP 关掉。
      setTimeout(() => {
        const ctx2 = getContext(this) as common.UIAbilityContext;
        ctx2.moveAbilityToBackground().catch(() => {});
      }, 180);
    } catch (err) {
      this.getUIContext().getPromptAction().showToast({
        message: '画中画启动失败：' + (err as Error).message
      });
    }
  }

  private switchTo(i: number, resume: number): void {
    this.idx = i;
    this.curTime = 0;
    this.loadCurrent(resume);
    this.scheduleHide();
  }

  private scheduleHide(): void {
    if (this.hideTimer >= 0) {
      clearTimeout(this.hideTimer);
    }
    this.hideTimer = setTimeout(() => {
      this.showControls = false;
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
    this.boosting = true;
    this.boostText = `${LONG_PRESS_SPEED.toFixed(1)}× 快进中`;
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
      this.getUIContext().getPromptAction().showToast({ message: '已锁定 2.0×' });
    } else if (this.locked && offsetY > 80 && !this.boosting) {
      this.locked = false;
      this.ctrl.endLongPressBoost(false);
      this.getUIContext().getPromptAction().showToast({ message: '已取消锁定' });
    }
  }

  private async goImmersive(): Promise<void> {
    try {
      const ctx = getContext(this) as common.UIAbilityContext;
      const w = await window.getLastWindow(ctx);
      await w.setWindowLayoutFullScreen(true);
      await w.setWindowSystemBarEnable([]);
    } catch (err) {
      // 沉浸失败不阻塞播放
    }
  }

  // 退出播放页只恢复系统栏，**不退出全屏布局**：
  // 之前把 layoutFullScreen 关掉，会让 Index 顶部多出一条白边、底部 Dock 整体上移（用户反馈第 6 条）。
  // 全屏 = 强制横屏（手机横过来看视频）；再点一次回到竖屏
  private async toggleFullscreen(): Promise<void> {
    try {
      const ctx = getContext(this) as common.UIAbilityContext;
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
    }
  }

  // 离开播放页恢复竖屏，避免影响列表页
  private restoreOrientation(): void {
    try {
      const ctx = getContext(this) as common.UIAbilityContext;
      window.getLastWindow(ctx).then((w: window.Window) => {
        w.setPreferredOrientation(window.Orientation.PORTRAIT).catch(() => {});
      }).catch(() => {});
    } catch (err) {
      // 忽略
    }
  }

  private async exitImmersive(): Promise<void> {
    try {
      const ctx = getContext(this) as common.UIAbilityContext;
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

  private fmt(ms: number): string {
    const s: number = Math.floor(ms / 1000);
    const m: number = Math.floor(s / 60);
    const ss: number = s % 60;
    return `${m.toString().padStart(2, '0')}:${ss.toString().padStart(2, '0')}`;
  }

  // 播控层的圆形按钮：系统材质在播放页（普通页面）不生效，这里用半透明底 + 背景模糊 + 描边，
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
    this.getUIContext().getPromptAction().showToast({ message: this.fav ? '已收藏' : '已取消收藏' });
  }

  @Builder
  topBar() {
    Row({ space: 12 }) {
      this.glassIcon($r('sys.symbol.chevron_left'), false, () => router.back(), '返回')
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
  }

  @Builder
  bottomBar() {
    Column({ space: 6 }) {
      Row({ space: 10 }) {
        AVVolumePanel()
          .height(40)
        Text('应用音量')
          .fontSize(11)
          .fontColor('#DDDDDD')
        Slider({ value: this.appVolume, min: 0, max: 100, style: SliderStyle.OutSet })
          .layoutWeight(1)
          .onChange((v: number, mode: SliderChangeMode) => {
            if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
              LibraryVM.setAppVolume(Math.round(v));
            }
          })
      }
      .width('100%')

      // 第一行：进度条（未播放轨道加深，当前进度更清楚）
      Row({ space: 8 }) {
        Text(this.fmt(this.curTime)).fontSize(11).fontColor('#DDDDDD')
        Slider({ value: this.curTime, min: 0, max: this.durMs, style: SliderStyle.OutSet })
          .layoutWeight(1)
          .selectedColor('#3D8BFF')
          .trackColor('#4DFFFFFF')
          .blockColor('#FFFFFF')
          .onChange((v: number, mode: SliderChangeMode) => {
            if (mode === SliderChangeMode.Begin) {
              this.dragging = true;
            } else if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
              this.dragging = false;
              this.curTime = v;
              this.ctrl.seek(v);
              this.scheduleHide();
            } else {
              this.curTime = v;
            }
          })
        Text(this.fmt(this.durMs)).fontSize(11).fontColor('#DDDDDD')
      }
      .width('100%')

      // 第二行：上一集 / 播放暂停 / 下一集 / 倍速 / 选集 / 小窗 / 全屏
      Row({ space: 8 }) {
        Stack() {
          SymbolGlyph($r('sys.symbol.backward_end_fill'))
            .fontSize(24)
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
            .fontSize(26)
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
            .fontSize(24)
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

        Text(SPEEDS[this.speedIdx] + '×')
          .fontSize(12)
          .fontColor('#FFFFFF')
          .onClick(() => this.markUiTap())
          .bindMenu(this.speedMenuBuilder)
        Text('选集')
          .fontSize(12)
          .fontColor('#FFFFFF')
          .onClick(() => {
            this.markUiTap();
            this.panelOpen = !this.panelOpen;
            this.scheduleHide();
          })
        Text('小窗')
          .fontSize(12)
          .fontColor('#FFFFFF')
          .onClick(() => {
            this.markUiTap();
            this.enterPiP();
          })
        Stack() {
          SymbolGlyph(this.landscape ? $r('sys.symbol.exit_full_screen') : $r('sys.symbol.fullscreen'))
            .fontSize(19)
            .fontColor(['#FFFFFF'])
            .renderingStrategy(SymbolRenderingStrategy.SINGLE)
        }
        .width(34)
        .height(34)
        .borderRadius(17)
        .onClick(() => {
          this.markUiTap();
          this.toggleFullscreen();
        })
        .accessibilityText(this.landscape ? '退出全屏' : '全屏')
      }
      .width('100%')
      .width('100%')
    }
    .padding({ left: 12, right: 12, top: 8, bottom: 10 + this.safeBottom })
    .width('100%')
    .linearGradient({ angle: 180, colors: [['#00000000', 0], ['#CC000000', 1]] })
  }

  @Builder
  moreMenu() {
    Menu() {
      MenuItem({ content: '选集' }).onClick(() => {
        this.panelOpen = !this.panelOpen;
        this.scheduleHide();
      })
      MenuItem({ content: '小窗播放' }).onClick(() => this.enterPiP())
      MenuItem({ content: this.landscape ? '退出全屏' : '全屏' }).onClick(() => this.toggleFullscreen())
      MenuItem({ content: '倍速 0.5×' })
        .selected(this.speedIdx === 0)
        .selectIcon(true)
        .onClick(() => this.setSpeedIndex(0))
      MenuItem({ content: '倍速 1×' })
        .selected(this.speedIdx === 1)
        .selectIcon(true)
        .onClick(() => this.setSpeedIndex(1))
      MenuItem({ content: '倍速 1.5×' })
        .selected(this.speedIdx === 2)
        .selectIcon(true)
        .onClick(() => this.setSpeedIndex(2))
      MenuItem({ content: '倍速 2×' })
        .selected(this.speedIdx === 3)
        .selectIcon(true)
        .onClick(() => this.setSpeedIndex(3))
    }
  }

  private setSpeedIndex(i: number): void {
    this.speedIdx = i;
    this.ctrl.setSpeed(SPEEDS[i]);
  }

  @Builder
  speedMenuBuilder() {
    Menu() {
      ForEach(SPEEDS, (s: number) => {
        MenuItem({
          content: (s === SPEEDS[this.speedIdx] ? '✓  ' : '') + `${s}×`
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

      // 顶部栏 / 底部播控（容器满幅但不拦截空白区触摸）
      if (this.showControls && !this.locked) {
        Column() { this.topBar() }
          .width('100%')
          .height('100%')
          .justifyContent(FlexAlign.Start)
          .hitTestBehavior(HitTestMode.Transparent)

        Column() { this.bottomBar() }
          .width('100%')
          .height('100%')
          .justifyContent(FlexAlign.End)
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

      // 选集悬浮层
      if (this.panelOpen && !this.locked) {
        Column() {
          EpisodePanel({
            items: this.list,
            currentIdx: this.idx,
            onPick: (i: number) => {
              this.panelOpen = false;
              if (i !== this.idx) {
                this.persistProgress();
                this.switchTo(i, 0);
              }
            },
            onClose: () => this.panelOpen = false
          })
        }
        .width('100%')
        .height('100%')
        .alignItems(HorizontalAlign.End)
        .hitTestBehavior(HitTestMode.None)
      }

      // 错误明示（绝不静默失败）：返回键固定在左上角（原生沉浸光感圆按钮），中间大字提示原因
      if (this.errorMsg.length > 0) {
        Stack({ alignContent: Alignment.TopStart }) {
          Row() {
            ImmersiveButton({ glyph: '‹', btnSize: 44, onTap: () => router.back() })
          }
          .width('100%')
          .padding({ left: 16, right: 16, top: 12 + this.safeTop })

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
          }
          .width('100%')
          .height('100%')
          .justifyContent(FlexAlign.Center)
          .padding({ bottom: this.safeBottom })
          .hitTestBehavior(HitTestMode.None)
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