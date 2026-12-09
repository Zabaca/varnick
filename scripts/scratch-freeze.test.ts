// make check-kit: freezing a Scratch page (apps/scratch/skill/freeze.ts). The seam is the command's function over a folder on disk: a made-up kit and made-up pages in a
// temporary folder. A frozen page keeps its look when the kit changes, and a plain page frozen to one file needs nothing else. Offline.
import { afterAll, describe, expect, test } from "bun:test";
import { existsSync, mkdirSync, readFileSync, readdirSync, rmSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { freeze } from "../apps/scratch/skill/freeze";
import { layersIn, put, removeTempFolders, tempFolder } from "./kit-test-helpers";

afterAll(removeTempFolders);

/** A temporary Scratch area with a made-up kit beside it. */
function setup(): { area: string; kitDir: string } {
  const root = tempFolder("scratch-freeze-");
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
</head><body><div class="k-card">hi</div>
<script src="/__varnick/kit/v1/kit.js" defer></script></body></html>
`;
// The page's own files: a stylesheet, a script and a picture (a one-pixel PNG).
const pixel = Buffer.from("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==", "base64");
const ownPage = plainPage.replace("</head>", '  <link rel="stylesheet" href="./own.css">\n</head>').replace("hi</div>", 'hi</div><img src="./picture.png" alt="">').replace("</body>", '<script src="./own.js"></script></body>');
function writeOwnFiles(area: string) {
  writeFileSync(join(area, "own.css"), "p { color: tomato; }\n");
  writeFileSync(join(area, "own.js"), "window.own = 1;\n");
  writeFileSync(join(area, "picture.png"), pixel);
}

describe("a plain page", () => {
  test("freezes into one file that holds the kit's stylesheet and script and needs no server path", () => {
    const { area, kitDir } = setup();
    writeFileSync(join(area, "index.html"), plainPage);
    const { path, warnings } = freeze({ target: join(area, "index.html"), kitDir });
    expect(path).toBe(join(area, "index.frozen.html"));
    const frozen = readFileSync(path, "utf8");
    expect(frozen).not.toContain("/__varnick/kit");
    expect(frozen).toContain(".k-card { color: var(--accent); }");
    expect(frozen).toContain("document.title = 'kit'");
    expect(warnings).toEqual([]);
    // The page it was made from is not touched.
    expect(readFileSync(join(area, "index.html"), "utf8")).toBe(plainPage);
  });

  test("takes its own local stylesheet, script and pictures into the one file", () => {
    const { area, kitDir } = setup();
    writeOwnFiles(area);
    writeFileSync(join(area, "index.html"), ownPage);
    const { path, warnings } = freeze({ target: join(area, "index.html"), kitDir });
    const frozen = readFileSync(path, "utf8");
    expect(frozen).toContain("p { color: tomato; }");
    expect(frozen).toContain("window.own = 1;");
    expect(frozen).toContain(`src="data:image/png;base64,${pixel.toString("base64")}"`);
    expect(frozen).not.toMatch(/(href|src)="\.\//);
    expect(warnings).toEqual([]);
  });

  test("says what it could not take in: a file that is missing, a module script, a link out of the folder", () => {
    const { area, kitDir } = setup();
    writeFileSync(
      join(area, "index.html"),
      plainPage.replace(
        "</body>",
        '<img src="./gone.png"><script type="module" src="./main.tsx"></script><link rel="icon" href="./favicon.ico"><a href="#top">top</a><a href="https://example.test/x">out</a><img src="data:image/gif;base64,R0lGOD"></body>',
      ),
    );
    const { path, warnings } = freeze({ target: join(area, "index.html"), kitDir });
    expect(warnings.join("\n")).toContain("./gone.png");
    expect(warnings.join("\n")).toContain("./main.tsx");
    expect(warnings.join("\n")).toContain("./favicon.ico");
    expect(warnings.join("\n")).not.toContain("example.test");
    expect(warnings.join("\n")).not.toContain("#top");
    expect(warnings.join("\n")).not.toContain("data:image/gif");
    // What it couldn't take in stays as the page wrote it.
    expect(readFileSync(path, "utf8")).toContain('src="./gone.png"');
  });

  test("keeps its look when the kit changes afterwards", () => {
    const { area, kitDir } = setup();
    writeFileSync(join(area, "index.html"), plainPage);
    const { path } = freeze({ target: join(area, "index.html"), kitDir });
    const before = readFileSync(path, "utf8");
    writeFileSync(join(kitDir, "v1/kit.css"), ":root { --accent: purple; }\n");
    rmSync(join(kitDir, "v1/kit.js"));
    expect(readFileSync(path, "utf8")).toBe(before);
  });

  test("a closing tag inside the kit's script can't end the page's", () => {
    const { area, kitDir } = setup();
    writeFileSync(join(kitDir, "v1/kit.js"), "const s = '</script>';\n");
    writeFileSync(join(area, "index.html"), plainPage);
    const frozen = readFileSync(freeze({ target: join(area, "index.html"), kitDir }).path, "utf8");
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
    // The gallery's files are no part of what a page uses, so a frozen page doesn't carry them.
    writeFileSync(join(kitDir, "v1/gallery.json"), "[]");
    writeFileSync(join(kitDir, "v1/examples.jsx"), "export const CardExample = () => null;\n");

    const { path: out, warnings } = freeze({ target: area, kitDir });
    expect(out).toBe(join(area, "frozen"));
    expect(warnings).toEqual([]);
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
    const { path } = freeze({ target: area, kitDir });
    expect(existsSync(join(path, "frozen"))).toBe(false);
  });

  test("keeps its look when the kit changes afterwards", () => {
    const { area, kitDir } = setup();
    writeFileSync(join(area, "index.html"), '<script type="module" src="./main.tsx"></script>\n');
    writeFileSync(join(area, "main.tsx"), 'import { Card } from "varnick-kit/v1";\n');
    const { path } = freeze({ target: area, kitDir });
    writeFileSync(join(kitDir, "v1/kit.css"), "changed\n");
    expect(readFileSync(join(path, "kit/v1/kit.css"), "utf8")).toContain("--accent: green");
  });

  test("its plain pages' kit links point at the copy", () => {
    const { area, kitDir } = setup();
    mkdirSync(join(area, "sub"));
    writeFileSync(join(area, "main.tsx"), 'import { Card } from "varnick-kit/v1";\n');
    writeFileSync(join(area, "sub/index.html"), plainPage);
    const { path } = freeze({ target: area, kitDir });
    const page = readFileSync(join(path, "sub/index.html"), "utf8");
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

  test("a kit version with a folder in it, which the copy would not carry", () => {
    const { area, kitDir } = setup();
    mkdirSync(join(kitDir, "v1/more"));
    writeFileSync(join(area, "index.html"), '<script type="module" src="./main.tsx"></script>\n');
    writeFileSync(join(area, "main.tsx"), 'import { Card } from "varnick-kit/v1";\n');
    expect(() => freeze({ target: area, kitDir })).toThrow(/folder/);
  });
});

describe("a reference two tags use", () => {
  test("a picture taken in leaves its link to the file with a warning of its own", () => {
    const { area, kitDir } = setup();
    writeFileSync(join(area, "picture.png"), pixel);
    writeFileSync(join(area, "index.html"), plainPage.replace("</body>", '<img src="./picture.png" alt=""><a href="./picture.png">the picture</a></body>'));
    const { path, warnings } = freeze({ target: join(area, "index.html"), kitDir });
    expect(readFileSync(path, "utf8")).toContain('<a href="./picture.png">');
    expect(warnings).toEqual(["./picture.png stays a link to a file beside the page, in <a>"]);
  });

  test("one warning for each kind of tag that stays, not one for each tag", () => {
    const { area, kitDir } = setup();
    writeFileSync(join(area, "index.html"), plainPage.replace("</body>", '<a href="./x.pdf">x</a><a href="./x.pdf">again</a><link rel="preload" href="./x.pdf"></body>'));
    const { warnings } = freeze({ target: join(area, "index.html"), kitDir });
    expect(warnings).toEqual(["./x.pdf stays a link to a file beside the page, in <a>", "./x.pdf stays a link to a file beside the page, in <link>"]);
  });

  test("what a script or a style says is not a tag of the page", () => {
    const { area, kitDir } = setup();
    writeFileSync(join(area, "own.js"), "document.body.innerHTML = '<img src=\"./made-up.png\">';\n");
    writeFileSync(join(area, "index.html"), plainPage.replace("</body>", '<script src="./own.js"></script></body>'));
    expect(freeze({ target: join(area, "index.html"), kitDir }).warnings).toEqual([]);
  });
});

describe("a plain page with layers over the kit", () => {
  test("holds the merged stylesheet: Varnick's, then the user's, then the project's", () => {
    const { area, kitDir } = setup();
    const { user, project } = layersIn(join(area, ".."));
    put(user.dir, { "tokens.css": ":root { --accent: purple; }\n" });
    put(project.dir, { "tokens.css": ":root { --accent: orange; }\n", "Timeline.css": ".timeline { color: var(--accent); }\n" });
    writeFileSync(join(area, "index.html"), plainPage);
    const { path, warnings } = freeze({ target: join(area, "index.html"), kitDir, layers: [user, project] });
    const frozen = readFileSync(path, "utf8");
    expect(frozen.indexOf("--accent: green")).toBeLessThan(frozen.indexOf("--accent: purple"));
    expect(frozen.indexOf("--accent: purple")).toBeLessThan(frozen.indexOf("--accent: orange"));
    expect(frozen).toContain(".timeline { color: var(--accent); }");
    expect(frozen).not.toContain("/__varnick/kit");
    expect(warnings).toEqual([]);
  });

  test("keeps its look when a layer changes afterwards", () => {
    const { area, kitDir } = setup();
    const { user } = layersIn(join(area, ".."));
    put(user.dir, { "tokens.css": ":root { --accent: purple; }\n" });
    writeFileSync(join(area, "index.html"), plainPage);
    const { path } = freeze({ target: join(area, "index.html"), kitDir, layers: [user] });
    const before = readFileSync(path, "utf8");
    put(user.dir, { "tokens.css": ":root { --accent: red; }\n" });
    rmSync(join(user.dir, "tokens.css"));
    expect(readFileSync(path, "utf8")).toBe(before);
  });

  test("takes in the fonts and pictures a layer's styles name as data, and warns of what it cannot", () => {
    const { area, kitDir } = setup();
    const { user, project } = layersIn(join(area, ".."));
    put(user.dir, { "tokens.css": "@font-face { src: url(./brand.woff2) format('woff2'); }\n.a { background: url('logo.png'); }\n.b { background: url(./missing.png); }\n", "brand.woff2": "user font", "logo.png": "png" });
    put(project.dir, { "tokens.css": "@font-face { src: url(./brand.woff2); }\n.c { background: url(./notes.txt); }\n", "brand.woff2": "project font", "notes.txt": "text" });
    writeFileSync(join(area, "index.html"), plainPage);
    const { path, warnings } = freeze({ target: join(area, "index.html"), kitDir, layers: [user, project] });
    const frozen = readFileSync(path, "utf8");
    // Each layer's own file, not the nearest layer's of that name.
    expect(frozen).toContain(`url(data:font/woff2;base64,${Buffer.from("user font").toString("base64")}) format('woff2')`);
    expect(frozen).toContain(`url(data:font/woff2;base64,${Buffer.from("project font").toString("base64")})`);
    expect(frozen).toContain(`url('data:image/png;base64,${Buffer.from("png").toString("base64")}')`);
    expect(frozen).not.toContain("/__varnick/kit");
    expect(warnings.sort()).toEqual(["the project kit's styles name notes.txt, which a frozen page doesn't carry", "the user kit's styles name missing.png, which a frozen page doesn't carry"]);
  });

  test("a layer that is not there changes nothing", () => {
    const { area, kitDir } = setup();
    const { user, project } = layersIn(join(area, ".."));
    writeFileSync(join(area, "index.html"), plainPage);
    const { path } = freeze({ target: join(area, "index.html"), kitDir, layers: [user, project] });
    expect(readFileSync(path, "utf8")).toContain(":root { --accent: green; }\n.k-card");
    expect(readFileSync(path, "utf8")).not.toContain("kit: ");
  });
});

describe("a React page with layers over the kit", () => {
  function reactPage(area: string) {
    writeFileSync(join(area, "index.html"), '<script type="module" src="./main.tsx"></script>\n');
    writeFileSync(join(area, "main.tsx"), 'import { Card, Timeline } from "varnick-kit/v1";\n');
  }

  test("freezes the merged kit: the layers' files beside the version, and the version's index merging them", () => {
    const { area, kitDir } = setup();
    const { user, project } = layersIn(join(area, ".."));
    put(user.dir, {
      "Timeline.jsx": 'import { Card } from "varnick-kit/v1";\nexport function Timeline() { return Card; }\n',
      "Timeline.css": ".timeline {}\n",
      "catalog.md": "- **Timeline**: x\n",
      "Timeline.example.jsx": "export default 1;\n",
    });
    put(project.dir, { "Card.jsx": "export function Card() {}\n", "tokens.css": ":root { --accent: red; }\n" });
    reactPage(area);
    const { path } = freeze({ target: area, kitDir, layers: [user, project] });
    expect(readdirSync(join(path, "kit")).sort()).toEqual(["project", "user", "v1"]);
    expect(readdirSync(join(path, "kit/user")).sort()).toEqual(["Timeline.css", "Timeline.jsx"]);
    // A piece of a layer that imports the kit by name imports its merged copy.
    expect(readFileSync(join(path, "kit/user/Timeline.jsx"), "utf8")).toContain('from "../v1/index.jsx"');
    const merged = readFileSync(join(path, "kit/v1/index.jsx"), "utf8");
    expect(merged).toContain('export * from "./index.varnick.jsx";');
    expect(merged).toContain('export { Timeline } from "../user/Timeline.jsx"');
    expect(merged).toContain('export { Card } from "../project/Card.jsx"');
    expect(merged).toContain('import "../project/tokens.css"');
    expect(readFileSync(join(path, "kit/v1/index.varnick.jsx"), "utf8")).toContain("export const Card = () => null;");
    expect(readFileSync(join(path, "main.tsx"), "utf8")).toBe('import { Card, Timeline } from "./kit/v1/index.jsx";\n');
  });

  test("Varnick's own index is the copy beside the merged one, and the plain copy when no layer holds anything", () => {
    const { area, kitDir } = setup();
    const { user } = layersIn(join(area, ".."));
    put(user.dir, { "Card.jsx": 'import { Card as Varnicks } from "varnick-kit/v1/varnick";\nexport const Card = () => Varnicks;\n' });
    writeFileSync(join(area, "index.html"), '<script type="module" src="./main.tsx"></script>\n');
    writeFileSync(join(area, "main.tsx"), 'import { Card } from "varnick-kit/v1/varnick";\n');
    const { path } = freeze({ target: area, kitDir, layers: [user] });
    expect(readFileSync(join(path, "kit/user/Card.jsx"), "utf8")).toContain('from "../v1/index.varnick.jsx"');
    expect(readFileSync(join(path, "main.tsx"), "utf8")).toContain('from "./kit/v1/index.varnick.jsx"');
    const plain = freeze({ target: area, kitDir, layers: [] }).path;
    expect(readFileSync(join(plain, "main.tsx"), "utf8")).toContain('from "./kit/v1/index.jsx"');
  });

  test("keeps its look when a layer changes afterwards", () => {
    const { area, kitDir } = setup();
    const { user } = layersIn(join(area, ".."));
    put(user.dir, { "Timeline.jsx": "export function Timeline() { return 1; }\n" });
    reactPage(area);
    const { path } = freeze({ target: area, kitDir, layers: [user] });
    const before = readFileSync(join(path, "kit/user/Timeline.jsx"), "utf8");
    writeFileSync(join(user.dir, "Timeline.jsx"), "export function Timeline() { return 2; }\n");
    rmSync(user.dir, { recursive: true });
    expect(readFileSync(join(path, "kit/user/Timeline.jsx"), "utf8")).toBe(before);
  });

  test("with layers that hold nothing a page uses it is the kit as before", () => {
    const { area, kitDir } = setup();
    const { user } = layersIn(join(area, ".."));
    put(user.dir, { "catalog.md": "- **Timeline**: x\n" });
    reactPage(area);
    const { path } = freeze({ target: area, kitDir, layers: [user] });
    expect(readdirSync(join(path, "kit")).sort()).toEqual(["v1"]);
    expect(readdirSync(join(path, "kit/v1")).sort()).toEqual(["index.jsx", "kit.css", "kit.js"]);
  });

  test("a layer that imports a version the page doesn't use brings that version", () => {
    const { area, kitDir } = setup();
    mkdirSync(join(kitDir, "v2"));
    for (const f of ["kit.css", "kit.js", "index.jsx"]) writeFileSync(join(kitDir, "v2", f), readFileSync(join(kitDir, "v1", f)));
    const { user } = layersIn(join(area, ".."));
    put(user.dir, { "Timeline.jsx": 'import { Card } from "varnick-kit/v2";\nexport function Timeline() {}\n' });
    reactPage(area);
    const { path } = freeze({ target: area, kitDir, layers: [user] });
    expect(readdirSync(join(path, "kit")).sort()).toEqual(["user", "v1", "v2"]);
  });

  test("a folder that uses nothing from the kit is still nothing to freeze, whatever a layer imports", () => {
    const { area, kitDir } = setup();
    const { user } = layersIn(join(area, ".."));
    put(user.dir, { "Timeline.jsx": 'import { Card } from "varnick-kit/v1";\nexport function Timeline() {}\n' });
    writeFileSync(join(area, "index.html"), "<p>hi</p>\n");
    expect(() => freeze({ target: area, kitDir, layers: [user] })).toThrow(/nothing from the kit/);
  });
});

describe("a page with the markup hook", () => {
  /** The made-up kit with a script that names the layer's stylesheet by path, as the real one does. */
  function markupKit() {
    const made = setup();
    writeFileSync(join(made.kitDir, "v1/kit.js"), "(() => { if (window.__varnickKitFrozen) return; const href = '/__varnick/kit/v1/markup.css'; })();\n");
    writeFileSync(join(made.kitDir, "v1/markup.css"), ".k-mk { color: red; }\n");
    return made;
  }

  test("a plain page freezes without the hook, with a copy of the script that leaves the layer inert", () => {
    const { area, kitDir } = markupKit();
    const page = plainPage.replace("<body>", '<body data-kit-markup="draft">').replace('<div class="k-card">', "<div class=\"k-card\" data-kit-markup='second' id=x>");
    writeFileSync(join(area, "index.html"), page);
    const { path, warnings } = freeze({ target: join(area, "index.html"), kitDir });
    const frozen = readFileSync(path, "utf8");
    expect(frozen).not.toContain("data-kit-markup");
    expect(frozen).toContain('<div class="k-card" id=x>');
    expect(frozen).toContain("window.__varnickKitFrozen = true;");
    expect(warnings).toEqual([]);
    expect(readFileSync(join(area, "index.html"), "utf8")).toBe(page);
  });

  test("a page that reaches the kit by another path is still refused, whatever the script names", () => {
    const { area, kitDir } = markupKit();
    writeFileSync(join(area, "index.html"), plainPage.replace("</body>", '<img src="/__varnick/kit/v1/picture.svg"></body>'));
    expect(() => freeze({ target: join(area, "index.html"), kitDir })).toThrow("by a path other than");
  });

  test("a layer's stylesheet that names a kit path is still refused: only the kit's own script is let name its stylesheet", () => {
    const { area, kitDir } = markupKit();
    const { user } = layersIn(join(area, ".."));
    put(user.dir, { "tokens.css": ".hero { background: url(/__varnick/kit/user/bg.png); }\n" });
    writeFileSync(join(area, "index.html"), plainPage);
    expect(() => freeze({ target: join(area, "index.html"), kitDir, layers: [user] })).toThrow("by a path other than");
    // Without that layer the same page freezes, though its inlined script names the layer's stylesheet.
    expect(freeze({ target: join(area, "index.html"), kitDir }).warnings).toEqual([]);
  });

  test("a React page's folder leaves an earlier round of marks behind, and keeps a folder of that name deeper down", () => {
    const { area, kitDir } = markupKit();
    writeFileSync(join(area, "index.html"), '<script type="module" src="./main.tsx"></script>\n');
    writeFileSync(join(area, "main.tsx"), 'import { Card } from "varnick-kit/v1";\n');
    mkdirSync(join(area, "marks/round-1"), { recursive: true });
    writeFileSync(join(area, "marks/round-1/cover.png"), pixel);
    mkdirSync(join(area, "parts/marks"), { recursive: true });
    writeFileSync(join(area, "parts/marks/own.txt"), "a page's own");
    const { path: out } = freeze({ target: area, kitDir });
    expect(existsSync(join(out, "marks"))).toBe(false);
    expect(existsSync(join(out, "parts/marks/own.txt"))).toBe(true);
  });

  test("a React page's copy of the kit is inert and leaves out the layer's stylesheet", () => {
    const { area, kitDir } = markupKit();
    writeFileSync(join(area, "index.html"), '<script type="module" src="./main.tsx"></script>\n');
    writeFileSync(join(area, "main.tsx"), 'import { Card } from "varnick-kit/v1";\n');
    const { path: out } = freeze({ target: area, kitDir });
    expect(readdirSync(join(out, "kit/v1")).sort()).toEqual(["index.jsx", "kit.css", "kit.js"]);
    expect(readFileSync(join(out, "kit/v1/kit.js"), "utf8").startsWith("window.__varnickKitFrozen = true;\n")).toBe(true);
    // The kit it was made from is not touched.
    expect(readFileSync(join(kitDir, "v1/kit.js"), "utf8")).not.toContain("window.__varnickKitFrozen = true");
  });
});
