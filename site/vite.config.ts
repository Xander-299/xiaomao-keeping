import { defineConfig, type Plugin } from 'vite'
import { fileURLToPath, URL } from 'node:url'
import { readFileSync } from 'node:fs'

const root = fileURLToPath(new URL('.', import.meta.url))

/** MPA 漂亮 URL：/engineering → /engineering.html（dev 与 preview 都生效） */
function prettyUrls(): Plugin {
  const rewrite = (req: { url?: string }) => {
    const url = req.url ?? '/'
    const [path, query] = url.split('?')
    if (path !== '/' && !path.includes('.')) {
      req.url = `${path}.html${query ? `?${query}` : ''}`
    }
  }
  return {
    name: 'mpa-pretty-urls',
    configureServer(server) {
      server.middlewares.use((req: { url?: string }, _res: unknown, next: () => void) => { rewrite(req); next() })
    },
    configurePreviewServer(server) {
      server.middlewares.use((req: { url?: string }, _res: unknown, next: () => void) => { rewrite(req); next() })
    },
  }
}

/** 构建期把 {version} 换成 pubspec 里的版本，产物里不留占位符（也利于 SEO / 无 JS 场景）。 */
function injectVersion(): Plugin {
  const version = /^version:\s*([0-9]+\.[0-9]+\.[0-9]+)/m.exec(
    readFileSync(`${root}../pubspec.yaml`, 'utf8'),
  )?.[1]
  return {
    name: 'inject-version',
    transformIndexHtml(html) {
      return version ? html.split('{version}').join(version) : html
    },
  }
}

export default defineConfig({
  base: '/',
  plugins: [prettyUrls(), injectVersion()],
  build: {
    target: 'es2019',
    rollupOptions: {
      input: {
        product: `${root}index.html`,
        engineering: `${root}engineering.html`,
        about: `${root}about.html`,
      },
    },
  },
})
