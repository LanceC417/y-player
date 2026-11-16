import { fileIo as fs } from '@kit.CoreFileKit';
import { MediaItem, MediaKind } from '../model/MediaItem';
import { MediaScanner } from '../model/MediaScanner';
import { LibraryVM } from '../viewmodel/LibraryVM';
import { YLogger } from '../common/YLogger';

const TAG: string = 'FileOps';

export interface DeleteResult {
  ok: number;
  fail: number;
  blocked: number;
  // 外部导入条目：只移出索引、未真正删除磁盘文件（P1-16）
  soft: number;
  failedUris: string[];
}

// 文件 / 文件夹的删除（多选 → 删除）。
// 约束：只处理用户明确选中的条目。
//  · 工作目录内的条目：真实删除（磁盘文件），随后清理收藏/进度/最近并重扫；
//  · 外部导入（importFolders 及其子项、externals）：只做「移出索引 + 撤销持久授权」，
//    保留收藏/进度/最近（重导入或设置页恢复后可继续），真删磁盘必须显式 allowDiskDelete=true（P1-16 / N-P1-4）。
export class FileOps {
  // 受保护路径：应用工作目录本身，或它的任意上级（例如误导入的 Download 根目录）
  static isProtected(uri: string): boolean {
    const work: string = AppStorage.get<string>('workDirUri') ?? '';
    if (work.length === 0) {
      return false;
    }
    return uri === work || work.startsWith(uri + '/');
  }

  // URI 是否属于外部导入（导入文件夹本身 / 其子项 / 外部单文件）
  static isExternalUri(uri: string): boolean {
    const folders: string[] = AppStorage.get<string[]>('importFolders') ?? [];
    for (const f of folders) {
      if (uri === f || uri.startsWith(f + '/')) {
        return true;
      }
    }
    const externals: string[] = AppStorage.get<string[]>('externals') ?? [];
    return externals.includes(uri);
  }

  static async deleteItems(items: MediaItem[], allowDiskDelete: boolean = false): Promise<DeleteResult> {
    let ok: number = 0;
    let fail: number = 0;
    let blocked: number = 0;
    let soft: number = 0;
    const removed: string[] = [];
    const softUris: string[] = [];
    const failedUris: string[] = [];
    for (const it of items) {
      if (FileOps.isProtected(it.uri)) {
        blocked++;
        YLogger.warn(TAG + ': refuse to delete protected path ' + MediaScanner.safeUri(it.uri));
        continue;
      }
      if (!allowDiskDelete && FileOps.isExternalUri(it.uri)) {
        // 外部导入：默认只移出索引，不碰磁盘原文件
        soft++;
        softUris.push(it.uri);
        continue;
      }
      const done: boolean = await FileOps.removeOne(it);
      if (done) {
        ok++;
        removed.push(it.uri);
      } else {
        fail++;
        failedUris.push(it.uri);
      }
    }
    if (softUris.length > 0) {
      // 软删除：只隐藏 + 撤销授权，不动收藏/进度/最近（N-P1-4）
      LibraryVM.hideUris(softUris);
      for (const uri of softUris) {
        await MediaScanner.releasePermission(uri);
      }
    }
    if (removed.length > 0) {
      LibraryVM.forgetUris(removed);
    }
    // 只要尝试过删除（成功 / 部分成功 / 失败）就回扫：removeDir 可能已删掉部分子文件（P1-15）
    if (removed.length > 0 || softUris.length > 0 || failedUris.length > 0) {
      // 删除后强制完整重扫：并发中的旧扫描结果可能还包含刚删掉的条目
      await LibraryVM.rescan(true);
    }
    YLogger.info(TAG + ': delete ok=' + ok + ' fail=' + fail + ' blocked=' + blocked + ' soft=' + soft);
    return { ok: ok, fail: fail, blocked: blocked, soft: soft, failedUris: failedUris };
  }

  private static async removeOne(item: MediaItem): Promise<boolean> {
    if (item.kind === MediaKind.Folder) {
      return await FileOps.removeDir(item.uri);
    }
    return await FileOps.unlinkAny(item.uri);
  }

  // 先按 URI 删，失败再按真实路径删（与 MediaScanner 的入参兼容策略一致）。
  private static async unlinkAny(uri: string): Promise<boolean> {
    try {
      await fs.unlink(uri);
      return true;
    } catch (err) {
      YLogger.warn(TAG + ': unlink(uri) failed: ' + (err as Error).message);
    }
    try {
      await fs.unlink(MediaScanner.toPath(uri));
      return true;
    } catch (err) {
      YLogger.warn(TAG + ': unlink(path) failed: ' + (err as Error).message);
      return false;
    }
  }

  private static async rmdirAny(uri: string): Promise<boolean> {
    try {
      await fs.rmdir(uri);
      return true;
    } catch (err) {
      // fallthrough
    }
    try {
      await fs.rmdir(MediaScanner.toPath(uri));
      return true;
    } catch (err) {
      YLogger.warn(TAG + ': rmdir failed: ' + (err as Error).message);
      return false;
    }
  }

  // 递归删除目录内容：按路径深度从深到浅处理，保证父目录最后被删。
  private static async removeDir(dirUri: string): Promise<boolean> {
    let names: string[] = [];
    try {
      names = await MediaScanner.listNames(dirUri, true);
    } catch (err) {
      YLogger.warn(TAG + ': list before delete failed: ' + (err as Error).message);
      return false;
    }
    names.sort((a: string, b: string) => b.split('/').length - a.split('/').length);
    let ok: boolean = true;
    for (const rel of names) {
      const childUri: string = MediaScanner.joinUri(dirUri, rel);
      const deleted: boolean = await FileOps.unlinkAny(childUri);
      if (!deleted) {
        // 可能是子目录：尝试 rmdir（空目录才能删；更深层已在前面处理）
        const dirDeleted: boolean = await FileOps.rmdirAny(childUri);
        if (!dirDeleted) {
          ok = false;
        }
      }
    }
    const rootDeleted: boolean = await FileOps.rmdirAny(dirUri);
    return ok && rootDeleted;
  }
}
