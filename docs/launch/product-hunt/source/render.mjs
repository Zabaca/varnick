// Renders gallery.html's slides to ../gallery/<id>.png at 2x (2540x1520, Product Hunt's 1270x760 ratio) and the thumbnail.
// node docs/launch/product-hunt/source/render.mjs  (Playwright from any local install: PLAYWRIGHT=path/to/index.mjs)
import { execFileSync } from 'node:child_process'
import { mkdirSync } from 'node:fs'
import { dirname, join } from 'node:path'
import { fileURLToPath, pathToFileURL } from 'node:url'

const here = dirname(fileURLToPath(import.meta.url))
const out = join(here, '..', 'gallery')
mkdirSync(out, { recursive: true })
const { chromium } = await import(process.env.PLAYWRIGHT ?? 'playwright')

const browser = await chromium.launch()
const page = await browser.newPage({ viewport: { width: 1400, height: 900 }, deviceScaleFactor: 2 })
await page.goto(pathToFileURL(join(here, 'gallery.html')).href)
for (const slide of await page.$$('.slide')) {
  const id = await slide.getAttribute('id')
  const file = join(out, `${id}.png`)
  await slide.screenshot({ path: file })
  // 256 colours keeps each file under Product Hunt's 250 KB; the pictures are flat colours plus soft shadows.
  execFileSync('magick', [file, '-colors', '256', '-define', 'png:compression-level=9', `PNG8:${file}`])
  console.log(`gallery/${id}.png`)
}
await browser.close()

execFileSync('rsvg-convert', ['-w', '240', '-h', '240', join(here, 'thumbnail.svg'), '-o', join(here, '..', 'thumbnail.png')])
console.log('thumbnail.png')
