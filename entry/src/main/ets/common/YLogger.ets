import { hilog } from '@kit.PerformanceAnalysisKit';

export class YLogger {
  private static readonly DOMAIN: number = 0x0001;
  private static readonly TAG: string = 'YVideo';

  static info(msg: string): void {
    hilog.info(YLogger.DOMAIN, YLogger.TAG, '%{public}s', msg);
  }

  static warn(msg: string): void {
    hilog.warn(YLogger.DOMAIN, YLogger.TAG, '%{public}s', msg);
  }

  static error(msg: string): void {
    hilog.error(YLogger.DOMAIN, YLogger.TAG, '%{public}s', msg);
  }
}
