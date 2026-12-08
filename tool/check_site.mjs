#!/usr/bin/env node
/**
 * 站点构建后自检：链接、资源、头尾一致性、包体预算。
 *
 * 用法：node tool/check_site.mjs [site/dist]
 *
 * 为什么不用现成链接检查器：这里要拦的是**本仓库特有**的错——
 * 三个 HTML 各自写了一份导航（漏改一处）、图片忘写 width/height（CLS）、
 * 以及把 v{version} 这种占位符漏在产物里。
 */
import { readFileSync, existsSync, readdirSync, statSync } from 'node:fs'
import { join, dirname, extname } from 'node:path'
import { gzipSync } from 'node:zlib'

const DIST = process.argv[2] ?? 'site/dist'
const PAGES = ['index.html', 'engineering.html', 'about.html']

const errors = []
const warnings = []
const fail = (m) => errors.push(m)
const warn = (m) => warnings.push(m)

if (!existsSync(DIST)) {
  console.error(`[check] 找不到产物目录：${DIST}`)
  process.exit(2)
}

// 1) 三个页面存在
for (const page of PAGES) {
  if (!existsSync(join(DIST, page))) fail(`缺页面：${page}`)
}

const htmlOf = (page) => readFileSync(join(DIST, page), 'utf8')

// 2) 本地资源存在 + 图片有尺寸 + 不出现 http://
for (const page of PAGES) {
  if (!existsSync(join(DIST, page))) continue
  const html = htmlOf(page)

  for (const m of html.matchAll(/(?:href|src)="([^"]+)"/g)) {
    const url = m[1]
    if (url.startsWith('{') || url.includes('{version}')) {
      fail(`${page}: 产物里还有未替换的占位符 ${url}`)
      continue
    }
    if (/^(https?:|mailto:|tel:|#|data:)/.test(url)) {
      if (url.startsWith('http://')) fail(`${page}: 不允许 http:// 外链 → ${url}`)
      continue
    }
    const clean = url.split('?')[0].split('#')[0]
    const target = clean.startsWith('/') ? join(DIST, clean) : join(DIST, dirname(page), clean)
    const candidates = [target, `${target}.html`, join(target, 'index.html')]
    if (!candidates.some((p) => existsSync(p))) fail(`${page}: 本地资源不存在 → ${url}`)
  }

  for (const m of html.matchAll(/<img\b[^>]*>/g)) {
    const tag = m[0]
    if (!/\bwidth="\d+"/.test(tag) || !/\bheight="\d+"/.test(tag)) {
      fail(`${page}: <img> 缺 width/height（会抖布局）→ ${tag.slice(0, 80)}…`)
    }
    if (!/\balt="/.test(tag)) fail(`${page}: <img> 缺 alt → ${tag.slice(0, 80)}…`)
  }

  if (!/<title>[^<]{4,}<\/title>/.test(html)) fail(`${page}: 缺 <title>`)
  if (!/name="description"/.test(html)) fail(`${page}: 缺 meta description`)
  if (!/property="og:image"/.test(html)) warn(`${page}: 缺 og:image`)
}

// 3) 三份导航必须一致（手写头尾的代价，用机器兜底）
const navText = (page) => {
  if (!existsSync(join(DIST, page))) return null
  const html = htmlOf(page)
  const nav = /<nav class="nav"[^>]*>([\s\S]*?)<\/nav>/.exec(html)
  if (!nav) return null
  return nav[1]
    .replace(/<button[\s\S]*?<\/button>/g, '')
    .replace(/<[^>]+>/g, ' ')
    .replace(/\s+/g, ' ')
    .trim()
}
const navs = PAGES.map((p) => [p, navText(p)])
const reference = navs[0][1]
for (const [page, text] of navs) {
  if (!text) fail(`${page}: 找不到主导航`)
  else if (text !== reference) fail(`${page}: 导航文案与其他页不一致（${text} ≠ ${reference}）`)
}

// 4) 包体预算：JS ≤ 40KB gz，CSS ≤ 20KB gz，单图 ≤ 300KB
const assetsDir = join(DIST, 'assets')
let jsGz = 0
let cssGz = 0
if (existsSync(assetsDir)) {
  for (const name of readdirSync(assetsDir)) {
    const p = join(assetsDir, name)
    const size = gzipSync(readFileSync(p)).length
    if (extname(name) === '.js') jsGz += size
    if (extname(name) === '.css') cssGz += size
  }
}
const kb = (n) => `${(n / 1024).toFixed(1)}KB`
if (jsGz > 40 * 1024) fail(`JS 超预算：${kb(jsGz)} > 40KB gz`)
if (cssGz > 20 * 1024) fail(`CSS 超预算：${kb(cssGz)} > 20KB gz`)

const shotsDir = join(DIST, 'shots')
if (existsSync(shotsDir)) {
  for (const name of readdirSync(shotsDir)) {
    const p = join(shotsDir, name)
    const size = statSync(p).size
    if (size > 300 * 1024) warn(`图片偏大：shots/${name} ${(size / 1024).toFixed(0)}KB`)
  }
}

// 5) og 图（分享卡片）存在时检查尺寸
const og = join(DIST, 'og.png')
if (existsSync(og)) {
  const buf = readFileSync(og)
  const w = buf.readUInt32BE(16)
  const h = buf.readUInt32BE(20)
  if (w !== 1200 || h !== 630) fail(`og.png 尺寸 ${w}×${h}，应为 1200×630`)
} else {
  warn('缺 og.png（分享到微信/GitHub 没有缩略图）')
}

// 输出
for (const w of warnings) console.warn(`[warn] ${w}`)
if (errors.length) {
  for (const e of errors) console.error(`[error] ${e}`)
  console.error(`\n[check] ✗ ${errors.length} 个问题`)
  process.exit(1)
}
console.log(`[check] ✓ 链接/图片/导航/预算通过（JS ${kb(jsGz)} gz · CSS ${kb(cssGz)} gz${warnings.length ? ` · ${warnings.length} 条提醒` : ''}）`)
