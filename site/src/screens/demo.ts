/**
 * 四屏「可交互 SVG」演示：首页 / 记一笔 / 日历 / 统计。
 *
 * 为什么手写 SVG 而不是截图：矢量在任意 DPI 都清晰、颜色跟着主题令牌走、
 * 还能把「点一下会发生什么」真的演示出来（切屏 / 选中 / 翻月 / 切收支）。
 *
 * 约束：
 *   - 每个可点元素都是 role="button" + tabindex=0，Enter/Space 等价点击；
 *   - 状态只改 SVG 内部节点，不重绘整屏；
 *   - 不引任何图表/动画库。
 */

const COLORS = {
  ink: 'var(--ink)',
  ink2: 'var(--ink2)',
  ink3: 'var(--ink3)',
  paper: 'var(--paper)',
  canvas: 'var(--canvas)',
  canvas2: 'var(--canvas2)',
  brand: 'var(--brand)',
  brandDeep: 'var(--brand-deep)',
  brandTint: 'var(--brand-tint)',
  brandInk: 'var(--brand-ink)',
  onBrand: 'var(--on-brand)',
  line: 'var(--line)',
  red: 'var(--red)',
  redTint: 'var(--red-tint)',
  green: 'var(--green)',
  greenTint: 'var(--green-tint)',
  blueTint: 'var(--blue-tint)',
  purpleTint: 'var(--purple-tint)',
} as const

const esc = (s: string) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')

type TextOpts = {
  size?: number
  weight?: number
  fill?: string
  anchor?: 'start' | 'middle' | 'end'
  opacity?: number
  spacing?: number
}

const t = (x: number, y: number, s: string, o: TextOpts = {}) =>
  `<text x="${x}" y="${y}" font-size="${o.size ?? 16}" font-weight="${o.weight ?? 700}" fill="${o.fill ?? COLORS.ink}"${
    o.anchor ? ` text-anchor="${o.anchor}"` : ''
  }${o.opacity != null ? ` opacity="${o.opacity}"` : ''}${
    o.spacing ? ` letter-spacing="${o.spacing}"` : ''
  }>${esc(s)}</text>`

const rect = (
  x: number,
  y: number,
  w: number,
  h: number,
  r: number,
  fill: string,
  stroke?: string,
  sw = 2,
) =>
  `<rect x="${x}" y="${y}" width="${w}" height="${h}" rx="${r}" fill="${fill}"${
    stroke ? ` stroke="${stroke}" stroke-width="${sw}"` : ''
  }/>`

const ICONS: Record<string, string> = {
  search: '<circle cx="11" cy="11" r="6.5"/><path d="M16 16l4.5 4.5"/>',
  chart: '<path d="M4 20V4"/><path d="M4 20h16"/><path d="M8 16v-4M12.5 16V9M17 16v-7"/>',
  stats: '<circle cx="12" cy="12" r="8"/><path d="M12 12V4"/><path d="M12 12l5 4"/>',
  searchList: '<path d="M5 7h14M5 12h9M5 17h6"/>',
  plus: '<path d="M12 5v14M5 12h14"/>',
  home: '<path d="M4 11l8-6 8 6v8a1 1 0 0 1-1 1h-4v-6H9v6H5a1 1 0 0 1-1-1z"/>',
  calendar: '<rect x="3.5" y="5" width="17" height="15" rx="2"/><path d="M3.5 9.5h17M8 3.5v3M16 3.5v3"/>',
  wallet: '<rect x="3.5" y="6" width="17" height="13" rx="3"/><path d="M16 12h.01"/>',
  user: '<circle cx="12" cy="8" r="3.5"/><path d="M5 20c1.5-3.5 4-5 7-5s5.5 1.5 7 5"/>',
  back: '<path d="M14 5l-7 7 7 7"/>',
  chevron: '<path d="M9 5l7 7-7 7"/>',
  food: '<path d="M6 4v8a2 2 0 0 0 4 0V4"/><path d="M8 12v8"/><path d="M16 4c-1.5 1.5-2 3.5-2 6h3v10"/>',
  bus: '<rect x="5" y="4" width="14" height="14" rx="3"/><path d="M5 11h14M8 18v2M16 18v2"/>',
  cart: '<path d="M4 5h2l2 10h9l2-7H7"/><circle cx="9" cy="19" r="1"/><circle cx="16" cy="19" r="1"/>',
  coffee: '<path d="M5 8h11v7a4 4 0 0 1-4 4H9a4 4 0 0 1-4-4z"/><path d="M16 9h2a2.5 2.5 0 0 1 0 5h-2"/>',
  bag: '<path d="M5 8h14l-1 12H6z"/><path d="M9 8a3 3 0 0 1 6 0"/>',
}

