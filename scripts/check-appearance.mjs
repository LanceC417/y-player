// 外观设置契约回归：替身只验证持久化与调用顺序，不代表真机 UI 或材质验收。
import assert from 'node:assert/strict';
import { readFile, writeFile, mkdtemp, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
const project = resolve(import.meta.dirname, '..');
const dir = await mkdtemp(join(tmpdir(), 'appearance-check-'));
try {
  const source = await readFile(join(project, 'entry/src/main/ets/common/AppearanceSettings.ets'), 'utf8');
  const state = { values: new Map(), applied: [], flushed: 0, failFlush: false };
  const prefs = { getSync: (key, fallback) => state.values.get(key) ?? fallback,
    putSync: (key, value) => state.values.set(key, value),
    flush: async () => { if (state.failFlush) throw new Error('storage failed'); state.flushed++; } };
  globalThis.__appearanceTest = { preferences: { getPreferencesSync: () => prefs },
    ConfigurationConstant: { ColorMode: { COLOR_MODE_LIGHT: 1, COLOR_MODE_DARK: 0, COLOR_MODE_NOT_SET: -1 } },
    i18n: { System: { setAppPreferredLanguage: (value) => state.applied.push(['language', value]) } } };
  const module = source.replace(/^import .*;\n/gm, '');
  await writeFile(join(dir, 'AppearanceSettings.ts'), 'const { preferences, ConfigurationConstant, i18n } = globalThis.__appearanceTest;\n' + module);
  const { AppearanceSettings } = await import(pathToFileURL(join(dir, 'AppearanceSettings.ts')));
  const ctx = { getApplicationContext: () => ({ setColorMode: (value) => state.applied.push(['theme', value]) }) };
  assert.equal(AppearanceSettings.read(ctx, 'appearance_theme', 'system'), 'system');
  await AppearanceSettings.save(ctx, 'appearance_theme', 'dark');
  assert.equal(state.values.get('appearance_theme'), 'dark');
  assert.equal(state.values.has('appearance_language'), false);
  assert.deepEqual(state.applied.at(-1), ['theme', 0]);
  await AppearanceSettings.save(ctx, 'appearance_language', 'en');
  assert.equal(state.values.get('appearance_theme'), 'dark');
  assert.deepEqual(state.applied.at(-1), ['language', 'en']);
  await AppearanceSettings.save(ctx, 'appearance_language', 'default');
  assert.deepEqual(state.applied.at(-1), ['language', 'default']);
  await AppearanceSettings.save(ctx, 'appearance_theme', 'system');
  assert.deepEqual(state.applied.at(-1), ['theme', -1]);
  state.values.set('appearance_theme', 'invalid');
  assert.equal(AppearanceSettings.read(ctx, 'appearance_theme', 'system'), 'system');
  await assert.rejects(AppearanceSettings.save(ctx, 'appearance_theme', 'invalid'));
  state.values.set('appearance_theme', 'system');
  const count = state.applied.length; state.failFlush = true;
  await assert.rejects(AppearanceSettings.save(ctx, 'appearance_theme', 'light'));
  assert.equal(state.applied.length, count);
  assert.equal(state.values.get('appearance_theme'), 'system'); state.failFlush = false;
  const card = await readFile(join(project, 'entry/src/main/ets/components/AppearanceCard.ets'), 'utf8');
  assert.equal((card.match(/this\.ChoiceRow\(/g) ?? []).length, 2);
  assert.match(card, /\.bindMenu\(/);
  assert.match(card, /arrowtriangle_down_fill/);
  assert.match(card, /\.selected\(item\.value ===/);
  assert.match(card, /ImmersiveStyle\.THICK/);
  assert.doesNotMatch(card, /(?:^|[^\w])Select\(|\.menuSystemMaterial\(/);
  const trigger = card.slice(card.indexOf('private ChoiceRow'), card.indexOf('  build()'));
  assert.match(trigger, /\.fontColor\(this\.triggerAccent\)[\s\S]*\.fontColor\(\[this\.triggerAccent\]\)/);
  assert.doesNotMatch(trigger, /\.backgroundColor\(|\.border\(|\.borderRadius\(|\.systemMaterial\(/);
  assert.match(card, /'简体中文'/); assert.match(card, /'English'/);
  const settings = await readFile(join(project, 'entry/src/main/ets/pages/SettingsPage.ets'), 'utf8');
  // 2026-12-23 用户定稿：浅/深色均使用实际主题强调色，不再套独立深棕前景。
  assert.ok(settings.includes("triggerAccent: pal(this.isDark).accent"));
  assert.ok(card.includes("triggerAccent: ResourceColor = $r('app.color.brand_accent')"));
  const palette = await readFile(join(project, 'entry/src/main/ets/common/Theme.ets'), 'utf8');
  assert.equal((palette.match(/accent: \$r\('app\.color\.brand_accent'\)/g) ?? []).length, 2);
  const light = JSON.parse(await readFile(join(project, 'entry/src/main/resources/base/element/color.json'), 'utf8'));
  const dark = JSON.parse(await readFile(join(project, 'entry/src/main/resources/dark/element/color.json'), 'utf8'));
  const color = light.color.find(item => item.name === 'brand_accent').value;
  const darkColor = dark.color.find(item => item.name === 'brand_accent').value;
  assert.match(color, /^#[0-9a-f]{6}$/i);
  assert.match(darkColor, /^#[0-9a-f]{6}$/i);
  function luminance(hex) {
    const values = [1, 3, 5].map(i => parseInt(hex.slice(i, i + 2), 16) / 255)
      .map(c => c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4);
    return values[0] * 0.2126 + values[1] * 0.7152 + values[2] * 0.0722;
  }
  // 保留对比度诊断：用户要求复用同色系的实际品牌色，浅色对比度不足为已知取舍，
  // 不把诊断视为 WCAG 合规通过，也不在提交时自动把主题改回深棕色。
  assert.match(card, /sys\.color\.comp_background_primary/);
  for (const surface of ['#FFFFFF', '#E5E5EA']) {
    const ratio = (luminance(surface) + 0.05) / (luminance(color) + 0.05);
    console.log(`Appearance contrast: ${color} / ${surface} = ${ratio.toFixed(2)}:1${ratio < 4.5 ? ' (known design tradeoff; below AA)' : ''}`);
  }
  for (const locale of ['base','en_US','zh_CN']) {
    const data = JSON.parse(await readFile(join(project, 'entry/src/main/resources', locale, 'element/string.json'), 'utf8'));
    const names = data.string.map(x => x.name);
    assert.equal(new Set(names).size, names.length);
    for (const key of ['appearance_section','appearance_theme','appearance_language','appearance_system','appearance_light','appearance_dark']) assert.ok(names.includes(key));
  }
  console.log('PASS appearance preferences: independent persistence, selected values, follow system, invalid values, failed flush, native material and locale contracts');
} finally { delete globalThis.__appearanceTest; await rm(dir, { recursive: true, force: true }); }
