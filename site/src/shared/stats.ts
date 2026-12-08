import stats from '../generated/stats.json'

/**
 * 把构建期统计值写进页面：<b data-stat="dartFiles"></b>。
 * 数字由 tool/site_stats.mjs 生成，页面里不写死。
 */
export function initStats(): void {
  const data = stats as Record<string, string | number>

  document.querySelectorAll<HTMLElement>('[data-stat]').forEach((el) => {
    const key = el.dataset.stat ?? ''
    const value = data[key]
    if (value === undefined) return
    el.textContent = String(value)
  })

  document.querySelectorAll<HTMLElement>('[data-stat-link]').forEach((el) => {
    const key = el.dataset.statLink ?? ''
    const value = data[key]
    if (value !== undefined) el.setAttribute('href', String(value))
  })

  // 版本号有多处（下载区、页脚、APK 链接），统一替换 {version} 占位
  const version = String(data.version ?? '')
  document.querySelectorAll<HTMLAnchorElement>('a[data-version-href]').forEach((a) => {
    const raw = a.getAttribute('href') ?? ''
    if (raw.includes('{version}')) a.setAttribute('href', raw.split('{version}').join(version))
  })
  document.querySelectorAll<HTMLElement>('[data-version]').forEach((el) => {
    el.textContent = el.textContent?.replace('{version}', version) ?? ''
  })
}
