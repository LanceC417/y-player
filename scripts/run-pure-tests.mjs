#!/usr/bin/env node
// 纯逻辑单测：用 Node 直接跑 Sort / Format / Constants（无 HarmonyOS 运行时依赖）。
// 目的：在真机/模拟器不可用时也能回归「排序、时间格式、后缀识别、Dock 让位」这些纯函数。
//
// 用法：node scripts/run-pure-tests.mjs
// 说明：源文件是 .ets（ArkTS），这里复制到临时目录并把 enum 转成常量对象，
//      其余类型标注由 Node 的类型擦除处理；不修改仓库源文件。
import { mkdtemp, readFile, writeFile, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import assert from 'node:assert/strict';

const repoRoot = resolve(import.meta.dirname, '..');
const files = [
  ['entry/src/main/ets/model/MediaItem.ets', 'MediaItem.ts'],
  ['entry/src/main/ets/common/Constants.ets', 'Constants.ts'],
  ['entry/src/main/ets/model/Sort.ets', 'Sort.ts'],
  ['entry/src/main/ets/common/Format.ets', 'Format.ts']
];

function transformEnums(src) {
  return src.replace(/export\s+enum\s+(\w+)\s*\{([\s\S]*?)\}/g, (match, name, body) => {
    const members = body
      .split(',')
      .map((line) => line.trim())
      .filter((line) => line.length > 0)
      .map((line) => {
        const m = line.match(/^(\w+)\s*=\s*(.+?)\s*$/);
        if (!m) {
          throw new Error('无法解析 enum 成员: ' + line);
        }
        return m[1] + ': ' + m[2];
      });
    return 'export const ' + name + ' = { ' + members.join(', ') + ' };';
  });
}

function transformImports(src) {
  // 所有被复制到同一目录的模块：把 ../xxx/Name / ./Name 统一改成 ./Name.ts
  let out = src.replace(/from\s+'(?:\.\.\/[^']*\/|\.\/)([A-Za-z0-9_]+)'/g, "from './$1.ts'");
  // MediaItem 是 interface，Node 类型擦除后不存在运行时导出；从命名导入里移除
  out = out.replace(/import \{ ([^}]+) \} from '\.\/MediaItem\.ts';/g, (match, names) => {
    const kept = names.split(',').map((n) => n.trim()).filter((n) => n !== 'MediaItem');
    return kept.length > 0 ? "import { " + kept.join(', ') + " } from './MediaItem.ts';" : '';
  });
  return out;
}

