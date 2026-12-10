#!/usr/bin/env node
/**
 * 统计仓库规模，写 site/src/generated/stats.json。
 *
 * 为什么要有它：简历稿里的数字曾经漂了 3 个月（停在 151 文件 / 19 tag），
 * 页面上的数字必须每次构建现算，并带上「统计于哪个 commit」。
 *
 * 口径：
 *   - Dart 文件/行：lib/**\/*.dart（不含生成物 .g.dart）
 *   - Kotlin：android/app/src/**\/*.kt
 *   - 测试文件：test/**\/*_test.dart；用例数按 `test(` / `testWidgets(` 出现次数计（近似，
 *     真实数字以 `flutter test` 输出为准，页面上标注口径）
 *   - tag：形如 vX.Y.Z 的 git tag 数；提交数 git rev-list --count HEAD
 *
 * 用法：node tool/site_stats.mjs [--out site/src/generated/stats.json]
 */
import { execFileSync } from 'node:child_process'
import { readdirSync, readFileSync, statSync, writeFileSync, mkdirSync } from 'node:fs'
import { join, dirname, relative } from 'node:path'
import { fileURLToPath } from 'node:url'

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..')
const outArgIndex = process.argv.indexOf('--out')
const OUT = outArgIndex > -1 ? process.argv[outArgIndex + 1] : join(ROOT, 'site/src/generated/stats.json')

const walk = (dir, ext, skip = []) => {
  const out = []
  const visit = (d) => {
    for (const name of readdirSync(d)) {
      const p = join(d, name)
      if (skip.some((s) => p.includes(s))) continue
      const st = statSync(p)
      if (st.isDirectory()) visit(p)
      else if (name.endsWith(ext)) out.push(p)
    }
  }
  visit(dir)
  return out
}

const countLines = (files) =>
  files.reduce((sum, f) => sum + readFileSync(f, 'utf8').split('\n').length, 0)

const dartFiles = walk(join(ROOT, 'lib'), '.dart', ['.g.dart', '.freezed.dart'])
const dartLines = countLines(dartFiles)

const ktFiles = walk(join(ROOT, 'android/app/src'), '.kt')
const ktLines = countLines(ktFiles)

const testFiles = walk(join(ROOT, 'test'), '_test.dart')
const testSource = testFiles.map((f) => readFileSync(f, 'utf8')).join('\n')
const testCases = (testSource.match(/\b(?:test|testWidgets)\(/g) ?? []).length

const git = (...args) => execFileSync('git', args, { cwd: ROOT, encoding: 'utf8' }).trim()
const tags = git('tag', '--list', 'v*').split('\n').filter(Boolean).length
const commits = Number(git('rev-list', '--count', 'HEAD'))
const commit = git('rev-parse', '--short', 'HEAD')
const date = git('log', '-1', '--format=%cs')

const pubspec = readFileSync(join(ROOT, 'pubspec.yaml'), 'utf8')
const version = /^version:\s*([0-9]+\.[0-9]+\.[0-9]+)\+(\d+)/m.exec(pubspec)

const stats = {
  dartFiles: dartFiles.length,
  dartLines,
  ktFiles: ktFiles.length,
  ktLines,
  testFiles: testFiles.length,
  testCases,
  tags,
  commits,
  version: version ? version[1] : '0.0.0',
  versionCode: version ? Number(version[2]) : 0,
  commit,
  date,
  // 便于页面显示「51.8k」这种紧凑写法
  dartLinesK: (dartLines / 1000).toFixed(1),
  ktLinesK: (ktLines / 1000).toFixed(1),
  repo: relative(ROOT, join(ROOT, 'lib')),
}

mkdirSync(dirname(OUT), { recursive: true })
writeFileSync(OUT, JSON.stringify(stats, null, 2) + '\n', 'utf8')
console.log(`[stats] ${OUT}`)
console.log(
  `  dart ${stats.dartFiles} 文件 / ${stats.dartLines} 行 · kt ${stats.ktFiles} / ${stats.ktLines}` +
    ` · 测试 ${stats.testFiles} 文件 / ${stats.testCases} 处 · tag ${stats.tags} · commits ${stats.commits}` +
    ` · v${stats.version} (${stats.commit}, ${stats.date})`,
)
