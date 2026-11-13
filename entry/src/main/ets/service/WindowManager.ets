import { promptAction } from '@kit.ArkUI';
import { YLogger } from '../common/YLogger';

const TAG: string = 'WindowManager';

export enum MiniWindowState {
  None = 'none',
  PiP = 'pip',
  FloatView = 'floatView'
}

// D7 + §0.1-④：画中画与闪控窗平台互斥，单一 None/PiP/FloatView 状态机。
// [未验证] PiPWindow / floatView 的 Kit 导入路径与真机行为 —— 接入后替换 enter() 内部实现，
// 状态机与互斥逻辑不变。
export class WindowManager {
  private static state: MiniWindowState = MiniWindowState.None;

  static getState(): MiniWindowState {
    return WindowManager.state;
  }

  static async enter(target: MiniWindowState, title: string): Promise<void> {
    if (target === WindowManager.state) {
      return;
    }
    if (WindowManager.state !== MiniWindowState.None) {
      await WindowManager.exit();
    }
    if (target === MiniWindowState.PiP) {
      // TODO(P0 真机)：PiPWindow.create({context, componentController}) + show + setAutoStartEnabled(true)
      promptAction.showToast({ message: '画中画：API 待真机接入验证（互斥状态机已就位）' });
      YLogger.warn(`${TAG}: PiP not wired yet [未验证]`);
      return;
    }
    if (target === MiniWindowState.FloatView) {
      // TODO(P0 真机)：floatView 启动（仅前台 + FLOAT_VIEW 权限）
      promptAction.showToast({ message: '闪控窗：API 待真机接入验证（仅前台可用）' });
      YLogger.warn(`${TAG}: floatView not wired yet [未验证]`);
      return;
    }
  }

  static async exit(): Promise<void> {
    YLogger.info(`${TAG}: exit ${WindowManager.state}`);
    WindowManager.state = MiniWindowState.None;
  }
}
