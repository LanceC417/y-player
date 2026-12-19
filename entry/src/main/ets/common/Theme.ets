import { common, ConfigurationConstant } from '@kit.AbilityKit';
import { YLogger } from './YLogger';

export interface Palette {
  bg: ResourceColor;
  surface: ResourceColor;
  surfaceAlt: ResourceColor;
  text: ResourceColor;
  sub: ResourceColor;
  line: ResourceColor;
  accent: ResourceColor;
  onAccent: ResourceColor;
}

const DARK: Palette = {
  bg: $r('sys.color.background_secondary'), surface: $r('sys.color.comp_background_primary'), surfaceAlt: $r('sys.color.comp_background_secondary'),
  text: $r('sys.color.font_primary'), sub: $r('sys.color.font_secondary'), line: $r('sys.color.comp_divider'),
  accent: $r('app.color.brand_accent'), onAccent: $r('sys.color.font_on_primary')
};

const LIGHT: Palette = {
  bg: $r('sys.color.background_secondary'), surface: $r('sys.color.comp_background_primary'), surfaceAlt: $r('sys.color.comp_background_secondary'),
  text: $r('sys.color.font_primary'), sub: $r('sys.color.font_secondary'), line: $r('sys.color.comp_divider'),
  // 品牌琥珀色保持原值（用户明确偏好）：不为 WCAG 对比度改成深棕。
  // P2-21 的浅色对比度问题作为已知取舍记录在 docs/09 修复记录里。
  accent: $r('app.color.brand_accent'), onAccent: $r('sys.color.font_on_primary')
};

export function pal(isDark: boolean): Palette {
  return isDark ? DARK : LIGHT;
}

// 主题：跟随系统 / 浅色 / 深色。isDark 写入 AppStorage 供组件响应。
export class ThemeManager {
  static refresh(): boolean {
    const mode: string = AppStorage.get<string>('themeMode') ?? 'system';
    const sysDark: boolean = AppStorage.get<boolean>('sysDark') ?? true;
    const isDark: boolean = mode === 'dark' || (mode === 'system' && sysDark);
    AppStorage.setOrCreate('isDark', isDark);
    return isDark;
  }

  static detectSystemDark(ctx: common.UIAbilityContext): void {
    try {
      const mode: ConfigurationConstant.ColorMode = ctx.config?.colorMode
        ?? ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET;
      AppStorage.setOrCreate('sysDark', mode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
    } catch (err) {
      YLogger.warn(`detectSystemDark failed, fallback dark: ${(err as Error).message}`);
      AppStorage.setOrCreate('sysDark', true);
    }
    ThemeManager.refresh();
  }

  static apply(ctx: common.UIAbilityContext): void {
    const mode: string = AppStorage.get<string>('themeMode') ?? 'system';
    try {
      const appCtx = ctx.getApplicationContext();
      if (mode === 'dark') {
        appCtx.setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
      } else if (mode === 'light') {
        appCtx.setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT);
      } else {
        appCtx.setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
      }
    } catch (err) {
      YLogger.warn(`apply theme failed: ${(err as Error).message}`);
    }
    ThemeManager.refresh();
  }
}
