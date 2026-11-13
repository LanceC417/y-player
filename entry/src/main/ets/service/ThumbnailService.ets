import { media } from '@kit.MediaKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { YLogger } from '../common/YLogger';

const TAG: string = 'ThumbnailService';

// 视频封面：用系统 AVImageGenerator 抽首帧，内存缓存；失败记录一次不再重试。
// 不落盘（避免占用空间），页面重新进入时最多重抽一次。
export class ThumbnailService {
  private static cache: Map<string, image.PixelMap> = new Map();
  private static failed: Set<string> = new Set();

  static cached(uri: string): image.PixelMap | undefined {
    return ThumbnailService.cache.get(uri);
  }

  static async load(uri: string, width: number, height: number): Promise<image.PixelMap | null> {
    const hit: image.PixelMap | undefined = ThumbnailService.cache.get(uri);
    if (hit !== undefined) {
      return hit;
    }
    if (ThumbnailService.failed.has(uri)) {
      return null;
    }
    let file: fs.File | undefined = undefined;
    let gen: media.AVImageGenerator | undefined = undefined;
    try {
      file = await fs.open(uri, fs.OpenMode.READ_ONLY);
      gen = await media.createAVImageGenerator();
      gen.fdSrc = { fd: file.fd };
      const pm: image.PixelMap = await gen.fetchFrameByTime(
        0, media.AVImageQueryOptions.AV_IMAGE_QUERY_CLOSEST_SYNC, { width: width, height: height });
      ThumbnailService.cache.set(uri, pm);
      return pm;
    } catch (err) {
      ThumbnailService.failed.add(uri);
      YLogger.warn(TAG + ': fetch failed ' + uri + ' ' + (err as Error).message);
      return null;
    } finally {
      if (gen !== undefined) {
        try {
          await gen.release();
        } catch (err) {
          // 忽略
        }
      }
      if (file !== undefined) {
        try {
          fs.closeSync(file);
        } catch (err) {
          // 忽略
        }
      }
    }
  }
}
