import { YLogger } from '../common/YLogger';

const TAG: string = 'DemuxPlayer';

export interface DemuxResult {
  supported: boolean;
  message: string;
}

// MOV/AVI 走自研 demuxer（容器层）+ OH_VideoDecoder Surface 硬解 + XComponent 渲染。
// Native 内核独立仓库（Apache-2.0/MIT），本仓通过 Node-API / Native XComponent 对接。
// 硬保证口径：容器一定解析 + 系统硬解支持的编码一定可播；绝不静默失败 —— 未接入 Native 前
// 必须给用户明确原因，而不是黑屏。
export class DemuxPlayer {
  // 真机接入 Native 后替换此实现；当前返回明确的「内核未接入」。
  static check(ext: string): DemuxResult {
    YLogger.info(`${TAG}: check ext=${ext}`);
    if (ext === 'mov' || ext === 'avi') {
      return {
        supported: false,
        message: `${ext.toUpperCase()} 需要自研解码内核（Native demuxer + 硬解），当前版本未内置。片源未被修改，文件仍完整保留在原位置。`
      };
    }
    return { supported: true, message: '' };
  }

  // TODO(Native)：load(uri, surfaceId) → 容器解析 → OH_VideoDecoder 创建 Surface 解码 →
  // 音频 OH_AudioDecoder → AudioRenderer；自研时钟 / A-V 同步 / seek / 倍速。
  static nativeLibName(): string {
    return 'libyvideo_demux.so';
  }
}
