import { Want } from '@kit.AbilityKit';
import { picker } from '@kit.CoreFileKit';
import { MediaItem, MediaKind } from '../model/MediaItem';
import { MediaScanner } from '../model/MediaScanner';
import { LibraryVM } from '../viewmodel/LibraryVM';
import { YLogger } from '../common/YLogger';

const TAG: string = 'ImportManager';

// D1：三条导入入口统一进同一条索引管线（原位播放、不复制）。
// 轮次 7：选择器改为 DocumentSelectMode.MIXED —— 文件和文件夹可以同时选（用户反馈「导入无法选择文件夹」）。
// 选中的文件夹会持久化授权、登记到 importFolders，并在每次 rescan 时递归展开其内容。
export class ImportManager {
  // 本次导入被跳过的数量（工作目录 / 非视频），用于给用户明确反馈
  static skipped: number = 0;

  static async pickFiles(): Promise<number> {
    ImportManager.skipped = 0;
    const docPicker = new picker.DocumentViewPicker();
    const opts = new picker.DocumentSelectOptions();
    opts.maxSelectNumber = 100;
    // 文件 + 文件夹混合选择（API 11+，SystemCapability.FileManagement.UserFileService.FolderSelection）
    opts.selectMode = picker.DocumentSelectMode.MIXED;
    // 只筛出视频格式，非视频文件在系统选择器里就不可选（避免选中 PDF/备份包等）
    opts.fileSuffixFilters = ['视频 (.mp4, .mkv, .m4v, .mov, .avi, .ts, .flv)|.mp4,.mkv,.m4v,.mov,.avi,.ts,.flv'];
    const uris: Array<string> = await docPicker.select(opts);
    return await ImportManager.addExternals(uris);
  }

  // 选中项是否会和工作目录互相包含（会导致「首页出现自己的文件夹」并可能误删原始片源）
  static conflictsWithWorkDir(uri: string, work: string): boolean {
    if (work.length === 0) {
      return false;
    }
    return uri === work || work.startsWith(uri + '/') || uri.startsWith(work + '/');
  }

  // 统一入口：目录 → 持久化 + 登记 + 递归展开；文件 → 持久化 + 并入外部索引。
  // 返回值 = 这次新并入索引的视频数量（文件夹按展开后的视频数计）。
  static async addExternals(uris: Array<string>): Promise<number> {
    let added: number = 0;
    // 复制后再 push：直接改原数组再 setOrCreate 同一引用不会触发持久化
    const externals: string[] = (AppStorage.get<string[]>('externals') ?? []).slice();
    const importFolders: string[] = (AppStorage.get<string[]>('importFolders') ?? []).slice();
    for (const uri of uris) {
      if (uri.length === 0) {
        continue;
      }
      const isDir: boolean = await MediaScanner.isDirectory(uri);
      const work: string = AppStorage.get<string>('workDirUri') ?? '';
      if (ImportManager.conflictsWithWorkDir(uri, work)) {
        // 选中的是应用工作目录本身、它的上级（如 Download）或它的子目录：一律跳过
        ImportManager.skipped++;
        YLogger.warn(TAG + ': skip work-dir conflict ' + uri);
        continue;
      }
      if (isDir) {
        const ok: boolean = await MediaScanner.persist(uri);
        if (!ok) {
          YLogger.warn(TAG + ': persist folder failed for ' + uri);
        }
        if (!importFolders.includes(uri)) {
          importFolders.push(uri);
        }
        try {
          const sub: MediaItem[] = await MediaScanner.scan(uri);
          const videoUris: string[] = sub.filter((it: MediaItem) => it.kind === MediaKind.Video).map((it: MediaItem) => it.uri);
          LibraryVM.unhideUris(videoUris);
          added += videoUris.length;
        } catch (err) {
          YLogger.warn(TAG + ': scan imported folder failed: ' + (err as Error).message);
        }
        continue;
      }
      const item: MediaItem | null = MediaScanner.itemFromUri(uri);
      if (item === null) {
        // 非视频（格式筛选之外的情况）直接跳过并计数
        ImportManager.skipped++;
        continue;
      }
      if (!externals.includes(uri)) {
        const ok: boolean = await MediaScanner.persist(uri);
        if (!ok) {
          YLogger.warn(TAG + ': persist failed for ' + uri + ', session-only access');
        }
        externals.push(uri);
        LibraryVM.unhideUris([uri]);
        added++;
      }
    }
    AppStorage.setOrCreate('externals', externals);
    AppStorage.setOrCreate('importFolders', importFolders);
    YLogger.info(TAG + ': imported ' + added + ' items');
    return added;
  }

  // 系统文件管理分享进入：Want.uri 单文件兜底（Phone 无 dataReceive，§0.1-⑤）。
  static fromShare(want?: Want): number {
    if (!want) {
      return 0;
    }
    const uris: string[] = [];
    if (want.uri && want.uri.length > 0) {
      uris.push(want.uri);
    }
    const list = want.parameters?.['ability.want.params.uris'];
    if (list && typeof list === 'object') {
      const arr = list as Array<string>;
      for (const u of arr) {
        uris.push(u);
      }
    }
    if (uris.length === 0) {
      return 0;
    }
    ImportManager.addExternals(uris);
    return uris.length;
  }
}