import { MediaItem, MediaKind } from './MediaItem';
import { SortMode } from '../common/Constants';

// D3：纯 ArkTS 自然排序，永远原生为主、尽可能少引入第三方。
// 数字按数值、中文按拼音；tie-breaker 用原始文件名保证顺序稳定。
const COLLATOR: Intl.Collator = new Intl.Collator('zh-CN', {
  numeric: true,
  sensitivity: 'base',
  ignorePunctuation: true
});

// 同一份排序结果同时驱动「列表顺序」与「自动连播顺序」（原则：顺序可预期）。
export function naturalCompare(a: string, b: string): number {
  return COLLATOR.compare(a, b);
}

function watchedAt(uri: string, recents?: Record<string, number>): number {
  if (recents === undefined) {
    return 0;
  }
  const v: number = recents[uri];
  return v !== undefined ? v : 0;
}

// 文件夹恒在视频之前；类型 / 时间排序都以自然排序为次序条件。
// 时间 = max(文件最后修改时间, 最近一次观看时间)。
export function sortMedia(items: MediaItem[], mode: string, recents?: Record<string, number>): MediaItem[] {
  const list: MediaItem[] = items.slice();
  list.sort((x: MediaItem, y: MediaItem): number => {
    if (x.kind !== y.kind) {
      return x.kind === MediaKind.Folder ? -1 : 1;
    }
    switch (mode) {
      case SortMode.Type:
        return COLLATOR.compare(x.ext, y.ext) || COLLATOR.compare(x.name, y.name);
      case SortMode.Time: {
        const tx: number = Math.max(x.modifiedTime, watchedAt(x.uri, recents));
        const ty: number = Math.max(y.modifiedTime, watchedAt(y.uri, recents));
        const diff: number = ty - tx;
        return diff !== 0 ? diff : COLLATOR.compare(x.name, y.name);
      }
      case SortMode.Name:
      default:
        return COLLATOR.compare(x.name, y.name);
    }
  });
  return list;
}
