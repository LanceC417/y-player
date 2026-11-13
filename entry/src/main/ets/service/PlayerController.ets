import { media } from '@kit.MediaKit';
import { avSession as AVSessionManager } from '@kit.AVSessionKit';
import { common } from '@kit.AbilityKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { YLogger } from '../common/YLogger';
import { SPEEDS } from '../common/Constants';

const TAG: string = 'PlayerController';

export interface PlayerCallbacks {
  onState?: (state: string) => void;
  onTime?: (ms: number) => void;
  onDuration?: (ms: number) => void;
  onComplete?: () => void;
  onError?: (msg: string) => void;
}

// 系统清单内格式（mp4/m4v/mkv/ts/flv）走 AVPlayer；MOV/AVI 见 DemuxPlayer。
// 长按 2x 覆盖任意档位、松手恢复；锁定后保持（docs/功能方案 §3.3）。
export class PlayerController {
  private avPlayer?: media.AVPlayer;
  private session?: AVSessionManager.AVSession;
  private file?: fs.File;
  private currentUri: string = '';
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
  cb?: PlayerCallbacks;

  async load(uri: string, surfaceId: string, resumeMs: number): Promise<void> {
    await this.release();
    this.currentUri = uri;
    this.file = await fs.open(uri, fs.OpenMode.READ_ONLY);
    this.surfaceId = surfaceId;
    const player: media.AVPlayer = await media.createAVPlayer();
    this.avPlayer = player;
    YLogger.info(TAG + ': load surfaceId=' + surfaceId.length + ' chars');
    player.fdSrc = { fd: this.file.fd };
    player.on('stateChange', async (st: string) => {
      this.state = st;
      this.cb?.onState?.(st);
      if (st === 'initialized') {
        // initialized 之后、prepare 之前绑定 surface（此时才允许设置，且不会被丢弃）
        if (this.surfaceId.length > 0) {
          try {
            player.surfaceId = this.surfaceId;
            YLogger.info(TAG + ': surface bound at initialized');
          } catch (err) {
            YLogger.error(TAG + ': bind surface at initialized failed: ' + (err as Error).message);
          }
        }
        await player.prepare();
      } else if (st === 'prepared') {
        this.duration = player.duration;
        this.cb?.onDuration?.(player.duration);
        // videoScaleType 只能在 prepared 之后设置（initialized 阶段会报 unsupported）
        try {
          player.videoScaleType = media.VideoScaleType.VIDEO_SCALE_TYPE_SCALED_ASPECT;
        } catch (err) {
          YLogger.warn(TAG + ': videoScaleType failed: ' + (err as Error).message);
        }
        try {
          this.videoWidth = player.width;
          this.videoHeight = player.height;
        } catch (err) {
          // 部分版本不提供尺寸
        }
        YLogger.info(TAG + ': prepared duration=' + player.duration +
          ' size=' + this.videoWidth + 'x' + this.videoHeight);
        if (resumeMs > 0 && resumeMs < player.duration) {
          await player.seek(resumeMs);
        }
        await player.play();
        await this.syncSession();
      } else if (st === 'completed') {
        this.cb?.onComplete?.();
      }
    });
    player.on('timeUpdate', (t: number) => {
      this.time = t;
      this.cb?.onTime?.(t);
    });
    player.on('durationUpdate', (d: number) => {
      this.duration = d;
      this.cb?.onDuration?.(d);
    });
    player.on('error', (err: BusinessError) => {
      YLogger.error(`${TAG} error: ${err.message}`);
      this.cb?.onError?.(err.message);
    });
  }

  // XComponent 的 surface 在真机上可能被重建（页面切换/窗口变化），拿到新 id 时重新绑定，
  // 否则会出现「有声音、画面黑屏」（播放器还绑在旧 surface 上）。
  updateSurface(surfaceId: string): void {
    if (surfaceId.length === 0) {
      return;
    }
    this.surfaceId = surfaceId;
    // 注意：播放器未绑定过 surface 时不能「切换」，因此这里只在播放中且旧 surface 存在时才重绑；
    // 首次绑定统一走 initialized 分支。
    if (this.avPlayer && this.state !== 'idle' && this.state !== 'released') {
      try {
        this.avPlayer.surfaceId = surfaceId;
      } catch (err) {
        YLogger.warn(TAG + ': surface re-bind failed: ' + (err as Error).message);
      }
    }
  }

  async play(): Promise<void> {
    if (this.avPlayer) {
      await this.avPlayer.play();
    }
  }

  async pause(): Promise<void> {
    if (this.avPlayer) {
      await this.avPlayer.pause();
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
    if (this.avPlayer && this.duration > 0) {
      const target: number = Math.max(0, Math.min(ms, this.duration - 100));
      await this.avPlayer.seek(target);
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

  async setSpeed(speed: number): Promise<void> {
    this.speed = speed;
    if (!this.avPlayer) {
      return;
    }
    try {
      await this.avPlayer.setSpeed(PlayerController.mapSpeed(speed));
    } catch (err) {
      YLogger.warn(`setSpeed failed: ${(err as Error).message}`);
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

  async release(): Promise<void> {
    try {
      if (this.avPlayer) {
        await this.avPlayer.release();
        this.avPlayer = undefined;
      }
      if (this.file) {
        fs.closeSync(this.file);
        this.file = undefined;
      }
      await this.session?.destroy();
      this.session = undefined;
      this.state = 'idle';
    } catch (err) {
      YLogger.warn(`release failed: ${(err as Error).message}`);
    }
  }

  // 播控中心 / 长按 2x 同步（AVSession，API 26 setSupportedPlaySpeeds）[未验证]。
  async initSession(ctx: common.UIAbilityContext, title: string): Promise<void> {
    try {
      this.session = await AVSessionManager.createAVSession(ctx, 'yvideo-session', 'video');
      const meta: AVSessionManager.AVMetadata = {
        assetId: this.currentUri,
        title: title
      };
      await this.session.setAVMetadata(meta);
      await this.session.setSupportedPlaySpeeds(SPEEDS);
      await this.session.activate();
    } catch (err) {
      YLogger.warn(`avSession init failed: ${(err as Error).message}`);
    }
  }

  private async syncSession(): Promise<void> {
    try {
      if (this.session) {
        const ps: AVSessionManager.AVPlaybackState = { state: AVSessionManager.PlaybackState.PLAYBACK_STATE_PLAY };
        await this.session.setAVPlaybackState(ps);
      }
    } catch (err) {
      YLogger.warn(`session sync failed: ${(err as Error).message}`);
    }
  }
}