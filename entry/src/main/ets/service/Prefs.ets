import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { YLogger } from '../common/YLogger';

const TAG: string = 'Prefs';
const STORE_NAME: string = 'yvideo_settings';

// 显式落盘的少量关键状态（隐私同意、收藏/进度/外部索引）。
// 之所以不用 PersistentStorage：它在进程被强杀时可能来不及写回，隐私同意状态不能丢；
// 且两套持久化并存会出现写入时机不一致（P2-3）。当前所有跨进程状态都只走本类。
export class Prefs {
  private static store: preferences.Preferences | null = null;

  static async init(ctx: common.UIAbilityContext): Promise<void> {
    try {
      Prefs.store = await preferences.getPreferences(ctx, STORE_NAME);
    } catch (err) {
      YLogger.warn(TAG + ': init failed ' + (err as Error).message);
      Prefs.store = null;
    }
  }

  static async getBool(key: string, def: boolean): Promise<boolean> {
    if (Prefs.store === null) {
      return def;
    }
    try {
      const v: preferences.ValueType = await Prefs.store.get(key, def);
      return typeof v === 'boolean' ? v : def;
    } catch (err) {
      return def;
    }
  }

  static async setBool(key: string, value: boolean): Promise<void> {
    if (Prefs.store === null) {
      return;
    }
    try {
      await Prefs.store.put(key, value);
      await Prefs.store.flush();
    } catch (err) {
      YLogger.warn(TAG + ': setBool failed ' + (err as Error).message);
    }
  }

  static async getString(key: string, def: string): Promise<string> {
    if (Prefs.store === null) {
      return def;
    }
    try {
      const v: preferences.ValueType = await Prefs.store.get(key, def);
      return typeof v === 'string' ? v : def;
    } catch (err) {
      return def;
    }
  }

  static async setString(key: string, value: string): Promise<void> {
    if (Prefs.store === null) {
      return;
    }
    try {
      await Prefs.store.put(key, value);
      await Prefs.store.flush();
    } catch (err) {
      YLogger.warn(TAG + ': setString failed ' + (err as Error).message);
    }
  }

  // 只写内存不 flush：供 LibraryVM 把多个高频小状态合并成一次 flush（N-P2-3）
  static async setStringBuffered(key: string, value: string): Promise<void> {
    if (Prefs.store === null) {
      return;
    }
    try {
      await Prefs.store.put(key, value);
    } catch (err) {
      YLogger.warn(TAG + ': put failed ' + (err as Error).message);
    }
  }

  // 显式 flush：与 setStringBuffered 配套；退后台由 LibraryVM.persistAll 触发
  static async flush(): Promise<void> {
    if (Prefs.store === null) {
      return;
    }
    try {
      await Prefs.store.flush();
    } catch (err) {
      YLogger.warn(TAG + ': flush failed ' + (err as Error).message);
    }
  }
}
