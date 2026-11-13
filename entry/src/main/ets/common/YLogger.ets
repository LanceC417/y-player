import { hilog } from '@kit.PerformanceAnalysisKit';

export class YLogger {
  private static readonly DOMAIN: number = 0x0001;
  private static readonly TAG: string = 'YVideo';
  private static readonly URI_RE: RegExp = new RegExp('file://[^\\s,;]+', 'g');

  // 日志脱敏：hilog 可能被采集，不输出用户完整文件路径（P2-7）
  private static sanitize(msg: string): string {
    try {
      return msg.replace(YLogger.URI_RE, '<file>');
    } catch (err) {
      return msg;
    }
  }

  static info(msg: string): void {
    hilog.info(YLogger.DOMAIN, YLogger.TAG, '%{public}s', YLogger.sanitize(msg));
  }

  static warn(msg: string): void {
    hilog.warn(YLogger.DOMAIN, YLogger.TAG, '%{public}s', YLogger.sanitize(msg));
  }

  static error(msg: string): void {
    hilog.error(YLogger.DOMAIN, YLogger.TAG, '%{public}s', YLogger.sanitize(msg));
  }
}
