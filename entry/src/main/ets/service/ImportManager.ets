import { Want } from '@kit.AbilityKit';
import { picker } from '@kit.CoreFileKit';
import { systemShare } from '@kit.ShareKit';
import { MediaItem, MediaKind } from '../model/MediaItem';
import { MediaScanner } from '../model/MediaScanner';
import { LibraryVM } from '../viewmodel/LibraryVM';
import { YLogger } from '../common/YLogger';

const TAG: string = 'ImportManager';

// D1：三条导入入口统一进同一条索引管线（原位播放、不复制）。
// 系统选择器拆成两个入口：FILE（多选视频）与 FOLDER（一次一个目录）。
// 选中的文件夹会持久化授权、登记到 importFolders，并在每次 rescan 时递归展开其内容。
export class ImportManager {
  // 本次导入被跳过的数量（工作目录 / 非视频），用于给用户明确反馈
  static skipped: number = 0;
  // 本次导入中持久授权失败的项数：这些条目只能本次可用（P0-1 不再静默）
  static lastSessionOnly: number = 0;
  // 本次导入的文件夹 URI（文件夹不再在导入时预扫描计数，改为复用随后 rescan 的结果，N-P2-5）
  static lastFolder: string = '';

  // 只选文件（可多选）。文件夹走 pickFolder()：
  // 两者拆开是因为 MIXED 模式下系统选择器没有单个文件夹的勾选态，用户无法只导入某一个目录。
  static async pickFiles(): Promise<number> {
    ImportManager.skipped = 0;
    ImportManager.lastFolder = '';
    const docPicker = new picker.DocumentViewPicker();
    const opts = new picker.DocumentSelectOptions();
    opts.maxSelectNumber = 100;
    opts.selectMode = picker.DocumentSelectMode.FILE;
    // 只筛出视频格式，非视频文件在系统选择器里就不可选（避免选中 PDF/备份包等）
    opts.fileSuffixFilters = ['视频 (.mp4, .mkv, .m4v, .mov, .avi, .ts, .flv)|.mp4,.mkv,.m4v,.mov,.avi,.ts,.flv'];
    const uris: Array<string> = await docPicker.select(opts);
    return await ImportManager.addExternals(uris);
  }

