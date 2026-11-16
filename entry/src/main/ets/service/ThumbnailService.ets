import { media } from '@kit.MediaKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { SuppressWarnings, SuppressWarningsType } from '@kit.BasicServicesKit';
import { YLogger } from '../common/YLogger';

const TAG: string = 'ThumbnailService';

// 统一按 16:10 解码，列表和宫格共用同一份缓存；显示端用 Contain 填满 16:10 封面框。
export const THUMB_WIDTH: number = 240;
export const THUMB_HEIGHT: number = 150;

interface ThumbEntry {
  pm: image.PixelMap;
  bytes: number;
  // 正在被显示的引用数：>0 的条目不允许被 LRU 淘汰（N-P1-3）
  refs: number;
}

interface DiskFile {
  path: string;
  mtime: number;
  size: number;
}

// 视频封面：系统 AVImageGenerator 抽帧 + 内存 LRU + 沙箱落盘缓存。
// P0-6：并发闸门（同时最多 3 个解码器）+ 上限（180 张 / 32MB）；
// N-P1-3：组件通过 cached/load 取得引用，aboutToDisappear 归还，只淘汰 refs=0 的条目；
// N-P2-11：磁盘缓存带清扫上限（600 张 / 256MB）并提供手动清理入口；文件名用 64 位哈希降低碰撞。
// 声明设备 phone/tablet/2in1 均支持 media 能力；抽帧失败已有 try/catch + 缓存兜底降级，
// 该 SYSCAP 静态检查按「全设备最小能力集」判定，在此显式声明已确认。
@SuppressWarnings({ rules: [SuppressWarningsType.SYSCAP] })
export class ThumbnailService {
  private static readonly MAX_ACTIVE: number = 3;
  private static readonly MAX_ENTRIES: number = 180;
  private static readonly MAX_BYTES: number = 32 * 1024 * 1024;
  private static readonly MAX_FAILED: number = 800;
  private static readonly MAX_DISK_FILES: number = 600;
  private static readonly MAX_DISK_BYTES: number = 256 * 1024 * 1024;
  private static readonly DISK_SWEEP_EVERY: number = 32;
  private static cache: Map<string, ThumbEntry> = new Map();
  private static failed: Set<string> = new Set();
  private static active: number = 0;
  private static waiters: Array<() => void> = [];
  private static writesSinceSweep: number = 0;
  private static sweeping: boolean = false;

  // 缓存 key：v3 失效旧版（v2 的磁盘文件名/抽帧参数已变化）
  static keyOf(uri: string, width: number, height: number, mtime: number = 0): string {
    return 'v3|' + uri + '|' + mtime + '|' + width + 'x' + height;
  }

  // 取缓存并持有引用：调用方必须在组件销毁/不再显示时 release()/releaseKey()（N-P1-3）
  static cached(uri: string, mtime: number = 0, width: number = THUMB_WIDTH,
    height: number = THUMB_HEIGHT): image.PixelMap | undefined {
    const key: string = ThumbnailService.keyOf(uri, width, height, mtime);
    const hit: ThumbEntry | undefined = ThumbnailService.cache.get(key);
    if (hit === undefined) {
      return undefined;
    }
    ThumbnailService.touch(key, hit);
    hit.refs++;
    return hit.pm;
  }

