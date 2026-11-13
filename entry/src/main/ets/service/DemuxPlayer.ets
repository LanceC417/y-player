import { YLogger } from '../common/YLogger';

const TAG: string = 'DemuxPlayer';

export interface DemuxResult {
  supported: boolean;
  message: string;
}

// v1 播放格式口径（P0-5）：mp4 / m4v / mkv / ts / flv 走系统 AVPlayer；
// MOV / AVI 依赖独立仓库的自研 Native demuxer，v1 未内置 —— 明确报因 + 提供系统播放器兜底，
// 绝不静默黑屏。README / 设置页 / 商店描述已同步改为「MOV/AVI 后续版本支持」。
export class DemuxPlayer {
  static check(ext: string): DemuxResult {
    YLogger.info(TAG + ': check ext=' + ext);
    if (ext === 'mov' || ext === 'avi') {
      const name: string = ext.toUpperCase();
      return {
        supported: false,
        message: name + ' 需要 Native 解码内核，v1 暂未内置（v1 支持 MP4 / M4V / MKV / TS / FLV）。' +
          '片源未被修改，文件仍完整保留在原位置；可点下方「用系统播放器打开」观看。'
      };
    }
    return { supported: true, message: '' };
  }
}
