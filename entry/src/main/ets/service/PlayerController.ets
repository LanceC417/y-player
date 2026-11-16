import { media } from '@kit.MediaKit';
import { avSession as AVSessionManager } from '@kit.AVSessionKit';
import { common, wantAgent } from '@kit.AbilityKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { BusinessError, SuppressWarnings, SuppressWarningsType } from '@kit.BasicServicesKit';
import { image } from '@kit.ImageKit';
import { YLogger } from '../common/YLogger';
import { SPEEDS } from '../common/Constants';
import { MediaItem } from '../model/MediaItem';
import { ThumbnailService, THUMB_WIDTH, THUMB_HEIGHT } from './ThumbnailService';

const TAG: string = 'PlayerController';

export interface PlayerCallbacks {
  onState?: (state: string) => void;
  onTime?: (ms: number) => void;
  onDuration?: (ms: number) => void;
  onComplete?: () => void;
  onError?: (msg: string) => void;
  // 播控中心「上一集 / 下一集」由页面决定播放列表的临接关系
  onNext?: () => void;
  onPrev?: () => void;
}

// 系统清单内格式（mp4/m4v/mkv/ts/flv）走 AVPlayer；MOV/AVI 见 DemuxPlayer。
// 长按 2x 覆盖任意档位、松手恢复；锁定后保持（docs/功能方案 §3.3）。
// 声明设备 phone/tablet/2in1 均支持 media 能力（SDK 元数据 createAVPlayer 覆盖全部设备），
// 该 SYSCAP 静态检查按「全设备最小能力集」判定，在此显式声明已确认。
@SuppressWarnings({ rules: [SuppressWarningsType.SYSCAP] })
export class PlayerController {
  private avPlayer?: media.AVPlayer;
  private session?: AVSessionManager.AVSession;
  private file?: fs.File;
  private currentUri: string = '';
  // 每次 load / release 自增：旧 player 的异步回调一律丢弃（P1-2）
  private generation: number = 0;
  private pendingSpeed: number = 1.0;
  state: string = 'idle';
  duration: number = 0;
  time: number = 0;
  // 视频显示尺寸（用于画中画窗口比例：横屏视频给横屏小窗）
  videoWidth: number = 0;
  videoHeight: number = 0;
  speed: number = 1.0;
  private boostPrevSpeed: number = 1.0;
  // 保存 surfaceId：真机上偶发「有声音没画面」，prepared 后重新绑定一次 surface 可恢复
  private surfaceId: string = '';
  // 播控中心元数据：标题 / 片长 / 封面（N-P2-8）
  private metaTitle: string = '';
  private coverKey: string = '';
  private coverPm: image.PixelMap | undefined = undefined;
  private sessionGen: number = 0;
  cb?: PlayerCallbacks;

  async load(uri: string, surfaceId: string, resumeMs: number): Promise<void> {
    const gen: number = ++this.generation;
    await this.releaseResources();
    if (gen !== this.generation) {
      return;
    }
    this.currentUri = uri;
    // 新片源从零开始：避免 initSession/prepared 之前的元数据沿用上一集的片长/进度（N-P2-9）
    this.duration = 0;
    this.time = 0;
    this.videoWidth = 0;
    this.videoHeight = 0;
    let opened: fs.File | undefined = undefined;
    try {
      opened = await fs.open(uri, fs.OpenMode.READ_ONLY);
    } catch (err) {
      YLogger.warn(TAG + ': open source failed ' + (err as Error).message);
      throw err as Error;
    }
    if (opened === undefined) {
      return;
    }
    const file: fs.File = opened;
    if (gen !== this.generation) {
      try {
        fs.closeSync(file);
      } catch (err) {
        // 忽略
      }
      return;
    }
    this.file = file;
    this.surfaceId = surfaceId;
    let created: media.AVPlayer | undefined = undefined;
    try {
      created = await media.createAVPlayer();
    } catch (err) {
      YLogger.warn(TAG + ': createAVPlayer failed ' + (err as Error).message);
      throw err as Error;
    }
    if (created === undefined) {
      try {
        fs.closeSync(file);
      } catch (err) {
        // 忽略
      }
      return;
    }
    const player: media.AVPlayer = created;
    if (gen !== this.generation) {
      try {
        await player.release();
      } catch (err) {
        // 忽略
      }
      try {
        fs.closeSync(file);
      } catch (err) {
        // 忽略
      }
      return;
    }
    this.avPlayer = player;
    this.state = 'initializing';
    YLogger.info(TAG + ': load surfaceId=' + surfaceId.length + ' chars');

    // 先注册监听再设源：initialized 事件若在注册前到达，prepare 永远不会被调用（P1-20）
    player.on('stateChange', (st: string) => {
      this.handleState(gen, player, st, resumeMs).catch((err: Error) => {
        this.fail(gen, err.message);
      });
    });
    player.on('timeUpdate', (t: number) => {
      if (gen !== this.generation) {
        return;
      }
      this.time = t;
      this.cb?.onTime?.(t);
      // 播控中心进度与锁屏进度同步（约 1s 一次，AVSession 自身会节流）
      this.syncSession().catch(() => {});
    });
    player.on('durationUpdate', (d: number) => {
      if (gen !== this.generation) {
        return;
      }
      this.duration = d;
      this.cb?.onDuration?.(d);
      this.applyMetadata().catch(() => {});
    });
    player.on('error', (err: BusinessError) => {
      this.fail(gen, err.message);
    });

    player.fdSrc = { fd: file.fd };
  }

