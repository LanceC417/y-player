import { fileShare, picker, fileUri } from '@kit.CoreFileKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { MediaItem, MediaKind } from './MediaItem';
import { extOf, isVideoFile, VIDEO_EXT } from '../common/Constants';
import { YLogger } from '../common/YLogger';

const TAG: string = 'MediaScanner';

// D1：默认工作目录 = Download/YPlayer，递归读取文件树。
// DOWNLOAD 模式零点击、全设备可用、返回 URI 已具备持久化权限（docs/03-方案-设备适配-v1.md §1）。
//
// 轮次 7 修复：fs.listFile 的 path 参数官方定义为「应用沙箱路径」，
// 直接传 file://docs/... 用户文件 URI 会抛 13900002（No such file or directory）——
// 这就是之前片库永远为空的原因。现在统一「URI 优先，失败则用 fileUri.FileUri(uri).path 兜底」。
export class MediaScanner {
  // 首次调用会零点击创建 Download/<bundleName>/ 并返回其目录 URI。
  // 目录解析：DOWNLOAD 模式零点击、免权限，返回的 URI 已具备持久化权限。
  static async resolveWorkDir(): Promise<string> {
    const docPicker = new picker.DocumentViewPicker();
    const opts = new picker.DocumentSaveOptions();
    opts.pickerMode = picker.DocumentPickerMode.DOWNLOAD;
    opts.newFileNames = ['y-video.placeholder'];
    const uris: Array<string> = await docPicker.save(opts);
    if (uris.length === 0) {
      throw new Error('DOWNLOAD 模式未返回 URI');
    }
    const fileUriStr: string = uris[0];
    const idx: number = fileUriStr.lastIndexOf('/');
    let dir: string = fileUriStr.substring(0, idx);
    // 产品约定：默认工作目录 = Download/YPlayer。
    // 部分机型/模拟器的 DOWNLOAD 模式直接返回 Download 根目录，这里补一层 YPlayer 子目录；
    // 若系统已经返回应用专属目录，则原样使用。
    if (MediaScanner.baseName(dir) === 'Download') {
      dir = dir + '/YPlayer';
    }
    await MediaScanner.ensureDir(dir);
    YLogger.info(TAG + ': workDir resolved -> ' + dir);
    return dir;
  }

  // 确保目录存在（已存在时 mkdir 抛 EEXIST，直接吞掉）。
  static async ensureDir(dirUri: string): Promise<void> {
    try {
      await fs.mkdir(dirUri);
      return;
    } catch (err) {
      // 已存在或 URI 形式不支持，尝试沙箱路径
    }
    try {
      await fs.mkdir(MediaScanner.toPath(dirUri));
    } catch (err) {
      // 已存在
    }
  }

  static joinUri(dirUri: string, relName: string): string {
    const segs: string[] = relName.split('/').filter((s: string) => s.length > 0);
    let out: string = dirUri;
    for (const s of segs) {
      out = out + '/' + encodeURIComponent(s);
    }
    return out;
  }

  static parentOf(uri: string): string {
    const idx: number = uri.lastIndexOf('/');
    return idx > 0 ? uri.substring(0, idx) : uri;
  }

  static baseName(uri: string): string {
    return decodeURIComponent(uri.substring(uri.lastIndexOf('/') + 1));
  }

  // 用户文件 URI ↔ 沙箱路径互转（fs 的部分接口只接受沙箱路径）。
  static toPath(uri: string): string {
    try {
      return new fileUri.FileUri(uri).path;
    } catch (err) {
      return uri;
    }
  }

  // 列目录：先按 URI，失败再按真实路径（不同版本 / 不同目录挂载点支持的入参形式不同）。
  static async listNames(dirUri: string, recursion: boolean): Promise<string[]> {
    try {
      return await fs.listFile(dirUri, { recursion: recursion });
    } catch (err) {
      const p: string = MediaScanner.toPath(dirUri);
      if (p === dirUri) {
        throw err as Error;
      }
      YLogger.warn(TAG + ': listFile(uri) failed, retry with path ' + p + ': ' + (err as Error).message);
      return await fs.listFile(p, { recursion: recursion });
    }
  }

  // 目录/文件是否仍可访问（重装应用后 URI 授权可能失效）。
  static async checkAccess(uri: string): Promise<boolean> {
    // 目录：能列出内容即视为可访问；文件：能 stat 即可。
    // 注意不能只用 stat(uri)：部分设备对目录的 file:// URI stat 会失败。
    const candidates: string[] = [uri];
    try {
      candidates.push(MediaScanner.toPath(uri));
    } catch (err) {
      // ignore
    }
    for (const p of candidates) {
      try {
        const list: string[] = await fs.listFile(p);
        return list !== undefined;
      } catch (err) {
        // 不是目录或不可读，继续尝试 stat
      }
      try {
        await fs.stat(p);
        return true;
      } catch (err) {
        // 继续
      }
    }
    return false;
  }

