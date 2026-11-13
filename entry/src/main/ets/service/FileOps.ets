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
  failedUris: string[];
}

// 文件 / 文件夹的真实删除（多选 → 删除）。
// 约束：只删除用户明确选中的条目；删除后清理外部索引 / 收藏 / 进度 / 最近并重扫。
// 「不改原片」指的是不转码、不重封装、不改文件名，用户主动删除不在该约束内。
export class FileOps {
  // 受保护路径：应用工作目录本身，或它的任意上级（例如误导入的 Download 根目录）
  static isProtected(uri: string): boolean {
    const work: string = AppStorage.get<string>('workDirUri') ?? '';
    if (work.length === 0) {
      return false;
    }
    return uri === work || work.startsWith(uri + '/');
  }

  static async deleteItems(items: MediaItem[]): Promise<DeleteResult> {
    let ok: number = 0;
    let fail: number = 0;
    let blocked: number = 0;
    const removed: string[] = [];
    const failedUris: string[] = [];
    for (const it of items) {
      if (FileOps.isProtected(it.uri)) {
        blocked++;
        YLogger.warn(TAG + ': refuse to delete protected path ' + it.uri);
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
    if (removed.length > 0) {
      LibraryVM.forgetUris(removed);
      await LibraryVM.rescan();
    }
    YLogger.info(TAG + ': delete ok=' + ok + ' fail=' + fail + ' blocked=' + blocked);
    return { ok: ok, fail: fail, blocked: blocked, failedUris: failedUris };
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