/** 滚动揭示：只在支持 IntersectionObserver 且未要求减少动效时启用。 */
export function initReveal(): void {
  const reduce = window.matchMedia('(prefers-reduced-motion: reduce)')
  // 截图/验收用：?reveal=off 直接不隐藏内容（无 JS 滚动时也能拍全页）
  if (reduce.matches || !('IntersectionObserver' in window)) return
  if (new URLSearchParams(location.search).get('reveal') === 'off') return

  const groups = [
    '.sec-head',
    '.card',
    '.shots figure',
    '.stat',
    '.pts > li',
    '.demo',
    '.panel',
  ]
  const els: HTMLElement[] = []
  for (const sel of groups) {
    document.querySelectorAll<HTMLElement>(sel).forEach((el) => els.push(el))
  }
  if (!els.length) return

  els.forEach((el, i) => {
    el.classList.add('rv')
    el.style.setProperty('--rv-delay', `${Math.min(i % 6, 5) * 40}ms`)
  })

  const io = new IntersectionObserver(
    (entries) => {
      for (const entry of entries) {
        if (!entry.isIntersecting) continue
        entry.target.classList.add('rv-in')
        io.unobserve(entry.target)
      }
    },
    { rootMargin: '0px 0px -8% 0px', threshold: 0.08 },
  )
  els.forEach((el) => io.observe(el))

  // 首屏元素立刻入场，不等滚动
  document.querySelectorAll<HTMLElement>('.hero > *').forEach((el, i) => {
    el.classList.add('rv')
    el.style.setProperty('--rv-delay', `${i * 70}ms`)
    requestAnimationFrame(() => el.classList.add('rv-in'))
  })
}
