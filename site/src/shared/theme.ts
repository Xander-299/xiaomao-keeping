/** 主题：默认跟随系统，手动切过就记住；与旧页共用同一个 localStorage 键。 */
const KEY = 'xm-site-theme'

export function initTheme(): void {
  const root = document.documentElement
  const btn = document.querySelector<HTMLButtonElement>('#theme-toggle')
  const mq = window.matchMedia('(prefers-color-scheme: dark)')
  // 截图/验收用：?theme=light|dark 强制主题（不写 localStorage）
  const forced = new URLSearchParams(location.search).get('theme')

  const apply = (theme: 'light' | 'dark') => {
    root.setAttribute('data-theme', theme)
    window.dispatchEvent(new CustomEvent('themechange', { detail: theme }))
    if (btn) {
      btn.setAttribute('aria-pressed', theme === 'dark' ? 'true' : 'false')
      btn.setAttribute('aria-label', theme === 'dark' ? '切到浅色主题' : '切到深色主题')
    }
  }

  let saved: string | null = null
  try {
    saved = localStorage.getItem(KEY)
  } catch {
    /* 隐私模式忽略 */
  }
  apply(
    forced === 'light' || forced === 'dark'
      ? forced
      : saved === 'dark' || saved === 'light'
        ? saved
        : mq.matches
          ? 'dark'
          : 'light',
  )

  btn?.addEventListener('click', () => {
    const next = root.getAttribute('data-theme') === 'dark' ? 'light' : 'dark'
    apply(next)
    try {
      localStorage.setItem(KEY, next)
    } catch {
      /* 忽略 */
    }
  })

  mq.addEventListener('change', (e) => {
    let s: string | null = null
    try {
      s = localStorage.getItem(KEY)
    } catch {
      /* 忽略 */
    }
    if (!s) apply(e.matches ? 'dark' : 'light')
  })
}
