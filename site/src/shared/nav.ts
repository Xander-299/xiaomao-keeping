/** 导航：给当前页加 aria-current；页脚年份；移动端菜单（点击后收起）。 */
export function initNav(): void {
  const here = location.pathname.replace(/\/index\.html$/, '/').replace(/\.html$/, '')
  document.querySelectorAll<HTMLAnchorElement>('.nav a[data-nav]').forEach((a) => {
    const target = (a.getAttribute('href') ?? '').replace(/\/$/, '')
    const normalized = (target || '/').replace(/\.html$/, '')
    if (normalized === (here.replace(/\/$/, '') || '/')) {
      a.setAttribute('aria-current', 'page')
    }
  })

  const year = document.querySelector<HTMLElement>('[data-year]')
  if (year) year.textContent = String(new Date().getFullYear())
}
