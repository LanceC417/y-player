import { fileShare, picker, fileUri } from '@kit.CoreFileKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { taskpool } from '@kit.ArkTS';
import { MediaItem, MediaKind, MediaOrigin } from './MediaItem';
import { scanDirTask, ScanResult } from './ScanTask';
import { extOf, isVideoFile } from '../common/Constants';
import { YLogger } from '../common/YLogger';

const TAG: string = 'MediaScanner';

// D1：默认工作目录 = Download/YPlayer，递归读取文件树。
// DOWNLOAD 模式零点击、全设备可用、返回 URI 已具备持久化权限（docs/03-方案-设备适配-v1.md §1）。
//
// fs.listFile 的 path 参数官方定义为「应用沙箱路径」，直接传 file://docs/... 用户文件 URI 会抛
// 13900002（No such file or directory）。因此统一「URI 优先，失败则用 fileUri.FileUri(uri).path 兜底」。
export class MediaScanner {
  // 超过深度上限被静默丢弃的目录数（P2-14：扫描结束后给用户一次提示）
  static lastTruncated: number = 0;

  // 首次调用会零点击创建 Download/<bundleName>/ 并返回其目录 URI。
  // 注意：不同设备/版本的 DOWNLOAD 模式返回形态不同（可能是目录，也可能是文件 URI），
  // 因此这里以「pick 结果是否目录」分支，且最终必须能列出目录内容才算解析成功。
  static async resolveWorkDir(): Promise<string> {
    const docPicker = new picker.DocumentViewPicker();
    const opts = new picker.DocumentSaveOptions();
    opts.pickerMode = picker.DocumentPickerMode.DOWNLOAD;
    opts.newFileNames = ['y-video.placeholder'];
    const uris: Array<string> = await docPicker.save(opts);
    if (uris.length === 0) {
      throw new Error('DOWNLOAD 模式未返回 URI');
    }
    const saved: string = uris[0];
    const saveIsDir: boolean = await MediaScanner.isDirectory(saved);
    const downloadRoot: string = MediaScanner.parentOf(saved);
    const bundleName: string = AppStorage.get<string>('bundleName') ?? '';

    // 产品约定优先 Download/YPlayer：即使系统返回的是应用专属目录，也先尝试在 Download 下建 YPlayer
    const candidates: string[] = [];
    if (downloadRoot.length > 0 && MediaScanner.baseName(downloadRoot) === 'Download') {
      candidates.push(downloadRoot + '/YPlayer');
    }
    if (saveIsDir) {
      if (MediaScanner.baseName(saved) === 'Download') {
        // 返回 Download 根目录：产品约定优先 Download/YPlayer，其次 Download/<bundleName>
        candidates.push(saved + '/YPlayer');
        if (bundleName.length > 0) {
          candidates.push(saved + '/' + bundleName);
        }
      } else {
        candidates.push(saved);
      }
    } else {
      const idx: number = saved.lastIndexOf('/');
      const parent: string = idx > 0 ? saved.substring(0, idx) : saved;
      // 产品约定：默认工作目录 = Download/YPlayer（仅当 pick 返回的是 Download 下的文件时）
      if (MediaScanner.baseName(parent) === 'Download') {
        candidates.push(parent + '/YPlayer');
        if (bundleName.length > 0) {
          candidates.push(parent + '/' + bundleName);
        }
      } else {
        candidates.push(parent);
      }
    }
    if (bundleName.length > 0 && downloadRoot.length > 0) {
      candidates.push(downloadRoot + '/' + bundleName);
    }

    // 去重（Download 分支可能与末尾 bundleName 回退重复）
    const unique: string[] = [];
    for (const c of candidates) {
      if (!unique.includes(c)) {
        unique.push(c);
      }
    }
    let dir: string = '';
    for (const candidate of unique) {
      await MediaScanner.ensureDir(candidate);
      if (await MediaScanner.canList(candidate)) {
        dir = candidate;
        break;
      }
      YLogger.warn(TAG + ': candidate not listable: ' + MediaScanner.safeUri(candidate));
    }
    if (dir.length === 0) {
      throw new Error('无法创建或访问默认片库目录');
    }
    // 数据安全：Download/YPlayer 刚创建时是空的，而旧版本可能把片源放在 Download/<bundleName>。
    // 这种「新目录为空、旧目录有内容」的情况继续用旧目录，避免升级后片库突然变空。
    if (MediaScanner.baseName(dir) === 'YPlayer' && !(await MediaScanner.hasEntries(dir))) {
      const legacy: string = downloadRoot + '/' + bundleName;
      if (bundleName.length > 0 && legacy !== dir && (await MediaScanner.hasEntries(legacy))) {
        dir = legacy;
        YLogger.info(TAG + ': YPlayer empty, keep legacy dir with data');
      }
    }
    // 占位文件只用于拿到目录授权，创建后立刻删掉，不在用户 Download 里留痕迹（P2-13）
    if (!saveIsDir) {
      await MediaScanner.removePlaceholder(saved);
    }
    YLogger.info(TAG + ': workDir resolved -> ' + MediaScanner.safeUri(dir));
    return dir;
  }

