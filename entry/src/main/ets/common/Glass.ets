import { uiMaterial } from '@kit.ArkUI';

// API 26 沉浸光感（沉浸式系统材质）。
// 生效前提（官方《组件适配沉浸光感》《沉浸光感常见问题》）：
//   1) module.json5 配置 metadata: ohos.arkui.UIMaterial.state = enable（本工程已配）；
//   2) 组件必须位于 Navigation/NavDestination 标题栏，或横向 Tabs（barPosition=End）的底部 TabBar；
//      放在普通内容区时系统会打印 "Material inactive: out of scope"，材质完全不生效；
//   3) 不要再给组件设置 backgroundColor / backgroundBlurStyle —— 材质的视觉层级在它们之下，会被盖住；
//   4) interactive = 按压弹性形变，lightEffect = 手指触摸时的「流光跟随」光感反馈。
export const GLASS_PILL: uiMaterial.Material = new uiMaterial.ImmersiveMaterial({
  style: uiMaterial.ImmersiveStyle.THIN,
  interactive: true,
  lightEffect: {}
});

// 较厚的材质（需要更强遮挡时用）
export const GLASS_THIN: uiMaterial.Material = new uiMaterial.ImmersiveMaterial({
  style: uiMaterial.ImmersiveStyle.THIN,
  interactive: true,
  lightEffect: {}
});

export const GLASS_REGULAR: uiMaterial.Material = new uiMaterial.ImmersiveMaterial({
  style: uiMaterial.ImmersiveStyle.REGULAR,
  interactive: false
});

// 应用级开关被关掉（MaterialState.DISABLE）时材质不生效，需要回落成实色，避免整块透明。
// 查询失败时按「可用」处理：宁可相信系统材质，也不要退回成一块白板。
export function glassAvailable(): boolean {
  try {
    return uiMaterial.getMaterialInfo().state !== uiMaterial.MaterialState.DISABLE;
  } catch (err) {
    return true;
  }
}

// 当前设备的沉浸光感算力档位（设备定义，不可改）：只用于日志/降级判断。
export function materialLevelName(): string {
  try {
    const level: uiMaterial.MaterialLevel = uiMaterial.getGlobalMaterialLevel();
    if (level === uiMaterial.MaterialLevel.EXQUISITE) {
      return 'EXQUISITE';
    }
    if (level === uiMaterial.MaterialLevel.GENTLE) {
      return 'GENTLE';
    }
    return 'SMOOTH';
  } catch (err) {
    return 'UNKNOWN';
  }
}