  // 加载并持有引用：返回的 PixelMap 在调用方调用 release() 前不会被淘汰。
  static async load(uri: string, width: number, height: number, mtime: number = 0): Promise<image.PixelMap | null> {
    const key: string = ThumbnailService.keyOf(uri, width, height, mtime);
    const hit: ThumbEntry | undefined = ThumbnailService.cache.get(key);
    if (hit !== undefined) {
      ThumbnailService.touch(key, hit);
      hit.refs++;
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
        ThumbnailService.touch(key, again);
        again.refs++;
        return again.pm;
      }
      const diskPm: image.PixelMap | null = await ThumbnailService.readDisk(uri, mtime, width, height);
      if (diskPm !== null) {
        return ThumbnailService.put(key, diskPm);
      }
      const pm: image.PixelMap | null = await ThumbnailService.fetch(uri, width, height);
      if (pm === null) {
        ThumbnailService.markFailed(key);
        return null;
      }
      const kept: image.PixelMap = ThumbnailService.put(key, pm);
      // 落盘不阻塞首帧显示
      ThumbnailService.writeDisk(uri, mtime, width, height, kept).catch((err: Error) => {
        YLogger.warn(TAG + ': write disk cache failed ' + (err as Error).message);
      });
      return kept;
    } finally {
      ThumbnailService.releaseSlot();
    }
  }

  // 归还 cached/load 持有的引用；引用归零后允许 LRU 淘汰
  static release(uri: string, width: number = THUMB_WIDTH, height: number = THUMB_HEIGHT, mtime: number = 0): void {
    ThumbnailService.releaseKey(ThumbnailService.keyOf(uri, width, height, mtime));
  }

  static releaseKey(key: string): void {
    const entry: ThumbEntry | undefined = ThumbnailService.cache.get(key);
    if (entry === undefined) {
      return;
    }
    entry.refs = Math.max(0, entry.refs - 1);
    if (entry.refs === 0) {
      ThumbnailService.evict();
    }
  }

  private static touch(key: string, entry: ThumbEntry): void {
    ThumbnailService.cache.delete(key);
    ThumbnailService.cache.set(key, entry);
  }

  private static async fetch(uri: string, width: number, height: number): Promise<image.PixelMap | null> {
    let file: fs.File | undefined = undefined;
    let gen: media.AVImageGenerator | undefined = undefined;
    try {
      file = await fs.open(uri, fs.OpenMode.READ_ONLY);
      // 先取片长，抽帧点按 min(1s, 片长/2) 自适应：<1s 的视频不再必然先失败一次（N-P2-13）。
      const frameMs: number = await ThumbnailService.frameTime(file.fd);
      gen = await media.createAVImageGenerator();
      gen.fdSrc = { fd: file.fd };
      // 首帧经常是黑场：优先取 1s 内最近的同步帧，失败再退回首帧。
      // 只给宽度、不给高度：让系统按原视频比例缩放，避免竖屏封面被拉成 16:10。
      const params: media.PixelMapParams = { width: width };
      try {
        return await gen.fetchFrameByTime(frameMs, media.AVImageQueryOptions.AV_IMAGE_QUERY_CLOSEST_SYNC, params);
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

  // 读取媒体片长（毫秒）；失败返回默认 1000ms。元数据提取器与图像生成器顺序使用同一 fd。
  private static async frameTime(fd: number): Promise<number> {
    let extractor: media.AVMetadataExtractor | undefined = undefined;
    try {
      extractor = await media.createAVMetadataExtractor();
      extractor.fdSrc = { fd: fd };
      const meta: media.AVMetadata = await extractor.fetchMetadata();
      const raw: string = meta.duration ?? '';
      const duration: number = Number.parseInt(raw);
      if (!Number.isNaN(duration) && duration > 0) {
        return Math.max(1, Math.min(1000, Math.floor(duration / 2)));
      }
    } catch (err) {
      // 部分容器不支持元数据提取：保持默认 1s
    } finally {
      if (extractor !== undefined) {
        try {
          await extractor.release();
        } catch (err) {
          // 忽略
        }
      }
    }
    return 1000;
  }

  // ---------------- 内存 LRU ----------------

  // 返回调用方持有的 PixelMap；若 key 已存在则复用并释放新解码对象。
  private static put(key: string, pm: image.PixelMap): image.PixelMap {
    const existing: ThumbEntry | undefined = ThumbnailService.cache.get(key);
    if (existing !== undefined) {
      ThumbnailService.touch(key, existing);
      existing.refs++;
      ThumbnailService.safeRelease(pm);
      return existing.pm;
    }
    let bytes: number = 0;
    try {
      const info: image.ImageInfo = pm.getImageInfoSync();
      bytes = info.size.width * info.size.height * 4;
    } catch (err) {
      bytes = 0;
    }
    ThumbnailService.cache.set(key, { pm: pm, bytes: bytes, refs: 1 });
    ThumbnailService.evict();
    return pm;
  }

  private static safeRelease(pm: image.PixelMap): void {
    try {
      pm.release();
    } catch (err) {
      // 已被释放
    }
  }

  private static evict(): void {
    let total: number = 0;
    for (const entry of ThumbnailService.cache.values()) {
      total += entry.bytes;
    }
    while (ThumbnailService.cache.size > ThumbnailService.MAX_ENTRIES ||
      (total > ThumbnailService.MAX_BYTES && ThumbnailService.cache.size > 0)) {
      // 只淘汰没有显示引用的最旧条目（N-P1-3）
      let oldestKey: string | undefined = undefined;
      for (const k of ThumbnailService.cache.keys()) {
        const e: ThumbEntry | undefined = ThumbnailService.cache.get(k);
        if (e !== undefined && e.refs <= 0) {
          oldestKey = k;
          break;
        }
      }
      if (oldestKey === undefined) {
        return;
      }
      const oldest: ThumbEntry | undefined = ThumbnailService.cache.get(oldestKey);
      ThumbnailService.cache.delete(oldestKey);
      if (oldest !== undefined) {
        total -= oldest.bytes;
        ThumbnailService.safeRelease(oldest.pm);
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
    // releaseSlot() 在移交槽位时不会减 active，这里直接接管
  }

  private static releaseSlot(): void {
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
    return dir + '/' + ThumbnailService.hash(ThumbnailService.keyOf(uri, width, height, mtime)) + '.jpg';
  }

  // 64 位（双 32 位混合）哈希 + 原串长度：比单 djb2 32 位碰撞概率低得多（N-P2-11）
  private static hash(s: string): string {
    let h1: number = 0x811c9dc5;
    let h2: number = 0x01000193;
    for (let i = 0; i < s.length; i++) {
      const c: number = s.charCodeAt(i);
      h1 = Math.imul(h1 ^ c, 16777619);
      h2 = Math.imul(h2 + c, 2246822519);
    }
    return ThumbnailService.hex8(h1) + ThumbnailService.hex8(h2) + '_' + s.length.toString(16);
  }

  private static hex8(v: number): string {
    const u: string = (v >>> 0).toString(16);
    return '00000000'.substring(u.length) + u;
  }

  // 手动清理入口（设置页）：删除所有缩略图文件，返回删除数量
  static async clearDiskCache(): Promise<number> {
    const dir: string = ThumbnailService.dir();
    if (dir.length === 0) {
      return 0;
    }
    let removed: number = 0;
    try {
      const names: string[] = await fs.listFile(dir) as string[];
      for (const name of names) {
        if (!name.endsWith('.jpg')) {
          continue;
        }
        try {
          await fs.unlink(dir + '/' + name);
          removed++;
        } catch (err) {
          // 单个文件删除失败不影响其它
        }
      }
    } catch (err) {
      YLogger.warn(TAG + ': clear disk cache failed ' + (err as Error).message);
    }
    return removed;
  }

  // 写入若干张后检查一次上限：超过则按 mtime 从旧到新删除（N-P2-11）
  private static maybeSweepDisk(): void {
    ThumbnailService.writesSinceSweep++;
    if (ThumbnailService.writesSinceSweep < ThumbnailService.DISK_SWEEP_EVERY) {
      return;
    }
    ThumbnailService.writesSinceSweep = 0;
    ThumbnailService.sweepDisk().catch(() => {});
  }

  private static async sweepDisk(): Promise<void> {
    if (ThumbnailService.sweeping) {
      return;
    }
    const dir: string = ThumbnailService.dir();
    if (dir.length === 0) {
      return;
    }
    ThumbnailService.sweeping = true;
    try {
      const names: string[] = await fs.listFile(dir) as string[];
      const files: DiskFile[] = [];
      let total: number = 0;
      for (const name of names) {
        if (!name.endsWith('.jpg')) {
          continue;
        }
        const path: string = dir + '/' + name;
        try {
          const st = await fs.stat(path);
          files.push({ path: path, mtime: st.mtime, size: st.size });
          total += st.size;
        } catch (err) {
          // 已删除
        }
      }
      if (files.length <= ThumbnailService.MAX_DISK_FILES && total <= ThumbnailService.MAX_DISK_BYTES) {
        return;
      }
      files.sort((a: DiskFile, b: DiskFile) => a.mtime - b.mtime);
      let count: number = files.length;
      for (const f of files) {
        if (count <= ThumbnailService.MAX_DISK_FILES && total <= ThumbnailService.MAX_DISK_BYTES) {
          break;
        }
        try {
          await fs.unlink(f.path);
          count--;
          total -= f.size;
        } catch (err) {
          // 单个失败忽略
        }
      }
      YLogger.info(TAG + ': disk cache trimmed to ' + count + ' files');
    } catch (err) {
      YLogger.warn(TAG + ': disk sweep failed ' + (err as Error).message);
    } finally {
      ThumbnailService.sweeping = false;
    }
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
        ThumbnailService.maybeSweepDisk();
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