  private static async canList(dirUri: string): Promise<boolean> {
    try {
      await MediaScanner.listNames(dirUri, false);
      return true;
    } catch (err) {
      return false;
    }
  }

  private static async hasEntries(dirUri: string): Promise<boolean> {
    try {
      const names: string[] = await MediaScanner.listNames(dirUri, false);
      return names.length > 0;
    } catch (err) {
      return false;
    }
  }

  private static async removePlaceholder(uri: string): Promise<void> {
    try {
      await fs.unlink(uri);
      return;
    } catch (err) {
      // fallthrough
    }
    try {
      await fs.unlink(MediaScanner.toPath(uri));
    } catch (err) {
      // 已经被系统删除或没有权限：忽略
    }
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
    try {
      return decodeURIComponent(uri.substring(uri.lastIndexOf('/') + 1));
    } catch (err) {
      return uri.substring(uri.lastIndexOf('/') + 1);
    }
  }

  // 日志用 URI：只保留文件名，避免 hilog 采集到用户完整路径（P2-7）
  static safeUri(uri: string): string {
    const name: string = MediaScanner.baseName(uri);
    return name.length > 0 ? '<file>/' + name : '<file>';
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
      YLogger.warn(TAG + ': listFile(uri) failed, retry with path ' + MediaScanner.safeUri(p) + ': ' + (err as Error).message);
      try {
        return await fs.listFile(p, { recursion: recursion });
      } catch (retryErr) {
        YLogger.warn(TAG + ': listFile(path) failed ' + (retryErr as Error).message);
        throw retryErr as Error;
      }
    }
  }

  // 目录/文件是否仍可访问（重装应用后 URI 授权可能失效）。
  // 目录复用与扫描完全相同的 listNames（带 options + URI/path 回退）：
  // 之前用裸 fs.listFile 判断，会出现「scan 刚读成功、checkAccess 却判失败」的误报。
  static async checkAccess(uri: string): Promise<boolean> {
    try {
      const names: string[] = await MediaScanner.listNames(uri, false);
      return names !== undefined;
    } catch (err) {
      // 不是目录，或目录不可读；继续按文件 stat
    }
    const candidates: string[] = [uri];
    try {
      const path: string = MediaScanner.toPath(uri);
      if (path !== uri) {
        candidates.push(path);
      }
    } catch (err) {
      // ignore
    }
    for (const p of candidates) {
      try {
        const st = await fs.stat(p);
        if (!st.isDirectory()) {
          return true;
        }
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
  static async scan(dirUri: string, origin: MediaOrigin = MediaOrigin.Work): Promise<MediaItem[]> {
    MediaScanner.lastTruncated = 0;
    let result: MediaItem[] = [];
    try {
      // 递归文件 IO 放 taskpool：大目录扫描不再占 UI 线程（P1-5）
      // 深度超限计数一并返回，taskpool 路径不再丢失统计（P2-14）
      const scanned: ScanResult = await taskpool.execute(scanDirTask, dirUri) as ScanResult;
      result = scanned.items;
      MediaScanner.lastTruncated = scanned.truncated;
      for (const it of result) {
        it.origin = origin;
      }
    } catch (err) {
      // 部分设备/系统版本不支持 taskpool 文件访问：回退到主线程逐层扫描，功能不降级
      YLogger.warn(TAG + ': taskpool scan failed, fallback: ' + (err as Error).message);
      result = [];
      await MediaScanner.walk(dirUri, dirUri, result, 0, origin);
    }
    YLogger.info(TAG + ': scanned ' + result.length + ' items under ' + MediaScanner.safeUri(dirUri));
    return result;
  }

  private static async walk(dirUri: string, parentUri: string, out: MediaItem[], depth: number,
    origin: MediaOrigin): Promise<void> {
    if (depth > 8) {
      MediaScanner.lastTruncated++;
      return;
    }
    let names: string[] = [];
    try {
      names = await MediaScanner.listNames(dirUri, false);
    } catch (err) {
      YLogger.warn(TAG + ': list failed under ' + MediaScanner.safeUri(dirUri) + ': ' + (err as Error).message);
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
          YLogger.warn(TAG + ': skip unreadable dir ' + MediaScanner.safeUri(uri));
          continue;
        }
        const folder: MediaItem = MediaScanner.folderItem(uri, name, parentUri, origin);
        // 文件夹也补 stat：列表副标题不再为空（P1-6）
        await MediaScanner.fillStat(folder);
        out.push(folder);
        await MediaScanner.walk(uri, uri, out, depth + 1, origin);
        continue;
      }
      if (isVideoFile(name)) {
        const item: MediaItem = MediaScanner.videoItem(uri, name, parentUri, origin);
        await MediaScanner.fillStat(item);
        out.push(item);
      }
    }
  }

  static videoItem(uri: string, name: string, parentUri: string,
    origin: MediaOrigin = MediaOrigin.Work): MediaItem {
    return {
      uri: uri,
      name: name,
      kind: MediaKind.Video,
      parentUri: parentUri,
      size: 0,
      modifiedTime: 0,
      importedTime: Date.now(),
      ext: extOf(name),
      origin: origin
    };
  }

  static folderItem(uri: string, name: string, parentUri: string,
    origin: MediaOrigin = MediaOrigin.Work): MediaItem {
    return {
      uri: uri,
      name: name,
      kind: MediaKind.Folder,
      parentUri: parentUri,
      size: 0,
      modifiedTime: 0,
      importedTime: Date.now(),
      ext: '',
      origin: origin
    };
  }

  // 外部导入的单个 URI（文件选择器 / 分享）→ 视频项。
  static itemFromUri(uri: string): MediaItem | null {
    const name: string = MediaScanner.baseName(uri);
    if (!isVideoFile(name)) {
      return null;
    }
    return MediaScanner.videoItem(uri, name, MediaScanner.parentOf(uri), MediaOrigin.External);
  }

  // 能力判断：persist/activate 的 syscap 是 FolderAuthorization；
  // 部分设备/版本只上报 UserFileService，两者任一可用就继续尝试，避免误跳过。
  private static canGrant(): boolean {
    return canIUse('SystemCapability.FileManagement.AppFileService.FolderAuthorization') ||
      canIUse('SystemCapability.FileManagement.UserFileService');
  }

  // 对外部 URI 持久化授权（D1：原位播放 / 删除）。
  // 需要 ohos.permission.FILE_ACCESS_PERSIST（module.json5 已声明）；失败时由调用方告知用户。
  static async persist(uri: string): Promise<boolean> {
    if (!MediaScanner.canGrant()) {
      YLogger.warn(TAG + ': persistent permission unavailable, skip persist');
      return false;
    }
    // 目录授权通常只有读权限：先申请读写，失败再退只读（只读授权也必须持久化，否则重启即失效）
    const modes: number[] = [0b11, 0b01];
    for (const mode of modes) {
      try {
        const policy: fileShare.PolicyInfo = { uri: uri, operationMode: mode };
        await fileShare.persistPermission([policy]);
        return true;
      } catch (err) {
        YLogger.warn(TAG + ': persist failed mode=' + mode + ': ' + (err as Error).message);
      }
    }
    return false;
  }

  // 激活已持久化的 URI 授权：persistPermission 只保存策略，应用进程重启后必须 activate
  // 才能继续访问；否则 rescan 会把仍然有效的导入目录误判成「授权已失效」。
  static async activate(uri: string): Promise<boolean> {
    if (!MediaScanner.canGrant()) {
      return false;
    }
    const modes: number[] = [0b11, 0b01];
    for (const mode of modes) {
      try {
        const policy: fileShare.PolicyInfo = { uri: uri, operationMode: mode };
        await fileShare.activatePermission([policy]);
        return true;
      } catch (err) {
        YLogger.warn(TAG + ': activate failed mode=' + mode + ': ' + (err as Error).message);
      }
    }
    return false;
  }

  // 确保当前进程内可访问：已持久化的先激活；没有持久化的 persist 一次后再激活。
  // rescan 必须走这里，不要反复 persist —— 重复 persist 会让策略停留在未激活状态。
  static async ensurePermission(uri: string): Promise<boolean> {
    if (await MediaScanner.activate(uri)) {
      return true;
    }
    if (!(await MediaScanner.persist(uri))) {
      return false;
    }
    return await MediaScanner.activate(uri);
  }

  // 移除索引时真正撤销持久授权（N-P2-1）：先 deactivate 停止当前启用策略，再 revoke 删除策略。
  // 撤销后重新导入会重新走 persist → activate；如果用户已无临时授权，恢复入口会标记「授权已失效」。
  static async releasePermission(uri: string): Promise<boolean> {
    if (!MediaScanner.canGrant()) {
      return false;
    }
    let revoked: boolean = false;
    const modes: number[] = [0b11, 0b01];
    for (const mode of modes) {
      const policy: fileShare.PolicyInfo = { uri: uri, operationMode: mode };
      try {
        await fileShare.deactivatePermission([policy]);
      } catch (err) {
        // 未激活或只读授权：继续尝试 revoke
      }
      try {
        await fileShare.revokePermission([policy]);
        revoked = true;
      } catch (err) {
        YLogger.warn(TAG + ': revoke failed mode=' + mode + ': ' + (err as Error).message);
      }
    }
    if (revoked) {
      YLogger.info(TAG + ': permission revoked for ' + MediaScanner.safeUri(uri));
    }
    return revoked;
  }
}
