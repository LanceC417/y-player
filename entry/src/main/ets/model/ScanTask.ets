import { fileIo as fs } from '@kit.CoreFileKit';
import { fileUri } from '@kit.CoreFileKit';
import { MediaItem, MediaKind } from './MediaItem';
import { extOf, isVideoFile } from '../common/Constants';

type WalkFn = (dirUri: string, parentUri: string, out: MediaItem[], depth: number) => Promise<void>;

// 扫描结果：条目 + 超过深度上限被跳过的目录数（P2-14：taskpool 路径也要能提示）
export interface ScanResult {
  items: MediaItem[];
  truncated: number;
}

// 后台扫描（taskpool worker）：把递归文件 IO 从 UI 线程移走（P1-5）。
// 约束：并发函数只能使用「导入变量 / 局部变量」，因此辅助函数全部写成函数内局部变量。
@Concurrent
export async function scanDirTask(dirUri: string): Promise<ScanResult> {
  const toPath = (uri: string): string => {
    try {
      return new fileUri.FileUri(uri).path;
    } catch (err) {
      return uri;
    }
  };

  const listNames = async (dir: string, recursion: boolean): Promise<string[]> => {
    try {
      return await fs.listFile(dir, { recursion: recursion });
    } catch (err) {
      const p: string = toPath(dir);
      if (p === dir) {
        throw err as Error;
      }
      return await fs.listFile(p, { recursion: recursion });
    }
  };

  const isDirectory = async (uri: string): Promise<boolean> => {
    try {
      const st = await fs.stat(uri);
      return st.isDirectory();
    } catch (err) {
      try {
        const st = await fs.stat(toPath(uri));
        return st.isDirectory();
      } catch (err2) {
        return false;
      }
    }
  };

  const fillStat = async (item: MediaItem): Promise<void> => {
    try {
      const st = await fs.stat(item.uri);
      item.size = st.size;
      item.modifiedTime = st.mtime * 1000;
      return;
    } catch (err) {
      // fallthrough
    }
    try {
      const st = await fs.stat(toPath(item.uri));
      item.size = st.size;
      item.modifiedTime = st.mtime * 1000;
    } catch (err) {
      // 保持 0
    }
  };

  // 用数组计数器而不是裸变量：@Concurrent 函数内跨闭包修改标量容易触发 ArkTS 限制
  const counters: number[] = [0];
  const walk: WalkFn = async (dir: string, parentUri: string, out: MediaItem[], depth: number): Promise<void> => {
    if (depth > 8) {
      counters[0]++;
      return;
    }
    let names: string[] = [];
    try {
      names = await listNames(dir, false);
    } catch (err) {
      return;
    }
    for (const name of names) {
      const lower: string = name.toLowerCase();
      if (lower.endsWith('.placeholder') || name.startsWith('.')) {
        continue;
      }
      const uri: string = dir + '/' + encodeURIComponent(name);
      if (await isDirectory(uri)) {
        try {
          await listNames(uri, false);
        } catch (err) {
          continue;
        }
        const folder: MediaItem = {
          uri: uri,
          name: name,
          kind: MediaKind.Folder,
          parentUri: parentUri,
          size: 0,
          modifiedTime: 0,
          importedTime: Date.now(),
          ext: ''
        };
        await fillStat(folder);
        out.push(folder);
        await walk(uri, uri, out, depth + 1);
        continue;
      }
      if (isVideoFile(name)) {
        const item: MediaItem = {
          uri: uri,
          name: name,
          kind: MediaKind.Video,
          parentUri: parentUri,
          size: 0,
          modifiedTime: 0,
          importedTime: Date.now(),
          ext: extOf(name)
        };
        await fillStat(item);
        out.push(item);
      }
    }
  };

  const out: MediaItem[] = [];
  await walk(dirUri, dirUri, out, 0);
  return { items: out, truncated: counters[0] };
}
