// make check-kit: freezing a Scratch page (apps/scratch/skill/freeze.ts). The seam is the command's function over a folder on disk: a made-up kit and made-up pages in a
// temporary folder. A frozen page keeps its look when the kit changes, and a plain page frozen to one file needs nothing else. Offline.
import { afterAll, describe, expect, test } from "bun:test";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, realpathSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { freeze } from "../apps/scratch/skill/freeze";

const folders: string[] = [];
afterAll(() => folders.forEach((f) => rmSync(f, { recursive: true, force: true })));

/** A temporary Scratch area with a made-up kit beside it. */
function setup(): { area: string; kitDir: string } {
  const root = realpathSync(mkdtempSync(join(tmpdir(), "scratch-freeze-")));
  folders.push(root);
  const kitDir = join(root, "kit");
  mkdirSync(join(kitDir, "v1"), { recursive: true });
  writeFileSync(join(kitDir, "v1/kit.css"), ":root { --accent: green; }\n.k-card { color: var(--accent); }\n");
  writeFileSync(join(kitDir, "v1/kit.js"), "(() => { document.title = 'kit'; })();\n");
  writeFileSync(join(kitDir, "v1/index.jsx"), 'import "./kit.css";\nimport "./kit.js";\nexport const Card = () => null;\n');
  const area = join(root, "area");
  mkdirSync(area);
  return { area, kitDir };
}

const plainPage = `<!doctype html>
<html><head>
  <link rel="stylesheet" href="/__varnick/kit/v1/kit.css">
  <link rel="stylesheet" href="./own.css">
</head><body><div class="k-card">hi</div><img src="./picture.png">
<script src="/__varnick/kit/v1/kit.js" defer></script></body></html>
`;

describe("a plain page", () => {
  test("freezes into one file that holds the kit's stylesheet and script and needs no server path", () => {
    const { area, kitDir } = setup();
    writeFileSync(join(area, "index.html"), plainPage);
    const out = freeze({ target: join(area, "index.html"), kitDir });
    expect(out).toBe(join(area, "index.frozen.html"));
    const frozen = readFileSync(out, "utf8");
    expect(frozen).not.toContain("/__varnick/kit");
    expect(frozen).toContain(".k-card { color: var(--accent); }");
    expect(frozen).toContain("document.title = 'kit'");
    // What is the page's own stays where it was.
    expect(frozen).toContain('href="./own.css"');
    expect(frozen).toContain('src="./picture.png"');
    // The page it was made from is not touched.
    expect(readFileSync(join(area, "index.html"), "utf8")).toBe(plainPage);
  });

  test("keeps its look when the kit changes afterwards", () => {
    const { area, kitDir } = setup();
    writeFileSync(join(area, "index.html"), plainPage);
    const out = freeze({ target: join(area, "index.html"), kitDir });
    const before = readFileSync(out, "utf8");
    writeFileSync(join(kitDir, "v1/kit.css"), ":root { --accent: purple; }\n");
    rmSync(join(kitDir, "v1/kit.js"));
    expect(readFileSync(out, "utf8")).toBe(before);
  });

  test("a script tag inside the kit's script can't end the page's", () => {
    const { area, kitDir } = setup();
    writeFileSync(join(kitDir, "v1/kit.js"), "const s = '</script>';\n");
    writeFileSync(join(area, "index.html"), plainPage);
    const frozen = readFileSync(freeze({ target: join(area, "index.html"), kitDir }), "utf8");
    expect(frozen.match(/<\/script>/g)?.length).toBe(1);
  });
});