const icon = (name: string, x: number, y: number, size = 22, color: string = COLORS.ink) => {
  const body = ICONS[name] ?? ICONS.search
  return `<g transform="translate(${x},${y}) scale(${size / 24})" fill="none" stroke="${color}" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round">${body}</g>`
}

const tabItem = (key: string, cx: number, label: string, ic: string, active: string) => {
  const disabled = key === 'assets' || key === 'mine'
  const color = disabled || active !== key ? COLORS.ink3 : COLORS.ink
  return `<g class="demo-tab${disabled ? ' is-disabled' : ''}" data-tab="${key}" role="button" tabindex="0"
      aria-label="${label}${disabled ? '（演示未包含）' : ''}"${disabled ? ' aria-disabled="true"' : ''}>
      <rect x="${cx - 30}" y="1082" width="60" height="78" fill="transparent"/>
      ${icon(ic, cx - 11, 1108, 22, color)}
      ${t(cx, 1152, label, { size: 11, fill: color, anchor: 'middle' })}
      ${active === key ? `<rect x="${cx - 14}" y="1132" width="28" height="4" rx="2" fill="${COLORS.brand}"/>` : ''}
    </g>`
}

const navBar = (active: 'home' | 'calendar') => `
    <g class="demo-nav">
      ${rect(0, 1076, 540, 94, 0, COLORS.paper)}
      <path d="M0 1076h540" stroke="${COLORS.ink}" stroke-width="2"/>
      <g class="demo-tab" data-tab="record" role="button" tabindex="0" aria-label="记一笔">
        <rect x="236" y="1078" width="68" height="86" fill="transparent"/>
        <circle cx="270" cy="1092" r="30" fill="${COLORS.brand}" stroke="${COLORS.ink}" stroke-width="2.5"/>
        ${icon('plus', 258, 1080, 24, COLORS.onBrand)}
        ${t(270, 1152, '记一笔', { size: 11, fill: COLORS.ink3, anchor: 'middle' })}
      </g>
      ${tabItem('home', 55, '首页', 'home', active)}
      ${tabItem('calendar', 169, '日历', 'calendar', active)}
      ${tabItem('assets', 383, '资产', 'wallet', active)}
      ${tabItem('mine', 497, '我的', 'user', active)}
    </g>`

const svg = (inner: string, label: string) =>
  `<svg viewBox="0 0 540 1170" role="img" aria-label="${esc(label)}" class="screen-svg" preserveAspectRatio="xMidYMid meet">${inner}</svg>`

/* ───────────────────────── 首页 ───────────────────────── */

const homeRows = [
  { day: '昨天', name: '其他 · 微信支付', amount: '-10.31', color: COLORS.redTint, icon: 'cart' },
  { day: '11月21日', name: '餐饮 · 美团', amount: '-11.50', color: COLORS.redTint, icon: 'food' },
  { day: '11月20日', name: '其他 · 微信支付', amount: '-7.20', color: COLORS.redTint, icon: 'cart' },
  { day: '11月18日', name: '餐饮 · 食堂', amount: '-12.00', color: COLORS.redTint, icon: 'food' },
]

