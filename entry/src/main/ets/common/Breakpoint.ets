import { display, window } from '@kit.ArkUI';
import { YLogger } from './YLogger';

// 一多断点（按窗口宽度，不按机型）：《响应式布局》xs<320 / sm<600 / md<840 / lg<1440 / xl。
export function bpOf(widthVp: number): string {
  if (widthVp < 320) {
    return 'xs';
  }
  if (widthVp < 600) {
    return 'sm';
  }
  if (widthVp < 840) {
    return 'md';
  }
  if (widthVp < 1440) {
    return 'lg';
  }
  return 'xl';
}

export function gridCols(bp: string): number {
  if (bp === 'xs' || bp === 'sm') {
    return 3;
  }
  if (bp === 'md') {
    return 4;
  }
  if (bp === 'lg') {
    return 5;
  }
  return 6;
}

export function isWide(bp: string): boolean {
  return bp === 'md' || bp === 'lg' || bp === 'xl';
}

// 一次开发多端部署：监听窗口尺寸变化写入 AppStorage，页面用 @StorageLink 响应。
export class BreakpointManager {
  static watch(mainWindow: window.Window): void {
    try {
      const d = display.getDefaultDisplaySync();
      const density: number = d.densityPixels > 0 ? d.densityPixels : 1;
      mainWindow.on('windowSizeChange', (size: window.Size) => {
        const wVp: number = size.width / density;
        AppStorage.setOrCreate('winWidthVp', wVp);
        AppStorage.setOrCreate('bp', bpOf(wVp));
        AppStorage.setOrCreate('winHeightVp', size.height / density);
      });
      AppStorage.setOrCreate('winWidthVp', d.width / density);
      AppStorage.setOrCreate('winHeightVp', d.height / density);
      AppStorage.setOrCreate('bp', bpOf(d.width / density));
    } catch (err) {
      YLogger.warn(`breakpoint watch failed: ${(err as Error).message}`);
      AppStorage.setOrCreate('bp', 'md');
    }
  }
}