describe("a React page", () => {
  test("freezes as a folder: its files, with the kit's version beside them and the name resolved to it", () => {
    const { area, kitDir } = setup();
    writeFileSync(join(area, "index.html"), '<script type="module" src="./main.tsx"></script>\n');
    writeFileSync(join(area, "main.tsx"), 'import { Card } from "varnick-kit/v1";\nimport { Chart } from "varnick-kit/v1/charts.jsx";\nimport "./App";\n');
    mkdirSync(join(area, "parts"));
    writeFileSync(join(area, "parts/Deep.tsx"), "import { Card } from 'varnick-kit/v1';\n");
    writeFileSync(join(kitDir, "v1/charts.jsx"), "export const Chart = () => null;\n");
    writeFileSync(join(area, ".vite.log"), "noise");

    const out = freeze({ target: area, kitDir });
    expect(out).toBe(join(area, "frozen"));
    expect(readFileSync(join(out, "main.tsx"), "utf8")).toBe('import { Card } from "./kit/v1/index.jsx";\nimport { Chart } from "./kit/v1/charts.jsx";\nimport "./App";\n');
    expect(readFileSync(join(out, "parts/Deep.tsx"), "utf8")).toBe("import { Card } from '../kit/v1/index.jsx';\n");
    expect(readdirSync(join(out, "kit/v1")).sort()).toEqual(["charts.jsx", "index.jsx", "kit.css", "kit.js"]);
    expect(existsSync(join(out, ".vite.log"))).toBe(false);
    expect(readFileSync(join(area, "main.tsx"), "utf8")).toContain('"varnick-kit/v1"');
  });

  test("a second freeze doesn't copy the first into itself", () => {
    const { area, kitDir } = setup();
    writeFileSync(join(area, "index.html"), '<script type="module" src="./main.tsx"></script>\n');
    writeFileSync(join(area, "main.tsx"), 'import { Card } from "varnick-kit/v1";\n');
    freeze({ target: area, kitDir });
    const out = freeze({ target: area, kitDir });
    expect(existsSync(join(out, "frozen"))).toBe(false);
  });

  test("keeps its look when the kit changes afterwards", () => {
    const { area, kitDir } = setup();
    writeFileSync(join(area, "index.html"), '<script type="module" src="./main.tsx"></script>\n');
    writeFileSync(join(area, "main.tsx"), 'import { Card } from "varnick-kit/v1";\n');
    const out = freeze({ target: area, kitDir });
    writeFileSync(join(kitDir, "v1/kit.css"), "changed\n");
    expect(readFileSync(join(out, "kit/v1/kit.css"), "utf8")).toContain("--accent: green");
  });

  test("its plain pages' kit links point at the copy", () => {
    const { area, kitDir } = setup();
    mkdirSync(join(area, "sub"));
    writeFileSync(join(area, "main.tsx"), 'import { Card } from "varnick-kit/v1";\n');
    writeFileSync(join(area, "sub/index.html"), plainPage);
    const out = freeze({ target: area, kitDir });
    const page = readFileSync(join(out, "sub/index.html"), "utf8");
    expect(page).toContain('href="../kit/v1/kit.css"');
    expect(page).toContain('src="../kit/v1/kit.js"');
  });

  test("a React page can't be frozen into one file", () => {
    const { area, kitDir } = setup();
    writeFileSync(join(area, "index.html"), '<script type="module">import { Card } from "varnick-kit/v1";</script>\n');
    expect(() => freeze({ target: join(area, "index.html"), kitDir })).toThrow(/folder/);
  });
});

describe("what can't be frozen", () => {
  test("a page that uses nothing from the kit", () => {
    const { area, kitDir } = setup();
    writeFileSync(join(area, "index.html"), "<p>hello</p>\n");
    expect(() => freeze({ target: join(area, "index.html"), kitDir })).toThrow(/nothing from the kit/);
    expect(() => freeze({ target: area, kitDir })).toThrow(/nothing from the kit/);
  });

  test("a version the kit doesn't have", () => {
    const { area, kitDir } = setup();
    writeFileSync(join(area, "index.html"), plainPage.replaceAll("/v1/", "/v7/"));
    expect(() => freeze({ target: join(area, "index.html"), kitDir })).toThrow(/v7/);
  });
});