export const homeSvg = () =>
  svg(
    `
    ${rect(0, 0, 540, 1170, 0, COLORS.canvas2)}
    ${t(28, 44, '11:08', { size: 13, fill: COLORS.ink3 })}
    ${t(512, 44, '⌁ ▮ 100%', { size: 12, fill: COLORS.ink3, anchor: 'end' })}

    ${t(28, 96, '默认账本', { size: 24, weight: 900 })}
    <g class="demo-hit" data-action="books" role="button" tabindex="0" aria-label="切换账本">
      ${icon('chevron', 150, 80, 14)}
    </g>
    ${icon('search', 366, 78, 22, COLORS.ink2)}
    ${icon('chart', 420, 78, 22, COLORS.ink2)}
    <g data-tab="stats" role="button" tabindex="0" aria-label="统计">
      <rect x="456" y="62" width="44" height="44" rx="12" fill="transparent"/>
      ${icon('stats', 468, 76, 22, COLORS.ink2)}
    </g>

    ${rect(24, 120, 492, 232, 26, COLORS.brand)}
    ${t(50, 162, '11月 · 支出', { size: 15, fill: COLORS.onBrand, opacity: 0.75 })}
    ${t(50, 232, '¥ 441.19', { size: 54, weight: 900, fill: COLORS.onBrand, spacing: -1 })}
    ${rect(50, 258, 116, 34, 17, 'rgba(0,0,0,.10)')}
    ${t(64, 280, '收入 0.01', { size: 13, fill: COLORS.onBrand })}
    ${rect(178, 258, 140, 34, 17, 'rgba(0,0,0,.10)')}
    ${t(192, 280, '结余 -441.18', { size: 13, fill: COLORS.onBrand })}
    <circle cx="452" cy="214" r="56" fill="none" stroke="rgba(255,255,255,.45)" stroke-width="12"/>
    <circle cx="452" cy="214" r="56" fill="none" stroke="${COLORS.onBrand}" stroke-width="12"
      stroke-dasharray="18 334" stroke-linecap="round" transform="rotate(-90 452 214)"/>
    ${t(452, 220, '441.19', { size: 13, weight: 800, fill: COLORS.onBrand, anchor: 'middle' })}

    ${rect(24, 372, 492, 54, 16, COLORS.paper, COLORS.ink, 2)}
    ${t(46, 406, '设本月预算', { size: 14, fill: COLORS.ink2 })}
    ${t(492, 406, '›', { size: 18, fill: COLORS.ink3, anchor: 'end' })}

    ${rect(24, 440, 238, 54, 16, COLORS.paper, COLORS.ink, 2)}
    ${t(44, 474, '记一笔 / 问一句', { size: 14 })}
    ${rect(274, 440, 242, 54, 16, COLORS.brandTint, COLORS.ink, 2)}
    ${t(294, 474, '本月还剩多少', { size: 14, fill: COLORS.brandInk })}

    ${t(26, 546, '本月账单', { size: 20, weight: 900 })}
    ${t(514, 546, '全部账单 ›', { size: 12, fill: COLORS.ink3, anchor: 'end' })}

    ${homeRows
      .map(
        (r, i) => `
      <g class="demo-row" data-row="${i}" role="button" tabindex="0" aria-label="${esc(r.name)} ${r.amount}">
        ${rect(24, 566 + i * 96, 492, 84, 18, COLORS.paper, COLORS.ink, 2)}
        ${t(44, 596 + i * 96, r.day, { size: 11, fill: COLORS.ink3 })}
        <circle cx="66" cy="${620 + i * 96}" r="17" fill="${r.color}"/>
        ${icon(r.icon, 54, 608 + i * 96, 22, COLORS.ink)}
        ${t(96, 626 + i * 96, r.name, { size: 15 })}
        ${t(496, 626 + i * 96, `¥ ${r.amount.replace('-', '')}`, { size: 16, weight: 800, fill: COLORS.red, anchor: 'end' })}
        <g class="demo-actions">
          ${rect(330, 596 + i * 96, 74, 28, 14, COLORS.brandTint, COLORS.ink, 1.5)}
          ${t(367, 615 + i * 96, '编辑', { size: 12, fill: COLORS.brandInk, anchor: 'middle' })}
          ${rect(414, 596 + i * 96, 74, 28, 14, COLORS.redTint, COLORS.ink, 1.5)}
          ${t(451, 615 + i * 96, '删除', { size: 12, fill: COLORS.red, anchor: 'middle' })}
        </g>
      </g>`,
      )
      .join('')}

    ${navBar('home')}`,
    '小耄记账首页：月支出、预算、本月流水',
  )

/* ───────────────────────── 记一笔 ───────────────────────── */

const CATS = [
  { name: '餐饮', icon: 'food' },
  { name: '交通', icon: 'bus' },
  { name: '购物', icon: 'cart' },
  { name: '咖啡', icon: 'coffee' },
  { name: '其他', icon: 'bag' },
  { name: '工资', icon: 'wallet' },
  { name: '奖金', icon: 'stats' },
  { name: '理财', icon: 'chart' },
  { name: '兼职', icon: 'user' },
  { name: '其他', icon: 'bag' },
]

const KEYS = ['7', '8', '9', '⌫', '4', '5', '6', '−', '1', '2', '3', '+', '.', '0', '×', '÷']

