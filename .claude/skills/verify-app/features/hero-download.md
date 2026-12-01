# Hero and download

The first screen: the mark, `h1#h-hero`, one line under it, and `.cta#download` with **Download for Mac** (`a.btn` to `https://github.com/Zabaca/varnick/releases/latest/download/Varnick.dmg`, the release asset named in ADR 0026) and View source. Under them is `figure#hero-anim`, a scripted demo of the panel. It pauses with `.ha-btn`, and under `prefers-reduced-motion` it shows the still `.ha-still` instead. The nav's Download link and the closing section also link to `#download` or the same `.dmg`.

Drive checks: `h1#h-hero` is visible, the first `#download a.btn` ends in `Varnick.dmg`, and the HTML of `#hero-anim` changes within 2.5 s. Screenshot: `hero-<width>.png`.
