/**
 * 「实际界面」3D coverflow：
 *   - 桌面 5 张可见（中 1 + 两侧各 2），手机 3 张（中 1 + 两侧各 1）
 *   - 4 秒自动轮播；悬停 / 键盘聚焦 / 切到其他标签页暂停；prefers-reduced-motion 不自动播
 *   - 点侧卡、左右箭头、键盘 ← → 都可翻
 *   - 点中心卡打开大图（Esc 关闭、左右切换、焦点困在弹层）
 */

const AUTOPLAY_MS = 4000

type DeckCard = {
  el: HTMLElement
  img: HTMLImageElement
  label: string
  shot: string
}

const clamp = (v: number, min: number, max: number) => Math.min(max, Math.max(min, v))

export function initDeck(): void {
  const deck = document.querySelector<HTMLElement>('[data-deck]')
  if (!deck) return

  const cards: DeckCard[] = [...deck.querySelectorAll<HTMLElement>('.deck-card')].map((el) => ({
    el,
    img: el.querySelector('img') as HTMLImageElement,
    label: el.dataset.label ?? '',
    shot: el.dataset.shot ?? '',
  }))
  if (!cards.length) return

  const dotsHost = document.querySelector<HTMLElement>('[data-deck-dots]')
  const caption = document.querySelector<HTMLElement>('[data-deck-caption]')
  const prev = document.querySelector<HTMLButtonElement>('[data-deck-prev]')
  const next = document.querySelector<HTMLButtonElement>('[data-deck-next]')

  let index = 0
  let paused = false
  let timer = 0
  const reduce = window.matchMedia('(prefers-reduced-motion: reduce)')

  const layout = () => {
    const width = deck.clientWidth || 900
    const mobile = width < 640
    const visible = mobile ? 1 : 2
    const vw = document.documentElement.clientWidth
    const cardWidth = mobile ? Math.min(vw * 0.78, width) : 240
    const step = mobile ? cardWidth * 0.82 : 236
    const depth = mobile ? 90 : 120
    const angle = mobile ? 20 : 22
    deck.style.height = `${Math.round(cardWidth * 2.16)}px`

    const half = cards.length / 2
    cards.forEach((card, i) => {
      let offset = i - index
      if (offset > half) offset -= cards.length
      if (offset < -half) offset += cards.length
      const abs = Math.abs(offset)
      const hidden = abs > visible
      card.el.style.transform = hidden
        ? `translateX(${offset * step}px) translateZ(-${depth * (visible + 1)}px) rotateY(${-angle}deg) scale(0.7)`
        : `translateX(${offset * step}px) translateZ(-${depth * abs}px) rotateY(${-angle * offset}deg) scale(${1 - abs * 0.05})`
      card.el.style.opacity = hidden ? '0' : String(1 - abs * 0.15)
      card.el.style.zIndex = String(10 - abs)
      card.el.style.pointerEvents = hidden ? 'none' : 'auto'
      card.el.classList.toggle('is-center', offset === 0)
      card.el.setAttribute('aria-hidden', hidden ? 'true' : 'false')
      card.el.tabIndex = hidden ? -1 : 0
    })

    if (caption) caption.textContent = cards[index].label
    if (dotsHost) {
      dotsHost.querySelectorAll<HTMLButtonElement>('button').forEach((dot, i) => {
        dot.classList.toggle('is-on', i === index)
        dot.setAttribute('aria-current', i === index ? 'true' : 'false')
      })
    }
  }

  const go = (i: number) => {
    index = (i + cards.length) % cards.length
    layout()
  }

  const stop = () => {
    if (timer) window.clearInterval(timer)
    timer = 0
  }
  const start = () => {
    stop()
    if (paused || reduce.matches) return
    timer = window.setInterval(() => go(index + 1), AUTOPLAY_MS)
  }

  // 进度点
  if (dotsHost) {
    dotsHost.innerHTML = cards
      .map(
        (c, i) =>
          `<button type="button" data-dot="${i}" aria-label="看第 ${i + 1} 张：${c.label}"></button>`,
      )
      .join('')
    dotsHost.querySelectorAll<HTMLButtonElement>('button').forEach((dot) => {
      dot.addEventListener('click', () => {
        go(Number(dot.dataset.dot))
        start()
      })
    })
  }

  // 卡片点击：中心打开大图，侧卡抽到中心
  cards.forEach((card, i) => {
    card.el.addEventListener('keydown', (e) => {
      if (e.key !== 'Enter' && e.key !== ' ') return
      e.preventDefault()
      if (i === index) openLightbox(i)
      else {
        go(i)
        start()
      }
    })
  })

  prev?.addEventListener('click', () => {
    go(index - 1)
    start()
  })
  next?.addEventListener('click', () => {
    go(index + 1)
    start()
  })

  // 点击：选离点击位置最近的卡（3D 投影后卡片的可点区域比 bbox 小，
  // 按中心点判会比依赖 hit-test 稳）；点到当前卡 = 看大图
  deck.addEventListener('click', (e) => {
    const x = e.clientX
    let best = index
    let bestDist = Infinity
    cards.forEach((c, i) => {
      const r = c.el.getBoundingClientRect()
      const d = Math.abs(r.left + r.width / 2 - x)
      if (d < bestDist) {
        bestDist = d
        best = i
      }
    })
    if (best === index) openLightbox(index)
    else {
      go(best)
      start()
    }
  })

  deck.addEventListener('keydown', (e) => {
    if (e.key === 'ArrowLeft') {
      e.preventDefault()
      go(index - 1)
      start()
    } else if (e.key === 'ArrowRight') {
      e.preventDefault()
      go(index + 1)
      start()
    }
  })

  // 暂停规则
  const pause = () => {
    paused = true
    stop()
  }
  const resume = () => {
    paused = false
    start()
  }
  deck.addEventListener('pointerenter', pause)
  deck.addEventListener('pointerleave', resume)
  deck.addEventListener('focusin', pause)
  deck.addEventListener('focusout', () => {
    if (!deck.contains(document.activeElement)) resume()
  })
  document.addEventListener('visibilitychange', () => {
    paused = document.hidden
    if (paused) stop()
    else start()
  })
  reduce.addEventListener('change', start)

  // ── 大图 ──────────────────────────────────────────────
  const box = document.querySelector<HTMLElement>('[data-lightbox]')
  const lbImg = document.querySelector<HTMLImageElement>('[data-lightbox-img]')
  const lbCap = document.querySelector<HTMLElement>('[data-lb-cap]')
  const lbClose = document.querySelector<HTMLButtonElement>('[data-lb-close]')
  const lbPrev = document.querySelector<HTMLButtonElement>('[data-lb-prev]')
  const lbNext = document.querySelector<HTMLButtonElement>('[data-lb-next]')
  let lastFocus: HTMLElement | null = null

  const paintLightbox = () => {
    const card = cards[index]
    if (!lbImg) return
    lbImg.dataset.shot = card.shot
    const theme = document.documentElement.getAttribute('data-theme') === 'dark' ? 'dark' : 'light'
    lbImg.src = `/shots/${card.shot}-${theme}.jpg`
    lbImg.alt = card.label
    if (lbCap) lbCap.textContent = card.label
  }

  function openLightbox(i: number) {
    index = i
    layout()
    if (!box) return
    lastFocus = document.activeElement as HTMLElement
    paintLightbox()
    box.hidden = false
    paused = true
    stop()
    document.body.style.overflow = 'hidden'
    lbClose?.focus()
  }

  const closeLightbox = () => {
    if (!box || box.hidden) return
    box.hidden = true
    document.body.style.overflow = ''
    lastFocus?.focus()
    paused = false
    start()
  }

  lbClose?.addEventListener('click', closeLightbox)
  box?.addEventListener('click', (e) => {
    if (e.target === box) closeLightbox()
  })
  lbPrev?.addEventListener('click', () => {
    index = (index - 1 + cards.length) % cards.length
    paintLightbox()
  })
  lbNext?.addEventListener('click', () => {
    index = (index + 1) % cards.length
    paintLightbox()
  })

  document.addEventListener('keydown', (e) => {
    if (!box || box.hidden) return
    if (e.key === 'Escape') closeLightbox()
    else if (e.key === 'ArrowLeft') lbPrev?.click()
    else if (e.key === 'ArrowRight') lbNext?.click()
    else if (e.key === 'Tab') {
      const focusables = [lbClose, lbPrev, lbNext].filter(Boolean) as HTMLElement[]
      const active = document.activeElement
      const pos = focusables.indexOf(active as HTMLElement)
      e.preventDefault()
      const nextPos = (pos + (e.shiftKey ? -1 : 1) + focusables.length) % focusables.length
      focusables[nextPos].focus()
    }
  })

  layout()
  start()
  window.addEventListener('resize', () => {
    index = clamp(index, 0, cards.length - 1)
    layout()
  })
}