export const recordSvg = () =>
  svg(
    `
    ${rect(0, 0, 540, 1170, 0, COLORS.canvas2)}
    <g data-tab="home" role="button" tabindex="0" aria-label="返回">
      <rect x="12" y="22" width="44" height="44" rx="12" fill="transparent"/>
      ${icon('back', 24, 34, 24)}
    </g>
    ${t(270, 52, '记一笔' , { size: 19, weight: 900, anchor: 'middle' })}
    <g data-tab="save" role="button" tabindex="0" aria-label="保存">
      <rect x="468" y="26" width="62" height="40" rx="10" fill="transparent"/>
      ${t(516, 52, '保存', { size: 14, fill: COLORS.brandDeep, anchor: 'end' })}
    </g>

    ${rect(24, 84, 236, 44, 22, COLORS.brand, COLORS.ink, 2)}
    ${t(142, 112, '支出', { size: 15, weight: 800, fill: COLORS.onBrand, anchor: 'middle' })}
    ${rect(280, 84, 236, 44, 22, COLORS.paper, COLORS.ink, 2)}
    ${t(398, 112, '收入', { size: 15, weight: 800, fill: COLORS.ink2, anchor: 'middle' })}

    ${CATS.map((c, i) => {
      const col = i % 5
      const row = Math.floor(i / 5)
      const x = 26 + col * 98
      const y = 152 + row * 108
      return `
        <g class="demo-cat" data-cat="${i}" role="button" tabindex="0" aria-label="${esc(c.name)}">
          <rect x="${x}" y="${y}" width="86" height="52" rx="16" fill="${COLORS.paper}" stroke="${COLORS.ink}" stroke-width="2"/>
          ${icon(c.icon, x + 26, y + 12, 26, COLORS.ink)}
          ${t(x + 43, y + 82, c.name, { size: 13, fill: COLORS.ink2, anchor: 'middle' })}
        </g>`
    }).join('')}

    <g class="demo-subs">
      ${['早餐', '午餐', '晚餐', '夜宵', '水果']
        .map(
          (s, i) =>
            `${rect(26 + i * 98, 372, 86, 32, 16, i === 0 ? COLORS.brandTint : COLORS.paper, COLORS.ink, 1.5)}
             ${t(69 + i * 98, 393, s, { size: 12, fill: i === 0 ? COLORS.brandInk : COLORS.ink2, anchor: 'middle' })}`,
        )
        .join('')}
    </g>

    <text x="516" y="470" font-size="46" font-weight="900" text-anchor="end" letter-spacing="-1" fill="${COLORS.ink}">¥ <tspan data-amount>0.00</tspan></text>
    <text x="516" y="500" font-size="12" font-weight="700" text-anchor="end" fill="${COLORS.ink3}"><tspan data-hint>选分类、输金额</tspan></text>

    ${rect(24, 522, 120, 40, 20, COLORS.paper, COLORS.ink, 1.5)}
    ${t(84, 548, '12-05', { size: 12, anchor: 'middle' })}
    ${rect(154, 522, 110, 40, 20, COLORS.paper, COLORS.ink, 1.5)}
    ${t(209, 548, '现金', { size: 12, anchor: 'middle' })}
    ${rect(274, 522, 140, 40, 20, COLORS.paper, COLORS.ink, 1.5)}
    ${t(344, 548, '每月重复', { size: 12, anchor: 'middle' })}

    ${rect(24, 580, 492, 48, 16, COLORS.paper, COLORS.line, 2)}
    ${t(44, 610, '备注：早餐', { size: 13, fill: COLORS.ink3 })}

    ${KEYS.map((k, i) => {
      const col = i % 4
      const row = Math.floor(i / 4)
      const x = 24 + col * 124
      const y = 652 + row * 92
      const isOp = ['⌫', '−', '+', '×', '÷'].includes(k)
      return `<g class="demo-key" data-key="${k}" role="button" tabindex="0" aria-label="${k}">
        ${rect(x, y, 116, 78, 14, isOp ? COLORS.brandTint : COLORS.paper, COLORS.ink, 1.5)}
        ${t(x + 58, y + 49, k, { size: 22, weight: 800, fill: isOp ? COLORS.brandInk : COLORS.ink, anchor: 'middle' })}
      </g>`
    }).join('')}

    ${rect(24, 1064, 236, 66, 16, COLORS.paper, COLORS.ink, 2)}
    ${t(142, 1106, '再记', { size: 16, weight: 800, anchor: 'middle' })}
    ${rect(272, 1064, 244, 66, 16, COLORS.brand, COLORS.ink, 2.5)}
    ${t(394, 1106, '保存', { size: 16, weight: 900, fill: COLORS.onBrand, anchor: 'middle' })}`,
    '记一笔：分类宫格、表达式键盘与金额预览',
  )

/* ───────────────────────── 日历 ───────────────────────── */

const dayAmounts: Record<number, [string, string]> = {
  3: ['-10.31', 'r'],
  6: ['-33.00', 'r'],
  9: ['-10.31', 'r'],
  12: ['-10.31', 'r'],
  17: ['-26.80', 'r'],
  18: ['-10.31', 'r'],
  21: ['-11.50', 'r'],
  22: ['-48.18', 'r'],
  23: ['-11.50', 'r'],
  25: ['+0.01', 'g'],
  28: ['-7.20', 'r'],
}

