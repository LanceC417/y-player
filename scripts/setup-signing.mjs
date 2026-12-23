#!/usr/bin/env node
// 从 signing.local.json（gitignore）+ build-profile.sample.json5 生成本机 build-profile.json5。
// 目的：把签名材料/口令移出可提交文件，避免继续写入 git 历史（审核 P1-13）。
import { readFile, writeFile, access, mkdir, chmod } from 'node:fs/promises';
import { join, resolve } from 'node:path';

const repoRoot = resolve(import.meta.dirname, '..');
const localPath = join(repoRoot, 'signing.local.json');
const samplePath = join(repoRoot, 'build-profile.sample.json5');
const outputPath = join(repoRoot, 'build-profile.json5');

function fail(message) {
  console.error('setup-signing: ' + message);
  process.exit(1);
}

try {
  await access(localPath);
} catch (err) {
  fail('缺少 signing.local.json；先 cp signing.local.example.json signing.local.json 并填写材料');
}

const cfg = JSON.parse(await readFile(localPath, 'utf8'));
const sample = await readFile(samplePath, 'utf8');
const required = ['certpath', 'keyAlias', 'keyPassword', 'profile', 'signAlg', 'storeFile', 'storePassword'];
for (const key of required) {
  if (typeof cfg.debug?.[key] !== 'string' || cfg.debug[key].length === 0) {
    fail('signing.local.json 缺少 debug.' + key);
  }
}

// Product and build mode are independent: the market product must never select Debug.
const out = JSON.parse(sample);
function signing(name, material) {
  for (const key of required) {
    if (typeof material?.[key] !== 'string' || !material[key]) {
      fail('缺少签名材料 ' + name + '.' + key);
    }
  }
  return { name, type: 'HarmonyOS', material: Object.fromEntries(required.map(k => [k, material[k]])) };
}
out.app.signingConfigs = [signing('deviceDebug', cfg.debug)];
const development = out.app.products.find(p => p.name === 'development');
const market = out.app.products.find(p => p.name === 'default');
if (!development || !market) fail('缺少 default/development 双产品');
development.signingConfig = 'deviceDebug';
if (cfg.release?.certpath) {
  out.app.signingConfigs.push(signing('marketRelease', cfg.release));
  market.signingConfig = 'marketRelease';
} else {
  delete market.signingConfig;
  console.log('setup-signing: Release Profile 待配置；default 不签名，禁止上传');
}
// Keep the DevEco local signing file separate from the project product configuration.
const signingDir = join(repoRoot, '.sign');
await mkdir(signingDir, { recursive: true });
const signingPath = join(signingDir, 'sign-config.json5');
await writeFile(signingPath, JSON.stringify({ signingConfigs: out.app.signingConfigs }, null, 2) + '\n', { encoding: 'utf8', mode: 0o600 });
await chmod(signingPath, 0o600);
out.app.signingConfigs = [];
await writeFile(outputPath, JSON.stringify(out, null, 2) + '\n', { encoding: 'utf8', mode: 0o600 });
console.log('setup-signing: wrote ' + outputPath);