  private async handleState(gen: number, player: media.AVPlayer, st: string, resumeMs: number): Promise<void> {
    if (gen !== this.generation || player !== this.avPlayer) {
      // 旧 player 的回调：不更新 UI、不再操作播放器
      return;
    }
    this.state = st;
    YLogger.info(TAG + ': state=' + st);
    if (st === 'initialized') {
      if (this.surfaceId.length > 0) {
        try {
          player.surfaceId = this.surfaceId;
          YLogger.info(TAG + ': surface bound at initialized');
        } catch (err) {
          YLogger.error(TAG + ': bind surface at initialized failed: ' + (err as Error).message);
        }
      }
      try {
        await player.prepare();
      } catch (err) {
        YLogger.warn(TAG + ': prepare failed ' + (err as Error).message);
        throw err as Error;
      }
      return;
    }
    if (st === 'prepared') {
      this.duration = player.duration;
      // 尺寸必须在通知 UI 之前写入：PlayerPage 在 onState('prepared') 里建 PiP 窗口（P1-9）
      try {
        this.videoWidth = player.width;
        this.videoHeight = player.height;
      } catch (err) {
        // 部分版本不提供尺寸
      }
      this.cb?.onDuration?.(player.duration);
      this.applyMetadata().catch(() => {});
      try {
        player.videoScaleType = media.VideoScaleType.VIDEO_SCALE_TYPE_SCALED_ASPECT;
      } catch (err) {
        YLogger.warn(TAG + ': videoScaleType failed: ' + (err as Error).message);
      }
      YLogger.info(TAG + ': prepared duration=' + player.duration +
        ' size=' + this.videoWidth + 'x' + this.videoHeight);
      this.cb?.onState?.(st);
      if (this.pendingSpeed !== 1.0) {
        await this.applySpeed(player, this.pendingSpeed);
      }
      if (resumeMs > 0 && resumeMs < player.duration) {
        await player.seek(resumeMs);
      }
      try {
        await player.play();
      } catch (err) {
        YLogger.warn(TAG + ': play on prepared failed ' + (err as Error).message);
        throw err as Error;
      }
      await this.syncSession();
      return;
    }
    if (st === 'completed') {
      this.cb?.onState?.(st);
      this.cb?.onComplete?.();
      await this.syncSession();
      return;
    }
    if (st === 'playing' || st === 'paused' || st === 'stopped') {
      this.cb?.onState?.(st);
      await this.syncSession();
      return;
    }
    this.cb?.onState?.(st);
  }

  private fail(gen: number, message: string): void {
    if (gen !== this.generation) {
      return;
    }
    YLogger.error(TAG + ' error: ' + message);
    this.state = 'error';
    this.cb?.onError?.(message);
  }

  // XComponent 的 surface 在真机上可能被重建（页面切换/窗口变化），拿到新 id 时重新绑定，
  // 否则会出现「有声音、画面黑屏」（播放器还绑在旧 surface 上）。
  updateSurface(surfaceId: string): void {
    if (surfaceId.length === 0) {
      return;
    }
    this.surfaceId = surfaceId;
    if (this.avPlayer !== undefined && this.state !== 'idle' && this.state !== 'released') {
      try {
        this.avPlayer.surfaceId = surfaceId;
      } catch (err) {
        YLogger.warn(TAG + ': surface re-bind failed: ' + (err as Error).message);
      }
    }
  }

  async play(): Promise<void> {
    if (this.avPlayer === undefined) {
      return;
    }
    YLogger.info(TAG + ': play()');
    try {
      await this.avPlayer.play();
    } catch (err) {
      YLogger.warn(TAG + ': play failed ' + (err as Error).message);
    }
  }

  async pause(): Promise<void> {
    if (this.avPlayer === undefined) {
      return;
    }
    YLogger.info(TAG + ': pause()');
    try {
      await this.avPlayer.pause();
    } catch (err) {
      YLogger.warn(TAG + ': pause failed ' + (err as Error).message);
    }
  }

  async toggle(): Promise<void> {
    if (this.state === 'playing') {
      await this.pause();
    } else {
      await this.play();
    }
  }