export const calendarSvg = () =>
  svg(
    `
    ${rect(0, 0, 540, 1170, 0, COLORS.canvas2)}
    <text x="270" y="56" font-size="22" font-weight="900" text-anchor="middle" fill="${COLORS.ink}"><tspan data-month>2026年11月</tspan></text>
    <g class="demo-hit" data-action="prev" role="button" tabindex="0" aria-label="上个月">
      ${rect(180, 34, 30, 30, 15, COLORS.paper, COLORS.ink, 1.5)}
      ${t(195, 55, '‹', { size: 16, anchor: 'middle' })}
    </g>
    <g class="demo-hit" data-action="next" role="button" tabindex="0" aria-label="下个月">
      ${rect(330, 34, 30, 30, 15, COLORS.paper, COLORS.ink, 1.5)}
      ${t(345, 55, '›', { size: 16, anchor: 'middle' })}
    </g>

    ${['日', '一', '二', '三', '四', '五', '六']
      .map((d, i) => t(58 + i * 72, 108, d, { size: 12, fill: COLORS.ink3, anchor: 'middle' }))
      .join('')}
    <g data-days></g>

    ${rect(24, 806, 492, 54, 16, COLORS.paper, COLORS.ink, 2)}
    ${t(46, 840, '月结余 -441.18', { size: 15, weight: 800 })}
    ${t(494, 840, '日均支出 19.18', { size: 12, fill: COLORS.ink3, anchor: 'end' })}

    <g data-day-card>
      ${rect(24, 878, 492, 148, 20, COLORS.paper, COLORS.ink, 2)}
      ${t(46, 912, '今天 11月23日 · 周一', { size: 14, weight: 800 })}
      ${t(46, 946, '餐饮 · 美团  ¥ 11.50', { size: 14, fill: COLORS.ink2 })}
      ${t(46, 974, '其他 · 微信支付  ¥ 10.31', { size: 14, fill: COLORS.ink2 })}
      ${t(46, 1004, '0 笔 · 支出 ¥0.00', { size: 12, fill: COLORS.ink3 })}
    </g>

    ${navBar('calendar')}`,
    '日历：每日收支标注、长按记账、左右滑翻月',
  )

/* ───────────────────────── 统计 ───────────────────────── */

export const statsSvg = () =>
  svg(
    `
    ${rect(0, 0, 540, 1170, 0, COLORS.canvas2)}
    <g data-tab="home" role="button" tabindex="0" aria-label="返回首页">
      <rect x="12" y="22" width="44" height="44" rx="12" fill="transparent"/>
      ${icon('back', 24, 34, 24)}
    </g>
    ${t(270, 52, '统计' , { size: 19, weight: 900, anchor: 'middle' })}
    ${t(270, 108, '‹　2026年11月　›', { size: 16, weight: 800, anchor: 'middle' })}

    ${rect(24, 136, 492, 120, 20, COLORS.paper, COLORS.ink, 2)}
    ${t(52, 166, '收入', { size: 12, fill: COLORS.ink3 })}
    <text x="52" y="206" font-size="24" font-weight="900" fill="${COLORS.green}"><tspan data-income>0.01</tspan></text>
    ${t(232, 166, '支出', { size: 12, fill: COLORS.ink3 })}
    <text x="232" y="206" font-size="24" font-weight="900" fill="${COLORS.red}"><tspan data-expense>441.19</tspan></text>
    ${t(414, 166, '结余', { size: 12, fill: COLORS.ink3 })}
    ${t(414, 206, '-441.18', { size: 24, weight: 900, fill: COLORS.ink2 })}

    ${rect(24, 280, 492, 300, 20, COLORS.paper, COLORS.ink, 2)}
    ${t(46, 316, '分类占比', { size: 16, weight: 900 })}
    <g class="demo-seg is-sel" data-seg="expense" role="button" tabindex="0" aria-label="按支出统计">
      ${rect(392, 296, 50, 34, 17, COLORS.brandTint, COLORS.ink, 1.5)}
      ${t(417, 318, '支出', { size: 12, fill: COLORS.brandInk, anchor: 'middle' })}
    </g>
    <g class="demo-seg" data-seg="income" role="button" tabindex="0" aria-label="按收入统计">
      ${rect(442, 296, 50, 34, 17, COLORS.paper, COLORS.ink, 1.5)}
      ${t(467, 318, '收入', { size: 12, fill: COLORS.ink2, anchor: 'middle' })}
    </g>

    <g transform="translate(140,440)" data-donut>
      <circle r="86" fill="none" stroke="${COLORS.brandTint}" stroke-width="34"/>
      <circle r="86" fill="none" stroke="#8A6A16" stroke-width="34" stroke-dasharray="500 40"
        stroke-dashoffset="0" transform="rotate(-90)"/>
      <circle r="86" fill="none" stroke="${COLORS.red}" stroke-width="34" stroke-dasharray="27 513"
        stroke-dashoffset="-500" transform="rotate(-90)"/>
      ${t(0, -4, '441.19', { size: 20, weight: 900, anchor: 'middle' })}
      ${t(0, 22, '合计（元）', { size: 11, fill: COLORS.ink3, anchor: 'middle' })}
    </g>

    ${rect(300, 400, 14, 14, 7, COLORS.green)}
    ${t(324, 412, '其他', { size: 13 })}
    ${t(492, 412, '418.09', { size: 13, weight: 800, anchor: 'end' })}
    ${t(440, 412, '94.8%', { size: 12, fill: COLORS.ink3, anchor: 'end' })}
    ${rect(300, 446, 14, 14, 7, COLORS.red)}
    ${t(324, 458, '餐饮', { size: 13 })}
    ${t(492, 458, '23.10', { size: 13, weight: 800, anchor: 'end' })}
    ${t(440, 458, '5.2%', { size: 12, fill: COLORS.ink3, anchor: 'end' })}

    ${rect(24, 610, 492, 250, 20, COLORS.paper, COLORS.ink, 2)}
    ${t(46, 646, '近 6 个月趋势', { size: 16, weight: 900 })}
    ${rect(392, 628, 100, 26, 13, COLORS.paper, COLORS.ink, 1.5)}
    ${t(424, 646, '● 支出', { size: 11, fill: COLORS.red, anchor: 'middle' })}
    ${t(472, 646, '● 收入', { size: 11, fill: COLORS.green, anchor: 'middle' })}
    ${[
      [80, 34],
      [152, 8],
      [224, 120],
      [296, 150],
      [368, 60],
      [440, 100],
    ]
      .map(
        ([x, h], i) => `
        ${rect(x, 812 - h, 26, h, 13, COLORS.red)}
        ${rect(x, 790, 26, 4, 2, COLORS.ink)}
        ${t(x + 13, 842, ['6月', '7月', '8月', '9月', '10月', '11月'][i], { size: 11, fill: COLORS.ink3, anchor: 'middle' })}`,
      )
      .join('')}`,
    '统计：分类占比圆环与近 6 个月趋势',
  )

