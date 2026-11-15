import { media } from '@kit.MediaKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { SuppressWarnings, SuppressWarningsType } from '@kit.BasicServicesKit';
import { YLogger } from '../common/YLogger';

const TAG: string = 'ThumbnailService';

// 统一按 16:10 解码，列表和宫格共用同一份缓存；显示端用 Cover 填满 16:10 封面框。
export const THUMB_WIDTH: number = 240;
export const THUMB_HEIGHT: number = 150;

interface ThumbEntry {
  pm: image.PixelMap;
  bytes: number;
}

// 视频封面：系统 AVImageGenerator 抽帧 + 内存 LRU + 沙箱落盘缓存。
// P0-6：并发闸门（同时最多 3 个解码器）+ 上限（180 张 / 32MB，淘汰时 release）+ 失败按 URI+mtime 记忆；
// 二次进入直接读盘，不再重复解码。
// 声明设备 phone/tablet/2in1 均支持 media 能力；抽帧失败已有 try/catch + 缓存兜底降级，
// 该 SYSCAP 静态检查按「全设备最小能力集」判定，在此显式声明已确认。
@SuppressWarnings({ rules: [SuppressWarningsType.SYSCAP] })
export class ThumbnailService {
  private static readonly MAX_ACTIVE: number = 3;
  private static readonly MAX_ENTRIES: number = 180;
  private static readonly MAX_BYTES: number = 32 * 1024 * 1024;
  private static readonly MAX_FAILED: number = 800;
  private static cache: Map<string, ThumbEntry> = new Map();
  private static failed: Set<string> = new Set();
  private static active: number = 0;
  private static waiters: Array<() => void> = [];

  static cached(uri: string, mtime: number = 0, width: number = THUMB_WIDTH,
    height: number = THUMB_HEIGHT): image.PixelMap | undefined {
    const key: string = ThumbnailService.memKey(uri, mtime, width, height);
    const hit: ThumbEntry | undefined = ThumbnailService.cache.get(key);
    if (hit === undefined) {
      return undefined;
    }
    // LRU：命中后移到队尾
    ThumbnailService.cache.delete(key);
    ThumbnailService.cache.set(key, hit);
    return hit.pm;
  }

  static async load(uri: string, width: number, height: number, mtime: number = 0): Promise<image.PixelMap | null> {
    const key: string = ThumbnailService.memKey(uri, mtime, width, height);
    const hit: ThumbEntry | undefined = ThumbnailService.cache.get(key);
    if (hit !== undefined) {
      ThumbnailService.cache.delete(key);
      ThumbnailService.cache.set(key, hit);
      return hit.pm;
    }
    if (ThumbnailService.failed.has(key)) {
      return null;
    }
    await ThumbnailService.acquire();
    try {
      // 排队期间可能已被别的组件加载好
      const again: ThumbEntry | undefined = ThumbnailService.cache.get(key);
      if (again !== undefined) {
        return again.pm;
      }
      const diskPm: image.PixelMap | null = await ThumbnailService.readDisk(uri, mtime, width, height);
      if (diskPm !== null) {
        ThumbnailService.put(key, diskPm);
        return diskPm;
      }
      const pm: image.PixelMap | null = await ThumbnailService.fetch(uri, width, height);
      if (pm === null) {
        ThumbnailService.markFailed(key);
        return null;
      }
      ThumbnailService.put(key, pm);
      // 落盘不阻塞首帧显示
      ThumbnailService.writeDisk(uri, mtime, width, height, pm).catch((err: Error) => {
        YLogger.warn(TAG + ': write disk cache failed ' + (err as Error).message);
      });
      return pm;
    } finally {
      ThumbnailService.release();
    }
  }