  async seek(ms: number): Promise<void> {
    if (this.avPlayer === undefined || this.duration <= 0) {
      return;
    }
    try {
      const target: number = Math.max(0, Math.min(ms, this.duration - 100));
      await this.avPlayer.seek(target);
      this.time = target;
      await this.syncSession();
    } catch (err) {
      YLogger.warn(TAG + ': seek failed ' + (err as Error).message);
    }
  }

  // speed ∈ SPEEDS（0.5/1/1.5/2 均有对应 PlaybackSpeed 枚举）。
  private static mapSpeed(speed: number): media.PlaybackSpeed {
    switch (speed) {
      case 0.5:
        return media.PlaybackSpeed.SPEED_FORWARD_0_50_X;
      case 1.5:
        return media.PlaybackSpeed.SPEED_FORWARD_1_50_X;
      case 2.0:
        return media.PlaybackSpeed.SPEED_FORWARD_2_00_X;
      default:
        return media.PlaybackSpeed.SPEED_FORWARD_1_00_X;
    }
  }

  private async applySpeed(player: media.AVPlayer, speed: number): Promise<void> {
    try {
      await player.setSpeed(PlayerController.mapSpeed(speed));
    } catch (err) {
      YLogger.warn(TAG + ' setSpeed failed: ' + (err as Error).message);
    }
  }

  async setSpeed(speed: number): Promise<void> {
    this.speed = speed;
    this.pendingSpeed = speed;
    if (this.avPlayer !== undefined && (this.state === 'prepared' || this.state === 'playing' ||
      this.state === 'paused' || this.state === 'completed')) {
      await this.applySpeed(this.avPlayer, speed);
    }
    await this.syncSession();
  }

  // 长按 2x：覆盖任意当前档位；未锁定松手恢复长按前倍速（非固定 1x）。
  async beginLongPressBoost(): Promise<void> {
    this.boostPrevSpeed = this.speed;
    await this.setSpeed(SPEEDS[3]);
  }

  async endLongPressBoost(locked: boolean): Promise<void> {
    if (!locked) {
      await this.setSpeed(this.boostPrevSpeed);
    }
  }

  // 对外释放：自增 generation，旧回调全部失效
  async release(): Promise<void> {
    this.generation++;
    await this.releaseResources();
  }

  private async releaseResources(): Promise<void> {
    this.sessionGen++;
    this.releaseCover();
    const player: media.AVPlayer | undefined = this.avPlayer;
    this.avPlayer = undefined;
    if (player !== undefined) {
      try {
        await player.release();
      } catch (err) {
        YLogger.warn(TAG + ': player release failed ' + (err as Error).message);
      }
    }
    if (this.file !== undefined) {
      try {
        fs.closeSync(this.file);
      } catch (err) {
        // 忽略
      }
      this.file = undefined;
    }
    if (this.session !== undefined) {
      try {
        await this.session.destroy();
      } catch (err) {
        // 忽略
      }
      this.session = undefined;
    }
    this.state = 'idle';
    this.speed = 1.0;
    this.pendingSpeed = 1.0;
  }

  // 播控中心 / 长按 2x 同步（AVSession）：注册完整命令监听，否则控制中心点暂停不生效（P1-1）。
  // item 用于片长/封面元数据；封面从缩略图缓存租用，session 销毁时归还（N-P2-8）。
  async initSession(ctx: common.UIAbilityContext, item: MediaItem): Promise<void> {
    const gen: number = ++this.sessionGen;
    try {
      this.releaseCover();
      this.metaTitle = item.name;
      if (this.session !== undefined) {
        try {
          await this.session.destroy();
        } catch (err) {
          // 忽略
        }
        this.session = undefined;
      }
      const session: AVSessionManager.AVSession = await AVSessionManager.createAVSession(ctx, 'yvideo-session', 'video');
      this.session = session;
      await this.applyMetadata();
      await session.setSupportedPlaySpeeds(SPEEDS);
      await session.activate();
      this.registerSessionCommands(session);
      await this.setLaunchAbility(ctx, session);
      await this.syncSession();
      // 封面异步加载，不阻塞起播；session 已被替换/释放时立即归还引用
      this.loadCover(item, gen).catch((err: Error) => {
        YLogger.warn(TAG + ': cover load failed ' + err.message);
      });
    } catch (err) {
      YLogger.warn(TAG + ': avSession init failed: ' + (err as Error).message);
    }
  }

  private async loadCover(item: MediaItem, gen: number): Promise<void> {
    const pm: image.PixelMap | null = await ThumbnailService.load(item.uri, THUMB_WIDTH, THUMB_HEIGHT, item.modifiedTime);
    if (pm === null) {
      return;
    }
    const key: string = ThumbnailService.keyOf(item.uri, THUMB_WIDTH, THUMB_HEIGHT, item.modifiedTime);
    if (gen !== this.sessionGen || this.session === undefined) {
      ThumbnailService.releaseKey(key);
      return;
    }
    this.coverKey = key;
    this.coverPm = pm;
    await this.applyMetadata();
  }

