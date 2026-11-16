#!/usr/bin/env node
// 从 signing.local.json（gitignore）+ build-profile.sample.json5 生成本机 build-profile.json5。
// 目的：把签名材料/口令移出可提交文件，避免继续写入 git 历史（审核 P1-13）。
import { readFile, writeFile, access } from 'node:fs/promises';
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

let out = sample;
const map = {
  __CERT_PATH__: cfg.debug.certpath,
  __KEY_ALIAS__: cfg.debug.keyAlias,
  __KEY_PASSWORD__: cfg.debug.keyPassword,
  __PROFILE_PATH__: cfg.debug.profile,
  __SIGN_ALG__: cfg.debug.signAlg,
  __STORE_FILE__: cfg.debug.storeFile,
  __STORE_PASSWORD__: cfg.debug.storePassword
};
for (const [placeholder, value] of Object.entries(map)) {
  out = out.split(placeholder).join(value);
}

if (cfg.release && cfg.release.certpath) {
  const release = {
    name: 'release',
    type: 'HarmonyOS',
    material: {
      certpath: cfg.release.certpath,
      keyAlias: cfg.release.keyAlias,
      keyPassword: cfg.release.keyPassword,
      profile: cfg.release.profile,
      signAlg: cfg.release.signAlg ?? 'SHA256withECDSA',
      storeFile: cfg.release.storeFile,
      storePassword: cfg.release.storePassword
    }
  };
  out = out.replace('/* __RELEASE_CONFIG__ */', ',\n' + JSON.stringify(release, null, 2).replace(/\n/g, '\n    '));
} else {
  out = out.replace('/* __RELEASE_CONFIG__ */', '');
}

if (cfg.productSigning === 'release') {
  if (!cfg.release || !cfg.release.certpath) {
    fail('productSigning=release 但 signing.local.json 没有 release 材料');
  }
  out = out.replace('"signingConfig": "default"', '"signingConfig": "release"');
}

const unresolved = ['__CERT_PATH__', '__KEY_ALIAS__', '__KEY_PASSWORD__', '__PROFILE_PATH__', '__SIGN_ALG__', '__STORE_FILE__', '__STORE_PASSWORD__'];
for (const placeholder of unresolved) {
  if (out.includes(placeholder)) {
    fail('仍有未替换的占位符 ' + placeholder + '，请检查 signing.local.json');
  }
}
await writeFile(outputPath, out, 'utf8');
console.log('setup-signing: wrote ' + outputPath);