  private static async fetch(uri: string, width: number, height: number): Promise<image.PixelMap | null> {
    let file: fs.File | undefined = undefined;
    let gen: media.AVImageGenerator | undefined = undefined;
    try {
      file = await fs.open(uri, fs.OpenMode.READ_ONLY);
      gen = await media.createAVImageGenerator();
      gen.fdSrc = { fd: file.fd };
      // 首帧经常是黑场：优先取 1s 处最近的同步帧，失败再退回首帧。
      // 只给宽度、不给高度：让系统按原视频比例缩放，避免竖屏封面被拉成 16:10。
      const params: media.PixelMapParams = { width: width };
      try {
        return await gen.fetchFrameByTime(1000, media.AVImageQueryOptions.AV_IMAGE_QUERY_CLOSEST_SYNC, params);
      } catch (err) {
        return await gen.fetchFrameByTime(0, media.AVImageQueryOptions.AV_IMAGE_QUERY_CLOSEST_SYNC, params);
      }
    } catch (err) {
      YLogger.warn(TAG + ': fetch failed <file> ' + (err as Error).message);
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

  // ---------------- 内存 LRU ----------------

  private static memKey(uri: string, mtime: number, width: number, height: number): string {
    // v2：旧缓存是按固定宽高拉伸的，升级后必须失效重取，否则竖屏封面仍然是变形的
    return 'v2|' + uri + '|' + mtime + '|' + width + 'x' + height;
  }

  private static put(key: string, pm: image.PixelMap): void {
    let bytes: number = 0;
    try {
      const info: image.ImageInfo = pm.getImageInfoSync();
      bytes = info.size.width * info.size.height * 4;
    } catch (err) {
      bytes = 0;
    }
    ThumbnailService.cache.set(key, { pm: pm, bytes: bytes });
    ThumbnailService.evict();
  }

  private static evict(): void {
    let total: number = 0;
    for (const entry of ThumbnailService.cache.values()) {
      total += entry.bytes;
    }
    while (ThumbnailService.cache.size > ThumbnailService.MAX_ENTRIES ||
      (total > ThumbnailService.MAX_BYTES && ThumbnailService.cache.size > 1)) {
      const oldestKey: string | undefined = ThumbnailService.cache.keys().next().value;
      if (oldestKey === undefined) {
        return;
      }
      const oldest: ThumbEntry | undefined = ThumbnailService.cache.get(oldestKey);
      ThumbnailService.cache.delete(oldestKey);
      if (oldest !== undefined) {
        total -= oldest.bytes;
        try {
          oldest.pm.release();
        } catch (err) {
          // 已被释放
        }
      }
    }
  }

  private static markFailed(key: string): void {
    if (ThumbnailService.failed.size > ThumbnailService.MAX_FAILED) {
      ThumbnailService.failed.clear();
    }
    ThumbnailService.failed.add(key);
  }

  // ---------------- 并发闸门 ----------------

  private static async acquire(): Promise<void> {
    if (ThumbnailService.active < ThumbnailService.MAX_ACTIVE) {
      ThumbnailService.active++;
      return;
    }
    await new Promise<void>((resolve: () => void) => {
      ThumbnailService.waiters.push(resolve);
    });
    // release() 在移交槽位时不会减 active，这里直接接管
  }

  private static release(): void {
    const next: (() => void) | undefined = ThumbnailService.waiters.shift();
    if (next !== undefined) {
      next();
      return;
    }
    ThumbnailService.active = Math.max(0, ThumbnailService.active - 1);
  }

  // ---------------- 落盘缓存 ----------------

  private static dir(): string {
    const base: string = AppStorage.get<string>('cacheDir') ?? '';
    if (base.length === 0) {
      return '';
    }
    const dir: string = base + '/thumbs';
    try {
      if (!fs.accessSync(dir)) {
        fs.mkdirSync(dir);
      }
    } catch (err) {
      // 已存在
    }
    return dir;
  }

  private static fileOf(uri: string, mtime: number, width: number, height: number): string {
    const dir: string = ThumbnailService.dir();
    if (dir.length === 0) {
      return '';
    }
    return dir + '/' + ThumbnailService.hash('v2|' + uri + '|' + mtime + '|' + width + 'x' + height) + '.jpg';
  }

  private static hash(s: string): string {
    let h: number = 5381;
    for (let i = 0; i < s.length; i++) {
      h = ((h << 5) + h + s.charCodeAt(i)) | 0;
    }
    return (h >>> 0).toString(16) + '_' + s.length.toString(16);
  }

  private static async readDisk(uri: string, mtime: number, width: number,
    height: number): Promise<image.PixelMap | null> {
    const path: string = ThumbnailService.fileOf(uri, mtime, width, height);
    if (path.length === 0) {
      return null;
    }
    let file: fs.File | undefined = undefined;
    let source: image.ImageSource | undefined = undefined;
    try {
      file = await fs.open(path, fs.OpenMode.READ_ONLY);
      source = image.createImageSource(file.fd);
      // 按缓存图原始尺寸解码：desiredSize 会强制拉伸到指定宽高，竖屏封面会变形。
      return await source.createPixelMap();
    } catch (err) {
      return null;
    } finally {
      if (source !== undefined) {
        try {
          await source.release();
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

  private static async writeDisk(uri: string, mtime: number, width: number, height: number,
    pm: image.PixelMap): Promise<void> {
    const path: string = ThumbnailService.fileOf(uri, mtime, width, height);
    if (path.length === 0) {
      return;
    }
    let packer: image.ImagePacker | undefined = undefined;
    let file: fs.File | undefined = undefined;
    try {
      packer = image.createImagePacker();
      const opts: image.PackingOption = { format: 'image/jpeg', quality: 78 };
      let packed: ArrayBuffer | undefined = undefined;
      try {
        packed = await packer.packToData(pm, opts);
      } catch (err) {
        YLogger.warn(TAG + ': packToData failed ' + (err as Error).message);
      }
      if (packed === undefined) {
        return;
      }
      try {
        file = await fs.open(path, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
      } catch (err) {
        YLogger.warn(TAG + ': open thumb cache failed ' + (err as Error).message);
      }
      if (file === undefined) {
        return;
      }
      try {
        await fs.write(file.fd, packed);
      } catch (err) {
        YLogger.warn(TAG + ': write thumb cache failed ' + (err as Error).message);
      }
    } catch (err) {
      YLogger.warn(TAG + ': create image packer failed ' + (err as Error).message);
    } finally {
      if (packer !== undefined) {
        try {
          await packer.release();
        } catch (err) {
          YLogger.warn(TAG + ': packer release failed ' + (err as Error).message);
        }
      }
      if (file !== undefined) {
        try {
          fs.closeSync(file);
        } catch (err) {
          YLogger.warn(TAG + ': close thumb cache failed ' + (err as Error).message);
        }
      }
    }
  }

}