let dir = '';
let passed = 0;
try {
  dir = await mkdtemp(join(tmpdir(), 'yplayer-pure-'));
  for (const [source, target] of files) {
    const raw = await readFile(join(repoRoot, source), 'utf8');
    const transformed = transformImports(transformEnums(raw));
    await writeFile(join(dir, target), transformed, 'utf8');
  }

  const Constants = await import(pathToFileURL(join(dir, 'Constants.ts')).href);
  const Format = await import(pathToFileURL(join(dir, 'Format.ts')).href);
  const Sort = await import(pathToFileURL(join(dir, 'Sort.ts')).href);
  const MediaItem = await import(pathToFileURL(join(dir, 'MediaItem.ts')).href);

  const { SortMode, normalizeSort, isVideoFile, extOf, dockInset } = Constants;
  const { fmtClock, fmtDate, fmtSize, metaOf } = Format;
  const { sortMedia } = Sort;
  const { MediaKind } = MediaItem;

  function check(name, actual, expected) {
    assert.deepEqual(actual, expected, name);
    passed++;
  }

  // 排序口径
  check('normalizeSort nameAsc -> name', normalizeSort('nameAsc'), SortMode.Name);
  check('normalizeSort modified -> time', normalizeSort('modified'), SortMode.Time);
  check('normalizeSort imported -> time', normalizeSort('imported'), SortMode.Time);
  check('normalizeSort type', normalizeSort('type'), SortMode.Type);

  // 文件后缀
  check('isVideoFile uppercase', isVideoFile('A.MP4'), true);
  check('isVideoFile mkv', isVideoFile('剧集.01.mkv'), true);
  check('isVideoFile text', isVideoFile('readme.txt'), false);
  check('extOf nested', extOf('Show.S01E02.MKV'), 'mkv');

  // Dock 让位（safeBottom 大时抬起）
  check('dock content gap', Constants.DOCK_CONTENT_GAP, 20);
  check('dockInset(0)', dockInset(0), 96);
  check('dockInset(16)', dockInset(16), 96);
  check('dockInset(40)', dockInset(40), 120);
  const settingsPage = await readFile(join(repoRoot, 'entry/src/main/ets/pages/SettingsPage.ets'), 'utf8');
  assert.match(settingsPage, /Scroll\(\)\s*\{[\s\S]*?\.edgeEffect\(EdgeEffect\.Spring, \{ alwaysEnabled: true \}\)/, 'settings scroll uses native edge spring');
  passed++;

  // 时间格式：长视频补小时位（R3-P3-4）
  check('fmtClock 0', fmtClock(0), '00:00');
  check('fmtClock 65s', fmtClock(65 * 1000), '01:05');
  check('fmtClock 90min', fmtClock(90 * 60 * 1000), '1:30:00');
  check('fmtClock 2h', fmtClock(2 * 3600 * 1000), '2:00:00');
  check('fmtDate 0', fmtDate(0), '');
  check('fmtSize 0', fmtSize(0), '');
  check('fmtSize 1MB', fmtSize(1048576), '1.0 MB');

  // 元信息：临时授权提示
  const transient = {
    uri: 'file://a.mp4', name: 'a.mp4', kind: MediaKind.Video, parentUri: 'file://',
    size: 1048576, modifiedTime: Date.UTC(2026, 0, 2), importedTime: 0, ext: 'mp4', transient: true
  };
  assert.ok(metaOf(transient).endsWith('仅本次'), 'metaOf transient');
  passed++;

  // 文件夹恒在视频之前
  const folder = {
    uri: 'file://d', name: 'B folder', kind: MediaKind.Folder, parentUri: 'file://',
    size: 0, modifiedTime: 0, importedTime: 0, ext: ''
  };
  const video = {
    uri: 'file://a', name: 'A video', kind: MediaKind.Video, parentUri: 'file://',
    size: 0, modifiedTime: 0, importedTime: 0, ext: 'mp4'
  };
  const byName = sortMedia([video, folder], SortMode.Name, {});
  check('folders first', byName.map((it) => it.name), ['B folder', 'A video']);

  // 自然排序：第 2 集在第 10 集前
  const ep2 = {
    uri: 'file://ep2', name: '第2集.mp4', kind: MediaKind.Video, parentUri: 'file://',
    size: 0, modifiedTime: 0, importedTime: 0, ext: 'mp4'
  };
  const ep10 = {
    uri: 'file://ep10', name: '第10集.mp4', kind: MediaKind.Video, parentUri: 'file://',
    size: 0, modifiedTime: 0, importedTime: 0, ext: 'mp4'
  };
  check('natural order', sortMedia([ep10, ep2], SortMode.Name, {}).map((it) => it.name), ['第2集.mp4', '第10集.mp4']);

  // 时间 = max(修改时间, 最近观看时间)
  const older = {
    uri: 'file://older', name: 'older.mp4', kind: MediaKind.Video, parentUri: 'file://',
    size: 0, modifiedTime: 1000, importedTime: 0, ext: 'mp4'
  };
  const newer = {
    uri: 'file://newer', name: 'newer.mp4', kind: MediaKind.Video, parentUri: 'file://',
    size: 0, modifiedTime: 4000, importedTime: 0, ext: 'mp4'
  };
  check('time mode recent wins', sortMedia([older, newer], SortMode.Time, { 'file://older': 9000 })
    .map((it) => it.name), ['older.mp4', 'newer.mp4']);

  // 类型排序：按扩展名分组
  const mkv = {
    uri: 'file://b.mkv', name: 'b.mkv', kind: MediaKind.Video, parentUri: 'file://',
    size: 0, modifiedTime: 0, importedTime: 0, ext: 'mkv'
  };
  const mp4b = {
    uri: 'file://c.mp4', name: 'c.mp4', kind: MediaKind.Video, parentUri: 'file://',
    size: 0, modifiedTime: 0, importedTime: 0, ext: 'mp4'
  };
  check('type mode groups', sortMedia([mkv, mp4b], SortMode.Type, {}).map((it) => it.ext), ['mkv', 'mp4']);

  console.log('PASS ' + passed + ' assertions');
} catch (err) {
  console.error('FAIL pure logic tests:', err && err.stack ? err.stack : err);
  process.exitCode = 1;
} finally {
  if (dir.length > 0) {
    await rm(dir, { recursive: true, force: true });
  }
}
