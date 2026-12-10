import type { Config } from 'tailwindcss'

/**
 * 令牌与 App 的 Tok 一一对应；颜色全部走 CSS 变量，
 * 所以浅/暗只切 :root[data-theme]，组件不需要写 dark: 变体。
 */
export default {
  content: ['./*.html', './src/**/*.{ts,css}'],
  theme: {
    extend: {
      colors: {
        ink: 'var(--ink)',
        ink2: 'var(--ink2)',
        ink3: 'var(--ink3)',
        paper: 'var(--paper)',
        canvas: 'var(--canvas)',
        canvas2: 'var(--canvas2)',
        brand: 'var(--brand)',
        'brand-deep': 'var(--brand-deep)',
        'brand-tint': 'var(--brand-tint)',
        'brand-ink': 'var(--brand-ink)',
        'on-brand': 'var(--on-brand)',
        line: 'var(--line)',
        red: 'var(--red)',
        'red-tint': 'var(--red-tint)',
        green: 'var(--green)',
        'green-tint': 'var(--green-tint)',
        blue: 'var(--blue)',
        'blue-tint': 'var(--blue-tint)',
        purple: 'var(--purple)',
        'purple-tint': 'var(--purple-tint)',
      },
      borderWidth: { toon: '2.5px', hair: '2px' },
      borderRadius: { toon: '18px', toonSm: '14px' },
      boxShadow: { toon: 'var(--shadow)', toonSm: 'var(--shadow-sm)' },
      fontFamily: {
        sans: [
          '-apple-system',
          'BlinkMacSystemFont',
          'Segoe UI',
          'PingFang SC',
          'Hiragino Sans GB',
          'Microsoft YaHei',
          'sans-serif',
        ],
        mono: ['ui-monospace', 'SFMono-Regular', 'Menlo', 'Consolas', 'monospace'],
      },
      maxWidth: { wrap: '1060px' },
    },
  },
  plugins: [],
} satisfies Config
