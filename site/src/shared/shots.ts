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


/** 截图轨道：桌面箭头翻页；触屏原生横滑。 */
export function initShotsScroller(): void {
  const track = document.querySelector<HTMLElement>('[data-shots-track]')
  if (!track) return
  const prev = document.querySelector<HTMLButtonElement>('[data-shots-prev]')
  const next = document.querySelector<HTMLButtonElement>('[data-shots-next]')
  const step = () => {
    const fig = track.querySelector('figure')
    const w = fig?.getBoundingClientRect().width ?? 240
    return w + 16
  }
  const sync = () => {
    if (!prev || !next) return
    prev.disabled = track.scrollLeft <= 4
    next.disabled = track.scrollLeft + track.clientWidth >= track.scrollWidth - 4
  }
  prev?.addEventListener('click', () => track.scrollBy({ left: -step(), behavior: 'smooth' }))
  next?.addEventListener('click', () => track.scrollBy({ left: step(), behavior: 'smooth' }))
  track.addEventListener('scroll', sync, { passive: true })
  window.addEventListener('resize', sync)
  sync()
}
