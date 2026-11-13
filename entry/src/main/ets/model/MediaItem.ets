// 条目来源：工作目录（应用自己的 Download/YPlayer）还是外部导入。
// 删除语义据此区分：工作目录内 = 用户主动删除的真实文件；外部导入默认只移出索引（P1-16）。
export enum MediaOrigin {
  Work = 0,
  External = 1
}

export enum MediaKind {
  Video = 0,
  Folder = 1
}

// 媒体项（文件夹或视频）。uri 为 file:// 目录 URI；parentUri 用于构建目录树。
export interface MediaItem {
  uri: string;
  name: string;
  kind: MediaKind;
  parentUri: string;
  size: number;
  modifiedTime: number;
  importedTime: number;
  ext: string;
  duration?: number;
  // 外部导入且持久授权失败：仅本次进程可用（列表显示「仅本次」提示）
  transient?: boolean;
  // 授权已失效：保留条目但不可进入，点按引导重新导入（不要直接消失）
  unavailable?: boolean;
  origin?: MediaOrigin;
}

export interface PlayerParams {
  listJson: string;
  index: number;
  resume: number;
}
