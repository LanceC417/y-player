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
}

export interface PlayerParams {
  listJson: string;
  index: number;
  resume: number;
}
