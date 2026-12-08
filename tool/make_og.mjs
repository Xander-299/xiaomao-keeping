#!/usr/bin/env node
/**
 * 生成 1200×630 的分享图（og.png），产物直接进 site/public/。
 *
 * 只在改版/换主视觉时手动跑一次；CI 不依赖浏览器。
 * 用法：PLAYWRIGHT_BROWSERS_PATH=... node tool/make_og.mjs
 */
import { createRequire } from 'node:module'
import { dirname, join } from 'node:path'
import { fileURLToPath } from 'node:url'
import { readFileSync } from 'node:fs'

const ROOT = join(dirname(fileURLToPath(import.meta.url)), '..')
const { chromium } = createRequire(join(ROOT, 'site/package.json'))('playwright-core')

const stats = JSON.parse(readFileSync(join(ROOT, 'site/src/generated/stats.json'), 'utf8'))
const shotPath = join(ROOT, 'site/public/shots/home-light.jpg')
// 内联成 data URI：Playwright 的 about:blank 页面不允许读 file://，否则手机图会是一块黑
const shot = `data:image/jpeg;base64,${readFileSync(shotPath).toString('base64')}`

const html = `<!doctype html><html lang="zh-CN"><meta charset="utf-8">
<style>
  *{box-sizing:border-box}
  body{
    margin:0;width:1200px;height:630px;background:#FFF7EA;color:#2A2A35;
    font-family:-apple-system,"PingFang SC","Noto Sans CJK SC","Microsoft YaHei",sans-serif;
    display:grid;grid-template-columns:1.15fr .85fr;align-items:center;
    padding:56px 64px;gap:40px;position:relative;overflow:hidden;
  }
  .badge{display:inline-flex;align-items:center;gap:8px;font-size:20px;font-weight:800;
    background:#FFF1D4;color:#4A3103;border:3px solid #2A2A35;border-radius:999px;padding:8px 18px;
    box-shadow:0 3px 0 #2A2A35}
  h1{font-size:58px;line-height:1.2;margin:20px 0 18px;letter-spacing:-2px;font-weight:900}
  h1 em{font-style:normal;background:linear-gradient(transparent 64%,#FFB627 64% 92%,transparent 92%)}
  p{font-size:22px;color:#6C6C7C;margin:0;line-height:1.6}
  .meta{margin-top:26px;display:flex;gap:10px;font-size:17px;font-weight:700;color:#6C6C7C}
  .meta span{background:#FFFCF6;border:2px solid #F0E7D8;border-radius:999px;padding:5px 14px}
  .phone{justify-self:center;background:#2A2A35;border:4px solid #2A2A35;border-radius:34px;
    padding:7px;box-shadow:0 10px 0 #2A2A35;width:284px;max-height:560px;overflow:hidden;align-self:start;margin-top:26px}
  .phone img{display:block;width:100%;border-radius:28px}
  .dot{position:absolute;right:-70px;bottom:-90px;width:280px;height:280px;border-radius:50%;
    background:#FFF1D4;opacity:.7}
</style>
<div>
  <div class="badge">本地优先 · Android · Flutter</div>
  <h1>账本默认留在<br><em>自己手机里</em></h1>
  <p>不登录也能用，云同步可选自托管；端上 OCR 与自动记账全部在本地完成。</p>
  <div class="meta"><span>v${stats.version}</span><span>${stats.tests ?? stats.testCases} 个测试用例</span><span>${stats.tags} 个版本</span></div>
</div>
<div class="phone"><img src="${shot}" alt=""></div>
<div class="dot"></div>
</html>`

const executablePath =
  process.argv.find((a) => a.startsWith('--browser='))?.split('=')[1] ??
  process.env.CHROME ??
  join(process.env.PLAYWRIGHT_BROWSERS_PATH ?? '/tmp/pw-browsers', 'chromium-1255/chrome-linux64/chrome')

const browser = await chromium.launch({ executablePath, args: ['--disable-gpu'] })
try {
  const page = await browser.newPage({ viewport: { width: 1200, height: 630 }, deviceScaleFactor: 1 })
  await page.setContent(html, { waitUntil: 'networkidle' })
  await page.waitForTimeout(300)
  const out = join(ROOT, 'site/public/og.png')
  await page.screenshot({ path: out })
  console.log(out)
} finally {
  await browser.close()
}