  // 是否为目录（用于导入时区分文件 / 文件夹）。
  static async isDirectory(uri: string): Promise<boolean> {
    try {
      const st = await fs.stat(uri);
      return st.isDirectory();
    } catch (err) {
      try {
        const st = await fs.stat(MediaScanner.toPath(uri));
        return st.isDirectory();
      } catch (err2) {
        return false;
      }
    }
  }

  // 读取大小 / 修改时间，失败保持 0（不阻塞列表）。
  static async fillStat(item: MediaItem): Promise<void> {
    try {
      const st = await fs.stat(item.uri);
      item.size = st.size;
      // Stat.mtime 单位是「秒」，列表按毫秒格式化，必须 ×1000（否则显示 1970/01/22）
      item.modifiedTime = st.mtime * 1000;
      return;
    } catch (err) {
      // fallthrough
    }
    try {
      const st = await fs.stat(MediaScanner.toPath(item.uri));
      item.size = st.size;
      item.modifiedTime = st.mtime * 1000;
    } catch (err) {
      YLogger.warn(TAG + ': stat failed for ' + item.name + ': ' + (err as Error).message);
    }
  }

  // 递归扫描目录 URI，返回扁平媒体项列表（含文件夹与视频）。
  // 用「逐层 listFile + stat 判定目录」而不是 listFile(recursion)，这样空文件夹也会出现，
  // 且每一层的 parentUri 天然正确，首页按 parentUri 组装目录树不会断链。
  static async scan(dirUri: string): Promise<MediaItem[]> {
    const result: MediaItem[] = [];
    await MediaScanner.walk(dirUri, dirUri, result, 0);
    YLogger.info(TAG + ': scanned ' + result.length + ' items under ' + dirUri);
    return result;
  }

  private static async walk(dirUri: string, parentUri: string, out: MediaItem[], depth: number): Promise<void> {
    if (depth > 8) {
      return;
    }
    let names: string[] = [];
    try {
      names = await MediaScanner.listNames(dirUri, false);
    } catch (err) {
      YLogger.warn(TAG + ': list failed under ' + dirUri + ': ' + (err as Error).message);
      return;
    }
    for (const name of names) {
      const lower: string = name.toLowerCase();
      if (lower.endsWith('.placeholder')) {
        continue;
      }
      // 跳过隐藏文件 / macOS 的 ._ 资源副本（用户会误以为「多了一个副本」）
      if (name.startsWith('.')) {
        continue;
      }
      const uri: string = MediaScanner.joinUri(dirUri, name);
      const isDir: boolean = await MediaScanner.isDirectory(uri);
      if (isDir) {
        // 目录不可读（授权失效 / 链接失效）就不要留一个「空目录」条目
        try {
          await MediaScanner.listNames(uri, false);
        } catch (err) {
          YLogger.warn(TAG + ': skip unreadable dir ' + uri);
          continue;
        }
        out.push(MediaScanner.folderItem(uri, name, parentUri));
        await MediaScanner.walk(uri, uri, out, depth + 1);
        continue;
      }
      if (isVideoFile(name)) {
        const item: MediaItem = MediaScanner.videoItem(uri, name, parentUri);
        await MediaScanner.fillStat(item);
        out.push(item);
      }
    }
  }

  static videoItem(uri: string, name: string, parentUri: string): MediaItem {
    return {
      uri: uri,
      name: name,
      kind: MediaKind.Video,
      parentUri: parentUri,
      size: 0,
      modifiedTime: 0,
      importedTime: Date.now(),
      ext: extOf(name)
    };
  }

  static folderItem(uri: string, name: string, parentUri: string): MediaItem {
    return {
      uri: uri,
      name: name,
      kind: MediaKind.Folder,
      parentUri: parentUri,
      size: 0,
      modifiedTime: 0,
      importedTime: Date.now(),
      ext: ''
    };
  }

  // 外部导入的单个 URI（文件选择器 / 分享）→ 视频项。
  static itemFromUri(uri: string): MediaItem | null {
    const name: string = MediaScanner.baseName(uri);
    if (!isVideoFile(name)) {
      return null;
    }
    return MediaScanner.videoItem(uri, name, MediaScanner.parentOf(uri));
  }

  // 对外部 URI 持久化授权（D1：原位播放 / 删除）。
  static async persist(uri: string): Promise<boolean> {
    try {
      const policy: fileShare.PolicyInfo = { uri: uri, operationMode: 0b11 };
      await fileShare.persistPermission([policy]);
      return true;
    } catch (err) {
      YLogger.warn(TAG + ': persist failed: ' + (err as Error).message);
      return false;
    }
  }

  static extSupportedForAVPlayer(ext: string): boolean {
    return VIDEO_EXT.includes(ext) && ext !== 'mov' && ext !== 'avi';
  }
}