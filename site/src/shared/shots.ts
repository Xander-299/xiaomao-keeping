/**
 * 截图跟随主题：<img data-shot="home"> 会在切主题时换成 shots/home-<theme>.jpg。
 * 找不到该主题的图就回退浅色（与旧页同口径）。
 */
export function initShots(): void {
  const apply = (theme: string) => {
    document.querySelectorAll<HTMLImageElement>('img[data-shot]').forEach((img) => {
      const shot = img.dataset.shot
      if (!shot) return
      const t = theme === 'dark' ? 'dark' : 'light'
      const src = `/shots/${shot}-${t}.jpg`
      img.onerror = () => {
        if (t !== 'light') {
          img.onerror = null
          img.src = `/shots/${shot}-light.jpg`
        }
      }
      if (!img.src.endsWith(src)) img.src = src
    })
  }
  apply(document.documentElement.getAttribute('data-theme') ?? 'light')
  window.addEventListener('themechange', (e) => {
    apply((e as CustomEvent<string>).detail)
  })
}
