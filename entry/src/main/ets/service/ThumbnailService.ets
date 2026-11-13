import { media } from '@kit.MediaKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { YLogger } from '../common/YLogger';

const TAG: string = 'ThumbnailService';

interface ThumbEntry {
  pm: image.PixelMap;
  bytes: number;
}

// 视频封面：系统 AVImageGenerator 抽帧 + 内存 LRU + 沙箱落盘缓存。
// P0-6：并发闸门（同时最多 3 个解码器）+ 上限（180 张 / 32MB，淘汰时 release）+ 失败按 URI+mtime 记忆；
// 二次进入直接读盘，不再重复解码。
export class ThumbnailService {
  private static readonly MAX_ACTIVE: number = 3;
  private static readonly MAX_ENTRIES: number = 180;
  private static readonly MAX_BYTES: number = 32 * 1024 * 1024;
  private static readonly MAX_FAILED: number = 800;
  private static cache: Map<string, ThumbEntry> = new Map();
  private static failed: Set<string> = new Set();
  private static active: number = 0;
  private static waiters: Array<() => void> = [];

  static cached(uri: string, mtime: number = 0): image.PixelMap | undefined {
    const key: string = ThumbnailService.memKey(uri, mtime);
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
    const key: string = ThumbnailService.memKey(uri, mtime);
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
      ThumbnailService.writeDisk(uri, mtime, pm).catch((err: Error) => {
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
      // 首帧经常是黑场：优先取 1s 处最近的同步帧，失败再退回首帧
      try {
        return await gen.fetchFrameByTime(
          1000, media.AVImageQueryOptions.AV_IMAGE_QUERY_CLOSEST_SYNC, { width: width, height: height });
      } catch (err) {
        return await gen.fetchFrameByTime(
          0, media.AVImageQueryOptions.AV_IMAGE_QUERY_CLOSEST_SYNC, { width: width, height: height });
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

  private static memKey(uri: string, mtime: number): string {
    return uri + '|' + mtime;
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

  private static fileOf(uri: string, mtime: number, width: number): string {
    const dir: string = ThumbnailService.dir();
    if (dir.length === 0) {
      return '';
    }
    return dir + '/' + ThumbnailService.hash(uri + '|' + mtime + '|' + width) + '.jpg';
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
    const path: string = ThumbnailService.fileOf(uri, mtime, width);
    if (path.length === 0) {
      return null;
    }
    let file: fs.File | undefined = undefined;
    let source: image.ImageSource | undefined = undefined;
    try {
      file = await fs.open(path, fs.OpenMode.READ_ONLY);
      source = image.createImageSource(file.fd);
      const opts: image.DecodingOptions = { desiredSize: { width: width, height: height } };
      return await source.createPixelMap(opts);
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

  private static async writeDisk(uri: string, mtime: number, pm: image.PixelMap): Promise<void> {
    const info: image.ImageInfo = pm.getImageInfoSync();
    const path: string = ThumbnailService.fileOf(uri, mtime, info.size.width);
    if (path.length === 0) {
      return;
    }
    let packer: image.ImagePacker | undefined = undefined;
    let file: fs.File | undefined = undefined;
    try {
      packer = image.createImagePacker();
      const opts: image.PackingOption = { format: 'image/jpeg', quality: 78 };
      const buf: ArrayBuffer = await packer.packing(pm, opts);
      file = await fs.open(path, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
      await fs.write(file.fd, buf);
    } finally {
      if (packer !== undefined) {
        try {
          await packer.release();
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

  // 目录被删除 / 重新导入时清空对应内存项（避免 mtime 变化后一直用旧图）
  static releaseAll(): void {
    for (const entry of ThumbnailService.cache.values()) {
      try {
        entry.pm.release();
      } catch (err) {
        // 忽略
      }
    }
    ThumbnailService.cache.clear();
    ThumbnailService.failed.clear();
  }
}
