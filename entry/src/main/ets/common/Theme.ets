import { common, ConfigurationConstant } from '@kit.AbilityKit';
import { YLogger } from './YLogger';

export interface Palette {
  bg: string;
  surface: string;
  surfaceAlt: string;
  text: string;
  sub: string;
  line: string;
  accent: string;
  onAccent: string;
}

const DARK: Palette = {
  bg: '#0B0C0F', surface: '#15161A', surfaceAlt: '#1C1E24',
  text: '#F2F3F5', sub: '#90939B', line: '#26282E',
  accent: '#FFB800', onAccent: '#181A1F'
};

const LIGHT: Palette = {
  bg: '#F2F3F6', surface: '#FFFFFF', surfaceAlt: '#EBEDF1',
  text: '#17181C', sub: '#8A8D95', line: '#E5E7EC',
  // 品牌琥珀色保持原值（用户明确偏好）：不为 WCAG 对比度改成深棕。
  // P2-21 的浅色对比度问题作为已知取舍记录在 docs/09 修复记录里。
  accent: '#F0A000', onAccent: '#FFFFFF'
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