/* ───────────────────────── 交互 ───────────────────────── */

const onActivate = (el: Element, fn: () => void) => {
  el.addEventListener('click', fn)
  el.addEventListener('keydown', (e) => {
    const ev = e as KeyboardEvent
    if (ev.key === 'Enter' || ev.key === ' ') {
      ev.preventDefault()
      fn()
    }
  })
}

type HomeCtl = { selectRow: (i: number) => void; reset: () => void }
type RecordCtl = { selectCategory: (i: number) => void; setAmount: (v: string) => void; reset: () => void }
type CalendarCtl = { next: () => void; reset: () => void }
type StatsCtl = { setMode: (m: 'expense' | 'income') => void; reset: () => void }

const mountHome = (root: HTMLElement): HomeCtl => {
  const selectRow = (i: number) => {
    root.querySelectorAll('.demo-row').forEach((r, idx) => {
      r.classList.toggle('is-sel', idx === i)
    })
  }
  root.querySelectorAll<SVGGElement>('.demo-row').forEach((row, i) => {
    onActivate(row, () => {
      const was = row.classList.contains('is-sel')
      root.querySelectorAll('.demo-row').forEach((r) => r.classList.remove('is-sel'))
      if (!was) row.classList.add('is-sel')
    })
    row.dataset.index = String(i)
  })
  return {
    selectRow,
    reset: () => root.querySelectorAll('.demo-row').forEach((r) => r.classList.remove('is-sel')),
  }
}

const mountRecord = (root: HTMLElement): RecordCtl => {
  const amountEl = root.querySelector('[data-amount]')
  const hintEl = root.querySelector('[data-hint]')
  const subs = root.querySelector<SVGGElement>('.demo-subs')
  let amount = ''

  const render = () => {
    if (amountEl) amountEl.textContent = amount ? amount : '0.00'
    if (hintEl) hintEl.textContent = amount ? '按「保存」入账（演示）' : '选分类、输金额'
  }

  const selectCategory = (i: number) => {
    root.querySelectorAll('.demo-cat').forEach((c, idx) => c.classList.toggle('is-sel', idx === i))
    if (subs) subs.style.display = i === 0 ? 'inline' : 'none'
  }

  const setAmount = (v: string) => {
    amount = v
    render()
  }

  root.querySelectorAll<SVGGElement>('.demo-cat').forEach((cat, i) => {
    onActivate(cat, () => selectCategory(i))
  })

  root.querySelectorAll<SVGGElement>('.demo-key').forEach((key) => {
    onActivate(key, () => {
      const k = key.dataset.key ?? ''
      if (k === '⌫') amount = amount.slice(0, -1)
      else if (/^[0-9.]$/.test(k) && amount.length < 7) amount += k
      render()
    })
  })

  return {
    selectCategory,
    setAmount,
    reset: () => {
      amount = ''
      render()
      root.querySelectorAll('.demo-cat').forEach((c) => c.classList.remove('is-sel'))
      if (subs) subs.style.display = 'none'
    },
  }
}

const MONTHS: Record<number, { label: string; start: number; days: number }> = {
  10: { label: '2026年10月', start: 4, days: 31 },
  11: { label: '2026年11月', start: 0, days: 30 },
  12: { label: '2026年12月', start: 2, days: 31 },
}