  private releaseCover(): void {
    if (this.coverKey.length > 0) {
      ThumbnailService.releaseKey(this.coverKey);
      this.coverKey = '';
    }
    this.coverPm = undefined;
  }

  private async applyMetadata(): Promise<void> {
    if (this.session === undefined) {
      return;
    }
    try {
      const meta: AVSessionManager.AVMetadata = {
        assetId: this.currentUri,
        title: this.metaTitle
      };
      if (this.duration > 0) {
        meta.duration = this.duration;
      }
      if (this.coverPm !== undefined) {
        meta.mediaImage = this.coverPm;
      }
      await this.session.setAVMetadata(meta);
    } catch (err) {
      YLogger.warn(TAG + ': setAVMetadata failed ' + (err as Error).message);
    }
  }

  // 播控命令逐个注册：单个命令失败只记日志，不影响其它命令（service 层无 UIContext，走 YLogger）。
  private registerSessionCommands(session: AVSessionManager.AVSession): void {
    try {
      session.on('play', () => {
        this.play().catch(() => {});
      });
    } catch (err) {
      YLogger.warn(TAG + ': avSession on play failed: ' + (err as Error).message);
    }
    try {
      session.on('pause', () => {
        this.pause().catch(() => {});
      });
    } catch (err) {
      YLogger.warn(TAG + ': avSession on pause failed: ' + (err as Error).message);
    }
    try {
      session.on('stop', () => {
        this.pause().catch(() => {});
      });
    } catch (err) {
      YLogger.warn(TAG + ': avSession on stop failed: ' + (err as Error).message);
    }
    try {
      session.on('seek', (time: number) => {
        this.seek(time).catch(() => {});
      });
    } catch (err) {
      YLogger.warn(TAG + ': avSession on seek failed: ' + (err as Error).message);
    }
    try {
      session.on('setSpeed', (speed: number) => {
        this.setSpeed(speed).catch(() => {});
      });
    } catch (err) {
      YLogger.warn(TAG + ': avSession on setSpeed failed: ' + (err as Error).message);
    }
    try {
      session.on('playNext', () => {
        this.cb?.onNext?.();
      });
    } catch (err) {
      YLogger.warn(TAG + ': avSession on playNext failed: ' + (err as Error).message);
    }
    try {
      session.on('playPrevious', () => {
        this.cb?.onPrev?.();
      });
    } catch (err) {
      YLogger.warn(TAG + ': avSession on playPrevious failed: ' + (err as Error).message);
    }
  }

  // 从播控中心点回应用（不设置时点击只回到桌面/无响应）
  private async setLaunchAbility(ctx: common.UIAbilityContext,
    session: AVSessionManager.AVSession): Promise<void> {
    try {
      const info: wantAgent.WantAgentInfo = {
        wants: [{ bundleName: ctx.abilityInfo.bundleName, abilityName: 'EntryAbility' }],
        actionType: wantAgent.OperationType.START_ABILITY,
        requestCode: 0,
        actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
      };
      const agent = await wantAgent.getWantAgent(info);
      await session.setLaunchAbility(agent);
    } catch (err) {
      YLogger.warn(TAG + ': setLaunchAbility failed: ' + (err as Error).message);
    }
  }

  private playbackState(): AVSessionManager.PlaybackState {
    switch (this.state) {
      case 'playing':
        return AVSessionManager.PlaybackState.PLAYBACK_STATE_PLAY;
      case 'paused':
        return AVSessionManager.PlaybackState.PLAYBACK_STATE_PAUSE;
      case 'completed':
        return AVSessionManager.PlaybackState.PLAYBACK_STATE_COMPLETED;
      case 'stopped':
      case 'released':
        return AVSessionManager.PlaybackState.PLAYBACK_STATE_STOP;
      case 'prepared':
        return AVSessionManager.PlaybackState.PLAYBACK_STATE_PREPARE;
      default:
        return AVSessionManager.PlaybackState.PLAYBACK_STATE_INITIAL;
    }
  }

  private async syncSession(): Promise<void> {
    if (this.session === undefined) {
      return;
    }
    try {
      const ps: AVSessionManager.AVPlaybackState = {
        state: this.playbackState(),
        speed: this.speed,
        position: { elapsedTime: this.time, updateTime: Date.now() }
      };
      if (this.duration > 0) {
        ps.duration = this.duration;
      }
      await this.session.setAVPlaybackState(ps);
    } catch (err) {
      // 播控中心不可用不影响本地播放
    }
  }
}
