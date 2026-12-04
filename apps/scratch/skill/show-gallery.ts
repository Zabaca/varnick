// Shows the kit's gallery in a Scratch area, or puts the area's page back (the skill says when). Run by Claude with bun:
//   bun show-gallery.ts <area>          the area's index.html becomes the gallery; the page that was there is kept as page.html (page-2.html if that is taken) beside it
//   bun show-gallery.ts <area> --back   the page comes back as index.html, or the area has none again when there was no page
// The gallery is a page Scratch's server draws from every layer of the kit (`varnick-kit/gallery`, apps/scratch/kit.ts); the area's index.html is only the line that loads it.
import { existsSync, readFileSync, renameSync, rmSync, writeFileSync } from "node:fs";
import { join, resolve } from "node:path";
import { projectOf } from "../kit.ts";

const marker = /<!-- varnick-kit-gallery(?:: (page(?:-\d+)?\.html))? -->/;

const galleryPage = (kept?: string) => `<!doctype html>
<html>
  <head>
    <meta charset="utf-8" />
    <meta name="viewport" content="width=device-width, initial-scale=1" />
    <title>Components</title>
    <!-- varnick-kit-gallery${kept ? `: ${kept}` : ""} -->
  </head>
  <body>
    <div id="root"></div>
    <script type="module">import "varnick-kit/gallery";</script>
  </body>
</html>
`;

function areaOf(path: string): string {
  const area = resolve(path);
  if (!projectOf(join(area, "index.html"))) throw new Error(`${path} is not a Scratch area (a folder under <project>/.varnick/scratch/).`);
  return area;
}

/** Makes the area's page the gallery, keeping a page that was there. Returns where the kept page is, when there was one. */
export function showGallery(path: string): { kept?: string } {
  const area = areaOf(path);
  const index = join(area, "index.html");
  const text = existsSync(index) ? readFileSync(index, "utf8") : undefined;
  const here = text === undefined ? undefined : marker.exec(text);
  if (here) {
    writeFileSync(index, galleryPage(here[1]));
    return { kept: here[1] };
  }
  let kept: string | undefined;
  if (text !== undefined) {
    for (let n = 1; ; n++) {
      kept = n === 1 ? "page.html" : `page-${n}.html`;
      if (!existsSync(join(area, kept))) break;
    }
    renameSync(index, join(area, kept));
  }
  writeFileSync(index, galleryPage(kept));
  return { kept };
}

/** Puts the page back that the gallery replaced. Returns what came back, or undefined when the area had no page or the gallery wasn't there. */
export function hideGallery(path: string): { restored?: string; shown: boolean } {
  const area = areaOf(path);
  const index = join(area, "index.html");
  const here = existsSync(index) ? marker.exec(readFileSync(index, "utf8")) : null;
  if (!here) return { shown: false };
  if (here[1] && existsSync(join(area, here[1]))) {
    renameSync(join(area, here[1]), index);
    return { restored: here[1], shown: true };
  }
  rmSync(index);
  return { shown: true };
}

if (import.meta.main) {
  const [area, flag] = process.argv.slice(2);
  try {
    if (!area || (flag && flag !== "--back")) throw new Error("Usage: bun show-gallery.ts <area> [--back]");
    if (flag) {
      const { restored, shown } = hideGallery(area);
      console.log(!shown ? "The gallery isn't showing in this area." : restored ? `Your page is back as index.html (it was ${restored}).` : "The gallery is gone; the area has no page.");
    } else {
      const { kept } = showGallery(area);
      console.log(`The gallery is the area's page now.${kept ? ` The page that was there is ${kept}, beside it (shown at /${kept}).` : ""}`);
    }
  } catch (error) {
    console.error(`error: show-gallery: ${(error as Error).message}`);
    process.exit(1);
  }
}
