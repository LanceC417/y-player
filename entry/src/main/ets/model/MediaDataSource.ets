import { MediaItem } from './MediaItem';

// LazyForEach 数据源：首页列表/宫格与播放页选集共用。
// 只渲染视口附近条目，避免几百个视频一次性建缩略图（P0-6）。
export class MediaDataSource implements IDataSource {
  private items: MediaItem[] = [];
  private listeners: DataChangeListener[] = [];

  constructor(items: MediaItem[] = []) {
    this.items = items;
  }

  totalCount(): number {
    return this.items.length;
  }

  getData(index: number): MediaItem {
    return this.items[index];
  }

  registerDataChangeListener(listener: DataChangeListener): void {
    if (this.listeners.indexOf(listener) < 0) {
      this.listeners.push(listener);
    }
  }

  unregisterDataChangeListener(listener: DataChangeListener): void {
    const i: number = this.listeners.indexOf(listener);
    if (i >= 0) {
      this.listeners.splice(i, 1);
    }
  }

  update(items: MediaItem[]): void {
    this.items = items;
    for (const l of this.listeners) {
      l.onDataReloaded();
    }
  }
}
