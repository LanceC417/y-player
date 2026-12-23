export const APP_NAME: string = 'YPlayer';
export const VERSION: string = 'V1.0.0';
export const DEFAULT_DIR_LABEL: string = 'Download/YPlayer';

// 倍速四档（D3/§3.3）；长按 2x 覆盖任意档位，松手恢复长按前档位（锁定除外）。
export const SPEEDS: number[] = [0.5, 1.0, 1.5, 2.0];
export const LONG_PRESS_SPEED: number = 2.0;
export const AUTO_HIDE_MS: number = 5000;
// 开屏最短展示时间：与 docs/06 §13、docs/07 的开屏顺序说明保持一致（不是 500ms）
export const SPLASH_MIN_MS: number = 1000;

// 三种排序（用户口径）：按名称 / 按类型 / 按时间；后两者隐含「自然排序」作为次序条件。
// 时间 = 最新一次修改或观看（README/文档已按此口径修正）。
export enum SortMode {
  Name = 'name',
  Type = 'type',
  Time = 'time'
}

export const SORT_LABELS: Record<string, string> = {
  'name': '按名称排序',
  'type': '按类型排序',
  'time': '按时间排序'
};

export const SORT_ORDER: string[] = ['name', 'type', 'time'];

// 兼容旧持久化值：nameAsc/nameDesc → 名称；modified/imported → 时间。
export function normalizeSort(mode: string): string {
  if (mode === SortMode.Type) {
    return SortMode.Type;
  }
  if (mode === SortMode.Time || mode === 'modified' || mode === 'imported') {
    return SortMode.Time;
  }
  return SortMode.Name;
}

export const VIDEO_EXT: string[] = ['mp4', 'm4v', 'mkv', 'ts', 'flv', 'mov', 'avi'];

export function isVideoFile(name: string): boolean {
  const ext: string = name.split('.').pop()?.toLowerCase() ?? '';
  return VIDEO_EXT.includes(ext);
}

export function extOf(name: string): string {
  return name.split('.').pop()?.toLowerCase() ?? '';
}
// ---- 底部悬浮胶囊 Dock 几何（完全对齐 HMTrans 的实现）----
// 参数来源：HMTrans/apps/harmonyos/entry/src/main/ets/components/BottomDock.ets
//   barHeight 52 / barBottomMargin 24 / 菜单项 66×44 / 图标 21 / 文字 10 / 宿主高 88
export const DOCK_BAR_HEIGHT: number = 52;
// 胶囊下沿到屏幕底的间距（vp）。手机 24vp；存在手势条等大安全区时抬起，避免压到系统手势（P2-16）。
export const DOCK_BOTTOM_MARGIN: number = 24;
// 内容末项到胶囊上沿的间隙（vp）：与有谱系列其他项目统一。
export const DOCK_CONTENT_GAP: number = 20;
// 单个菜单项尺寸（vp）
export const DOCK_ITEM_WIDTH: number = 66;
export const DOCK_ITEM_HEIGHT: number = 44;
export const DOCK_ICON_SIZE: number = 21;
export const DOCK_LABEL_SIZE: number = 10;
// 首页头部（Navigation 自定义标题栏）几何（vp）
// 标题行更紧凑（用户反馈「上下边距太大」），功能栏/搜索栏各占一行由状态决定高度。
export const HOME_TITLE_ROW_HEIGHT: number = 42;
export const HOME_TITLE_TOP: number = 2;
export const HOME_TITLE_BOTTOM: number = 6;
export const HOME_ACTION_ROW_HEIGHT: number = 44;
export const HOME_ACTION_BOTTOM: number = 10;
export const HOME_SEARCH_ROW_HEIGHT: number = 44;
export const HOME_SEARCH_BOTTOM: number = 10;
// 无搜索时的头部高度（标题行 + 功能栏）
export const HOME_HEADER_BASE: number =
  HOME_TITLE_TOP + HOME_TITLE_ROW_HEIGHT + HOME_TITLE_BOTTOM + HOME_ACTION_ROW_HEIGHT + HOME_ACTION_BOTTOM;
// 搜索框展开后额外增加的高度
export const HOME_HEADER_SEARCH_EXTRA: number = HOME_SEARCH_ROW_HEIGHT + HOME_SEARCH_BOTTOM;
// 进入多选后的头部高度（只有一行：取消 / 已选择 N 项 / 全选）
export const HOME_HEADER_SELECT: number = HOME_TITLE_TOP + HOME_TITLE_ROW_HEIGHT + HOME_ACTION_BOTTOM;

// 顶部「导入 | 排序 | 显示」三个胶囊的按钮尺寸与排序胶囊宽度（vp）
export const HOME_PILL_HEIGHT: number = 44;
export const HOME_PILL_ICON_SIZE: number = 21;
export const HOME_TITLE_ICON_BUTTON: number = 36;
export const HOME_SORT_PILL_WIDTH: number = 170;

// 底部胶囊让位：safeBottom 大于 24 时按安全区抬起（2in1 / 手势导航设备不压系统条）
export function dockInset(safeBottom: number): number {
  const margin: number = Math.max(DOCK_BOTTOM_MARGIN, safeBottom + 8);
  return margin + DOCK_BAR_HEIGHT + DOCK_CONTENT_GAP;
}
