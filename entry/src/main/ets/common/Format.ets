import { MediaItem, MediaKind } from '../model/MediaItem';

// 展示格式化：列表/宫格/播放页共用一套口径，避免「播放页 90:00、列表 1:30:00」这种不一致。
export function fmtSize(bytes: number): string {
  if (bytes <= 0) {
    return '';
  }
  const mb: number = bytes / 1048576;
  return mb >= 1024 ? (mb / 1024).toFixed(1) + ' GB' : mb.toFixed(1) + ' MB';
}

export function fmtDate(ms: number): string {
  if (ms <= 0) {
    return '';
  }
  const d: Date = new Date(ms);
  const m: number = d.getMonth() + 1;
  const day: number = d.getDate();
  return d.getFullYear() + '/' + (m < 10 ? '0' + m : m) + '/' + (day < 10 ? '0' + day : day);
}

// 时长统一 mm:ss；超过 1 小时补小时位（h:mm:ss），长片不再显示成 90:00。
export function fmtClock(ms: number): string {
  const total: number = Math.max(0, Math.floor(ms / 1000));
  const h: number = Math.floor(total / 3600);
  const m: number = Math.floor((total % 3600) / 60);
  const s: number = total % 60;
  const mm: string = (m < 10 ? '0' : '') + m;
  const ss: string = (s < 10 ? '0' : '') + s;
  return h > 0 ? h + ':' + mm + ':' + ss : mm + ':' + ss;
}

export function metaOf(item: MediaItem): string {
  if (item.kind === MediaKind.Folder) {
    return fmtDate(item.modifiedTime);
  }
  const ext: string = item.ext.length > 0 ? item.ext.toUpperCase() : 'VIDEO';
  const size: string = fmtSize(item.size);
  const date: string = fmtDate(item.modifiedTime);
  let meta: string = size.length > 0 ? ext + ' · ' + size + ' · ' + date : ext + ' · ' + date;
  if (item.transient === true) {
    meta += ' · 仅本次';
  }
  return meta;
}