  // 单独选一个文件夹：FOLDER 模式下系统选择器会显示单选态（每次最多 1 个目录）。
  static async pickFolder(): Promise<number> {
    ImportManager.skipped = 0;
    ImportManager.lastFolder = '';
    if (!canIUse('SystemCapability.FileManagement.UserFileService.FolderSelection')) {
      throw new Error('当前设备不支持文件夹选择');
    }
    const docPicker = new picker.DocumentViewPicker();
    const opts = new picker.DocumentSelectOptions();
    opts.maxSelectNumber = 1;
    opts.selectMode = picker.DocumentSelectMode.FOLDER;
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

  // 统一入口：目录 → 持久化 + 登记（展开交给随后的 rescan）；文件 → 持久化 + 并入外部索引。
  // 返回值 = 这次新并入索引的视频数量；文件夹不计入，调用方从 rescan 结果统计（N-P2-5）。
  static async addExternals(uris: Array<string>): Promise<number> {
    ImportManager.lastSessionOnly = 0;
    ImportManager.lastFolder = '';
    let added: number = 0;
    // 复制后再 push：直接改原数组再 setOrCreate 同一引用不会触发持久化
    const externals: string[] = (AppStorage.get<string[]>('externals') ?? []).slice();
    const importFolders: string[] = (AppStorage.get<string[]>('importFolders') ?? []).slice();
    const sessionOnly: string[] = (AppStorage.get<string[]>('sessionOnlyUris') ?? []).slice();
    for (const uri of uris) {
      if (uri.length === 0) {
        continue;
      }
      const isDir: boolean = await MediaScanner.isDirectory(uri);
      const work: string = AppStorage.get<string>('workDirUri') ?? '';
      if (ImportManager.conflictsWithWorkDir(uri, work)) {
        // 选中的是应用工作目录本身、它的上级（如 Download）或它的子目录：一律跳过
        ImportManager.skipped++;
        YLogger.warn(TAG + ': skip work-dir conflict ' + MediaScanner.safeUri(uri));
        continue;
      }
      if (isDir) {
        const ok: boolean = await MediaScanner.persist(uri);
        if (ok) {
          // 导入当下就激活：只 persist 不 activate，杀进程后授权仍不可用。
          const activated: boolean = await MediaScanner.activate(uri);
          YLogger.info(TAG + ': folder persist ok, activate=' + activated + ', ' + MediaScanner.safeUri(uri));
          // 之前失败留下的「仅本次」标记，重新授权成功后要清掉
          const sessionIdx: number = sessionOnly.indexOf(uri);
          if (sessionIdx >= 0) {
            sessionOnly.splice(sessionIdx, 1);
          }
        } else {
          ImportManager.lastSessionOnly++;
          if (!sessionOnly.includes(uri)) {
            sessionOnly.push(uri);
          }
          YLogger.warn(TAG + ': persist folder failed for ' + MediaScanner.safeUri(uri));
        }
        // 同一份内容只保留一份：导入父目录时，移除已经单独导入的同一目录/子目录及其子文件，
        // 避免首页同时出现「VideoH 文件夹」和它内部的 42 个视频。
        for (let i = importFolders.length - 1; i >= 0; i--) {
          const f: string = importFolders[i];
          if (f !== uri && f.startsWith(uri + '/')) {
            importFolders.splice(i, 1);
          }
        }
        for (let i = externals.length - 1; i >= 0; i--) {
          const u: string = externals[i];
          if (u === uri || u.startsWith(uri + '/')) {
            externals.splice(i, 1);
          }
        }
        // 选中的子目录已被某个父导入目录覆盖：只扫描/授权，不再登记为新的根目录
        const coveredByParent: boolean = importFolders.some((f: string) => uri !== f && uri.startsWith(f + '/'));
        if (!coveredByParent && !importFolders.includes(uri)) {
          importFolders.push(uri);
        }
        ImportManager.lastFolder = uri;
        // 重新导入目录时，目录自身及其所有后代都取消隐藏。
        // 按前缀清理，不再先扫一遍统计视频数：完整展开交给调用方的 rescan(true)，避免双倍 IO（N-P2-5）。
        LibraryVM.unhideUnder([uri]);
        continue;
      }
      const item: MediaItem | null = MediaScanner.itemFromUri(uri);
      if (item === null) {
        // 非视频（格式筛选之外的情况）直接跳过并计数
        ImportManager.skipped++;
        continue;
      }
      // 文件已经在某个导入目录里：只保留父目录那一条，不再作为根目录的外部文件重复出现
      if (importFolders.some((f: string) => uri.startsWith(f + '/'))) {
        continue;
      }
      // 持久化/激活放在去重之外：重新导入同一个文件时也要重新授权。
      const ok: boolean = await MediaScanner.persist(uri);
      if (ok) {
        await MediaScanner.activate(uri);
        const sessionIdx: number = sessionOnly.indexOf(uri);
        if (sessionIdx >= 0) {
          sessionOnly.splice(sessionIdx, 1);
        }
      } else {
        ImportManager.lastSessionOnly++;
        if (!sessionOnly.includes(uri)) {
          sessionOnly.push(uri);
        }
        YLogger.warn(TAG + ': persist failed for ' + MediaScanner.safeUri(uri) + ', session-only access');
      }
      // 重新导入同一个文件时，即使它已在 externals 里也要解除软删除隐藏（N-P1-4）
      LibraryVM.unhideUris([uri]);
      if (!externals.includes(uri)) {
        externals.push(uri);
        added++;
      }
    }
    AppStorage.setOrCreate('externals', externals);
    AppStorage.setOrCreate('importFolders', importFolders);
    AppStorage.setOrCreate('sessionOnlyUris', sessionOnly);
    // 立即落盘：导入后可能马上被 force-stop/覆盖安装，不能只等 onBackground
    LibraryVM.persistKey('externals');
    LibraryVM.persistKey('importFolders');
    LibraryVM.persistKey('sessionOnlyUris');
    // 解除隐藏也必须先落盘，否则重导入后杀进程，条目仍会处于 hiddenUris 状态
    await LibraryVM.flushHidden();
    YLogger.info(TAG + ': imported ' + added + ' items, session-only=' + ImportManager.lastSessionOnly);
    return added;
  }

  // 系统分享进入（P0-2）：
  //  1) 优先 use systemShare.getSharedData(want) 取记录（文档 §3.1.5 的官方方式）；
  //  2) 兼容 want.uri / ability.want.params.uris 的旧入口；
  //  3) addExternals 之后必须 rescan + refreshTick，否则界面毫无变化。
  static async fromShare(want?: Want): Promise<number> {
    const uris: string[] = await ImportManager.shareUris(want);
    if (uris.length === 0) {
      return 0;
    }
    let added: number = await ImportManager.addExternals(uris);
    // 必须 force：分享时可能已有在途扫描，否则 await 到的是导入前的旧结果（N-P2-6）
    await LibraryVM.rescan(true);
    AppStorage.setOrCreate('refreshTick', (AppStorage.get<number>('refreshTick') ?? 0) + 1);
    // 文件夹导入不再预扫描计数，rescan 完成后按已入库条目统计（N-P2-5）
    if (ImportManager.lastFolder.length > 0) {
      const prefix: string = ImportManager.lastFolder;
      const folderCount: number = LibraryVM.library().filter((it: MediaItem) =>
        it.kind === MediaKind.Video && it.uri.startsWith(prefix + '/')).length;
      added += folderCount;
    }
    return added;
  }

  static async shareUris(want?: Want): Promise<string[]> {
    if (want === undefined) {
      return [];
    }
    const uris: string[] = [];
    const hasSharePayload: boolean = want.action === 'ohos.want.action.sendData' ||
      (want.uri !== undefined && want.uri.length > 0) ||
      want.parameters?.['ability.want.params.uris'] !== undefined;
    if (hasSharePayload && canIUse('SystemCapability.Collaboration.SystemShare')) {
      try {
        const data: systemShare.SharedData = await systemShare.getSharedData(want);
        const records: Array<systemShare.SharedRecord> = data.getRecords();
        for (const rec of records) {
          const uri: string = rec.uri ?? '';
          if (uri.length > 0) {
            uris.push(uri);
          }
        }
      } catch (err) {
        YLogger.warn(TAG + ': getSharedData failed ' + (err as Error).message);
      }
    }
    if (want.uri !== undefined && want.uri.length > 0) {
      uris.push(want.uri);
    }
    const list: Object | undefined = want.parameters?.['ability.want.params.uris'];
    if (list !== undefined && typeof list === 'object') {
      const arr = list as Array<string>;
      for (const u of arr) {
        if (typeof u === 'string' && u.length > 0) {
          uris.push(u);
        }
      }
    }
    // 去重（分享面板可能同时给 want.uri 与 records）
    const out: string[] = [];
    for (const u of uris) {
      if (!out.includes(u)) {
        out.push(u);
      }
    }
    return out;
  }
}