const renderDays = (root: HTMLElement, month: number) => {
  const holder = root.querySelector('[data-days]')
  const label = root.querySelector('[data-month]')
  if (!holder) return
  const info = MONTHS[month] ?? MONTHS[11]
  if (label) label.textContent = info.label
  const prevDays = month === 12 ? 30 : 31
  const cells: string[] = []
  for (let i = 0; i < 42; i++) {
    const raw = i - info.start + 1
    const inMonth = raw >= 1 && raw <= info.days
    const dayLabel = raw < 1 ? prevDays + raw : raw > info.days ? raw - info.days : raw
    const col = i % 7
    const row = Math.floor(i / 7)
    const x = 22 + col * 72
    const y = 140 + row * 106
    const amt = inMonth && month === 11 ? dayAmounts[raw] : undefined
    const selected = inMonth && month === 11 && raw === 23
    cells.push(`
      <g class="demo-day${selected ? ' is-sel' : ''}" data-day="${inMonth ? raw : ''}" role="button" tabindex="0" aria-label="${info.label}${dayLabel}日">
        ${rect(x, y, 68, 96, 14, selected ? COLORS.brandTint : 'transparent', selected ? COLORS.ink : 'none', 2)}
        ${t(x + 34, y + 30, String(dayLabel), { size: 15, weight: selected ? 900 : 700, fill: inMonth ? COLORS.ink : COLORS.ink3, anchor: 'middle' })}
        ${
          amt
            ? t(x + 34, y + 56, amt[0], {
                size: 9.5,
                weight: 700,
                fill: amt[1] === 'r' ? COLORS.red : COLORS.green,
                anchor: 'middle',
              })
            : ''
        }
        ${selected ? `<circle cx="${x + 34}" cy="${y + 76}" r="5" fill="${COLORS.brand}"/>` : ''}
      </g>`)
  }
  holder.innerHTML = cells.join('')
}

const mountCalendar = (root: HTMLElement): CalendarCtl => {
  let month = 11
  renderDays(root, month)
  root.querySelectorAll<SVGGElement>('[data-action]').forEach((btn) => {
    onActivate(btn, () => {
      month = btn.dataset.action === 'next' ? Math.min(12, month + 1) : Math.max(10, month - 1)
      renderDays(root, month)
    })
  })
  return {
    next: () => {
      month = Math.min(12, month + 1)
      renderDays(root, month)
    },
    reset: () => {
      month = 11
      renderDays(root, month)
    },
  }
}

const mountStats = (root: HTMLElement): StatsCtl => {
  const donut = root.querySelector('[data-donut]')
  const income = root.querySelector('[data-income]')
  const expense = root.querySelector('[data-expense]')
  let mode: 'expense' | 'income' = 'expense'

  const paint = () => {
    if (!donut) return
    const arcs = donut.querySelectorAll('circle')
    if (arcs.length < 3) return
    if (mode === 'expense') {
      arcs[1].setAttribute('stroke', '#8A6A16')
      arcs[1].setAttribute('stroke-dasharray', '500 40')
      arcs[2].setAttribute('stroke-dasharray', '27 513')
      if (income) income.textContent = '0.01'
      if (expense) expense.textContent = '441.19'
    } else {
      arcs[1].setAttribute('stroke', COLORS.green)
      arcs[1].setAttribute('stroke-dasharray', '520 20')
      arcs[2].setAttribute('stroke-dasharray', '0 540')
      if (income) income.textContent = '520.00'
      if (expense) expense.textContent = '0.00'
    }
    root.querySelectorAll<SVGGElement>('.demo-seg').forEach((s) => {
      s.classList.toggle('is-sel', s.dataset.seg === mode)
    })
  }

  const setMode = (m: 'expense' | 'income') => {
    mode = m
    paint()
  }

  root.querySelectorAll<SVGGElement>('.demo-seg').forEach((s) => {
    onActivate(s, () => setMode(s.dataset.seg === 'income' ? 'income' : 'expense'))
  })

  return { setMode, reset: () => setMode('expense') }
}

const MOUNTS: Record<string, (root: HTMLElement) => unknown> = {
  home: mountHome,
  record: mountRecord,
  calendar: mountCalendar,
  stats: mountStats,
}

const RENDERERS: Record<string, () => string> = {
  home: homeSvg,
  record: recordSvg,
  calendar: calendarSvg,
  stats: statsSvg,
}

type View = 'home' | 'record' | 'calendar' | 'stats'

const VIEWS: View[] = ['home', 'record', 'calendar', 'stats']

type Ctls = { home: HomeCtl; record: RecordCtl; calendar: CalendarCtl; stats: StatsCtl }

type Step = { key: string; label: string; run: (ctl: Ctls) => void }

let toastTimer = 0

