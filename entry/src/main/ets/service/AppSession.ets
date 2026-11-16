import { Want } from '@kit.AbilityKit';
import { Prefs } from './Prefs';
import { ImportManager } from './ImportManager';
import { YLogger } from '../common/YLogger';
import { PRIVACY_VERSION } from '../common/Legal';

const TAG: string = 'AppSession';
const MAX_PENDING_WANTS: number = 16;

// 冷启动 / 热启动的统一入口：
//  · Tabs 在隐私同意前不挂载，因此分享 want 也不能在同意前处理（P0-7）；
//  · Prefs 初始化 / hydrate / 隐私状态读取是异步的，分享导入与首页扫描必须等 ready（P1-12）；
//  · 连续分享用数组队列，三条以上也不丢中间一条（N-P2-12）。
export class AppSession {
  // EntryAbility 在 onCreate 里赋值；页面在扫描/导入前 await 它
  static ready: Promise<void> = Promise.resolve();
  private static pendingWants: Want[] = [];
  private static draining: boolean = false;

  // 冷启动/未同意时先缓存 want：同意隐私 / 初始化完成后再处理
  static queueWant(want: Want): void {
    if (AppSession.pendingWants.length >= MAX_PENDING_WANTS) {
      AppSession.pendingWants.shift();
      YLogger.warn(TAG + ': pending want queue full, drop oldest');
    }
    AppSession.pendingWants.push(want);
  }

  // 隐私弹层点「同意并继续」后调用；同时会补偿处理同意前排队的分享/接续
  static async onPrivacyAccepted(): Promise<void> {
    await AppSession.drain();
  }

  static async handleWant(want?: Want): Promise<void> {
    if (want === undefined) {
      await AppSession.drain();
      return;
    }
    if (!(AppStorage.get<boolean>('privacyAccepted') ?? false)) {
      // 还没同意隐私：只缓存，不读文件、不建目录（P0-7）
      AppSession.queueWant(want);
      return;
    }
    AppSession.queueWant(want);
    await AppSession.drain();
  }

  // 串行消费队列：同一时刻只处理一个 want，处理期间新来的 want 排队（N-P2-12）
  private static async drain(): Promise<void> {
    if (AppSession.draining) {
      return;
    }
    AppSession.draining = true;
    try {
      while (AppSession.pendingWants.length > 0) {
        const next: Want | undefined = AppSession.pendingWants.shift();
        if (next !== undefined) {
          await AppSession.process(next);
        }
      }
    } finally {
      AppSession.draining = false;
    }
  }

  private static async process(want: Want): Promise<void> {
    try {
      // 1) 应用接续：参数由发送端 EntryAbility.onContinue 写入
      const continueUri: string = AppSession.strParam(want, 'continueUri');
      if (continueUri.length > 0) {
        const pos: number = AppSession.numParam(want, 'continuePos');
        AppStorage.setOrCreate('continueRequest', JSON.stringify({ uri: continueUri, pos: pos }));
        AppStorage.setOrCreate('continueTick', (AppStorage.get<number>('continueTick') ?? 0) + 1);
        YLogger.info(TAG + ': continue request accepted');
        return;
      }
      // 2) 系统分享 / 打开方式
      const n: number = await ImportManager.fromShare(want);
      if (n > 0) {
        const sessionOnly: number = ImportManager.lastSessionOnly;
        const msg: string = sessionOnly > 0
          ? '已导入 ' + n + ' 个视频；其中 ' + sessionOnly + ' 项未获得长期授权，重启后需重新导入'
          : '已导入 ' + n + ' 个视频';
        // service 层无 UIContext：用事件桥把 toast 交给页面层，避免已废弃的全局 promptAction
        AppStorage.setOrCreate('appToastMsg', msg);
        AppStorage.setOrCreate('appToastTick', (AppStorage.get<number>('appToastTick') ?? 0) + 1);
      }
    } catch (err) {
      YLogger.warn(TAG + ': handle want failed ' + (err as Error).message);
    }
  }

  private static strParam(want: Want, key: string): string {
    const v: Object | undefined = want.parameters?.[key];
    return typeof v === 'string' ? v : '';
  }

  private static numParam(want: Want, key: string): number {
    const v: Object | undefined = want.parameters?.[key];
    return typeof v === 'number' ? v : 0;
  }

  // 启动时校验隐私政策版本：政策更新后必须重新征得同意（P2-6）
  static async readPrivacyAccepted(): Promise<boolean> {
    const accepted: boolean = await Prefs.getBool('privacyAccepted', false);
    if (!accepted) {
      return false;
    }
    const version: string = await Prefs.getString('privacyVersion', '');
    if (version !== PRIVACY_VERSION) {
      YLogger.info(TAG + ': privacy version changed, require consent again');
      return false;
    }
    return true;
  }
}
