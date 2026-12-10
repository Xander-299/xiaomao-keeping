#!/usr/bin/env node
/**
 * 站点截图 / 响应式验收（Playwright + Chromium，能真正模拟 390 宽的手机视口）。
 *
 * 为什么不用 `chrome --headless --screenshot --window-size=390`：
 * Windows 上 Chrome 的最小窗口约 500px，传 390 会先按 500 排版再裁图 ——
 * 截图里右边的「截断」是假的，看不出真实移动布局。
 *
 * 一次性准备（浏览器不进仓库）：
 *   npm i -D playwright-core            # 已写进 site/package.json
 *   PLAYWRIGHT_BROWSERS_PATH=~/.cache/ms-playwright npx playwright-core install chromium
 * 或者已有 Chromium / Chrome，用 --browser 指定可执行文件。
 *
 * 用法：
 *   node tool/site_shot.mjs --url http://127.0.0.1:8824/ --out /tmp/a.png
 *   node tool/site_shot.mjs --url ... --width 390 --height 844 --mobile --full
 *   node tool/site_shot.mjs --url ... --theme dark      # 自动追加 ?theme=dark&reveal=off
 */
import { createRequire } from 'node:module'
import { existsSync, readdirSync } from 'node:fs'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'

// playwright-core 装在 site/（页面工程）里；工具从仓库根目录跑，按 site/package.json 解析
const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..')
const { chromium } = createRequire(join(ROOT, 'site/package.json'))('playwright-core')

const args = new Map()
for (let i = 2; i < process.argv.length; i++) {
  const key = process.argv[i]
  if (!key.startsWith('--')) continue
  const val = process.argv[i + 1] && !process.argv[i + 1].startsWith('--') ? process.argv[++i] : 'true'
  args.set(key.slice(2), val)
}

const url = args.get('url')
if (!url) {
  console.error('缺少 --url')
  process.exit(2)
}
const width = Number(args.get('width') ?? 1280)
const height = Number(args.get('height') ?? 900)
const mobile = args.has('mobile')
const full = args.has('full')
const theme = args.get('theme')
const out = args.get('out') ?? '/tmp/site-shot.png'

/** 找浏览器：--browser → CHROME → Playwright 缓存里的 chromium */
function findBrowser() {
  if (args.get('browser')) return args.get('browser')
  if (process.env.CHROME) return process.env.CHROME
  const roots = [
    process.env.PLAYWRIGHT_BROWSERS_PATH,
    join(process.env.HOME ?? '', '.cache/ms-playwright'),
    '/tmp/pw-browsers',
  ].filter(Boolean)
  for (const root of roots) {
    if (!existsSync(root)) continue
    for (const dir of readdirSync(root)) {
      if (!dir.startsWith('chromium')) continue
      for (const rel of ['chrome-linux64/chrome', 'chrome-linux/chrome']) {
        const p = join(root, dir, rel)
        if (existsSync(p)) return p
      }
    }
  }
  return undefined
}

const executablePath = findBrowser()
if (!executablePath) {
  console.error('找不到 Chromium：设置 CHROME=... 或 PLAYWRIGHT_BROWSERS_PATH=...，或先跑 playwright install chromium')
  process.exit(2)
}

const browser = await chromium.launch({
  executablePath,
  args: ['--disable-gpu', '--hide-scrollbars'],
})
try {
  const context = await browser.newContext({
    viewport: { width, height },
    deviceScaleFactor: mobile ? 2 : 1,
    isMobile: mobile,
    hasTouch: mobile,
  })
  const page = await context.newPage()
  const sep = url.includes('?') ? '&' : '?'
  const finalUrl = theme === undefined ? url : `${url}${sep}theme=${theme}&reveal=off`
  await page.goto(finalUrl, { waitUntil: 'networkidle' })
  await page.waitForTimeout(400)
  await page.screenshot({ path: out, fullPage: full })
  console.log(`${out} (${width}x${full ? 'full' : height}${mobile ? ' mobile' : ''})`)
} finally {
  await browser.close()
}