const toast = (_root: HTMLElement, text: string) => {
  const el = document.querySelector<HTMLElement>('[data-demo-toast]')
  if (!el) return
  el.textContent = text
  el.hidden = false
  el.classList.add('is-on')
  window.clearTimeout(toastTimer)
  toastTimer = window.setTimeout(() => {
    el.classList.remove('is-on')
    el.hidden = true
  }, 2200)
}

export function initDemo(): void {
  const root = document.querySelector<HTMLElement>('[data-demo-root]')
  if (!root) return

  const ctl = {} as Ctls
  // 四屏都挂上（隐藏的也挂），切回来状态还在
  for (const view of VIEWS) {
    const host = root.querySelector<HTMLElement>(`.demo-view[data-view="${view}"]`)
    if (!host) continue
    host.innerHTML = RENDERERS[view]()
    ctl[view] = MOUNTS[view](host) as never
    // 屏内元素只作为演示画面：去掉可点语义，避免自由点击带来的误操作
    host.querySelectorAll('[role="button"]').forEach((el) => el.removeAttribute('role'))
    host.querySelectorAll('[tabindex]').forEach((el) => el.removeAttribute('tabindex'))
  }

  const stepsHost = document.querySelector<HTMLElement>('[data-demo-steps]')
  const resetBtn = document.querySelector<HTMLButtonElement>('[data-demo-reset]')

  const setView = (view: View) => {
    root.dataset.currentView = view
    for (const v of VIEWS) {
      const el = root.querySelector<HTMLElement>(`.demo-view[data-view="${v}"]`)
      if (!el) continue
      const show = v === view
      if (show && el.hidden) {
        el.hidden = false
        el.classList.remove('is-enter')
        void el.offsetWidth
        el.classList.add('is-enter')
        el.addEventListener('animationend', () => el.classList.remove('is-enter'), { once: true })
      } else {
        el.hidden = !show
      }
    }
  }

  const STEPS: Step[] = [
    { key: 'record', label: '打开「记一笔」', run: () => setView('record') },
    {
      key: 'category',
      label: '选分类「餐饮」',
      run: (c) => {
        setView('record')
        c.record.selectCategory(0)
      },
    },
    {
      key: 'amount',
      label: '输入金额 12',
      run: (c) => {
        setView('record')
        c.record.selectCategory(0)
        c.record.setAmount('12')
      },
    },
    {
      key: 'save',
      label: '保存，回首页',
      run: (c) => {
        setView('record')
        c.record.selectCategory(0)
        c.record.setAmount('12')
        toast(root, '演示：不会写入真实账本')
        window.setTimeout(() => setView('home'), 350)
      },
    },
    {
      key: 'month',
      label: '日历翻到 12 月',
      run: (c) => {
        setView('calendar')
        c.calendar.next()
      },
    },
    {
      key: 'income',
      label: '统计切到「收入」',
      run: (c) => {
        setView('stats')
        c.stats.setMode('income')
      },
    },
  ]

  const progress = document.querySelector<HTMLElement>('[data-demo-progress]')
  let stepIndex = 0

  const paintSteps = (reveal = false) => {
    if (!stepsHost) return
    const items = [...stepsHost.querySelectorAll<HTMLLIElement>('li')]
    items.forEach((li, i) => {
      const done = i < stepIndex
      const current = i === stepIndex
      li.hidden = i > stepIndex
      li.classList.toggle('is-done', done)
      li.classList.toggle('is-on', current)
      if (reveal && current) {
        li.classList.remove('is-new')
        void li.offsetWidth
        li.classList.add('is-new')
      }
      const btn = li.querySelector('button')
      if (btn) btn.disabled = !current
    })
    if (progress) {
      progress.textContent =
        stepIndex >= STEPS.length
          ? `${STEPS.length} / ${STEPS.length} 步 · 已完成`
          : `第 ${stepIndex + 1} / ${STEPS.length} 步`
    }
  }

  if (stepsHost) {
    stepsHost.innerHTML = STEPS.map(
      (s, i) =>
        `<li><button type="button" data-step="${s.key}"><span class="n">${i + 1}</span>${esc(s.label)}</button></li>`,
    ).join('')
    stepsHost.addEventListener('click', (e) => {
      const btn = (e.target as Element).closest<HTMLButtonElement>('button[data-step]')
      if (!btn) return
      const idx = STEPS.findIndex((s) => s.key === btn.dataset.step)
      if (idx !== stepIndex) return
      STEPS[idx].run(ctl)
      stepIndex = idx + 1
      paintSteps(true)
    })
  }

  resetBtn?.addEventListener('click', () => {
    ctl.home.reset()
    ctl.record.reset()
    ctl.calendar.reset()
    ctl.stats.reset()
    stepIndex = 0
    setView('home')
    paintSteps(true)
  })

  paintSteps(false)

  setView('home')
}

export { COLORS as DEMO_COLORS }

/* cache-bust: 2026-12-09 首次上线，绕开边缘缓存的旧 404 */
