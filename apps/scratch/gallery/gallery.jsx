// The gallery: every piece of every layer of Varnick's kit, grouped by kind, each with its name, its layer, its catalog line and its example in light and dark side by side. A page
// the kit ships (kit.ts serves it as `varnick-kit/gallery`, with the model gallery.ts made and a loader for each example); not a piece, so no page imports it and it is not versioned.
// Its own chrome uses the kit's tokens and its own `g-` classes, never a layer's pieces, so a layer that replaces a piece can't change how the gallery draws itself.
import React, { Component, useEffect, useState } from "react";
import { createRoot } from "react-dom/client";

const LAYER = { varnick: "Varnick's", user: "Yours", project: "This project's" };
const LAYER_FULL = { varnick: "Varnick's", user: "your", project: "this project's" };

export function mount(model, examples) {
  const host = document.getElementById("root") ?? document.body.appendChild(document.createElement("div"));
  createRoot(host).render(<Gallery model={model} examples={examples} />);
}

function Gallery({ model, examples }) {
  const count = (layer) => model.entries.filter((e) => e.layer === layer && !e.noPiece).length;
  return (
    <div className="g-page">
      <header className="g-head">
        <h1>Components</h1>
        <p>
          Every piece a page can use, as a page gets it: Varnick's, {model.layers.user ? "yours" : "yours (none yet)"} and {model.layers.project ? "this project's" : "this project's (none yet)"}. Where two have the
          same name the nearest wins: this project's, then yours, then Varnick's.
        </p>
        <p className="g-counts">
          <span>{count("varnick")} Varnick's</span>
          <span>{count("user")} yours</span>
          <span>{count("project")} this project's</span>
          <span>kit {model.version}</span>
          {model.tokens.length ? <a href="#tokens">tokens</a> : null}
        </p>
      </header>

      {model.broken.length ? (
        <div className="g-notice" role="alert">
          <strong>Left out, so no page gets {model.broken.length === 1 ? "it" : "them"} until fixed</strong>
          <ul>{model.broken.map((item) => <li key={`${item.layer}/${item.file}`}><code>{item.file}</code> in {LAYER_FULL[item.layer]} kit {item.problem}</li>)}</ul>
        </div>
      ) : null}

      {model.kinds.map((kind) => {
        const entries = model.entries.filter((entry) => entry.kind === kind);
        return (
          <section key={kind} className="g-kind" aria-labelledby={`kind-${kind}`}>
            <h2 id={`kind-${kind}`}>{kind} <span>{entries.length}</span></h2>
            {entries.map((entry) => <Entry key={entry.id} entry={entry} examples={examples} />)}
          </section>
        );
      })}
      <Tokens groups={model.tokens} />
    </div>
  );
}

// Varnick's tokens and what each layer sets again, so a restyle by a layer can be read at a glance: a token with the value, and a swatch of it in light and in dark where it is a colour.
// Series 1 is the accent unless a layer says otherwise, so a layer that changes the accent can make it look like another series. Measured as the browser draws the colours, in each theme:
// closer than this (a distance in RGB, out of 441) and two series read alike.
const SERIES_CLOSE = 70;
function seriesClashes() {
  const found = [];
  for (const theme of ["light", "dark"]) {
    const probe = document.body.appendChild(document.createElement("span"));
    probe.dataset.theme = theme;
    probe.style.cssText = "position:absolute;visibility:hidden";
    const rgb = (n) => {
      probe.style.color = `var(--s${n})`;
      const drawn = getComputedStyle(probe).color;
      return drawn.startsWith("rgb") ? drawn.match(/[\d.]+/g).slice(0, 3).map(Number) : undefined;
    };
    const first = rgb(1);
    for (let n = 2; n <= 5; n++) {
      const other = rgb(n);
      if (first && other && Math.hypot(...first.map((v, i) => v - other[i])) < SERIES_CLOSE) found.push({ series: n, theme });
    }
    probe.remove();
  }
  return found;
}

function Tokens({ groups }) {
  const [clashes, setClashes] = useState([]);
  useEffect(() => setClashes(seriesClashes()), [groups]);
  if (!groups.length) return null;
  const series = [...new Set(clashes.map((c) => c.series))];
  return (
    <section className="g-kind" id="tokens" aria-labelledby="tokens-title">
      <h2 id="tokens-title">Tokens <span>{groups.reduce((sum, group) => sum + group.tokens.length, 0)}</span></h2>
      {series.length ? (
        <div className="g-notice" role="alert">
          <strong>Series 1 (the accent) is close to another series</strong>
          <ul>
            {series.map((n) => <li key={n}>Close to <code>--s{n}</code> in {clashes.filter((c) => c.series === n).map((c) => c.theme).join(" and ")}: two chart series would look alike. Give <code>--s1</code>, or <code>--s{n}</code>, a colour of its own in <code>tokens.css</code>.</li>)}
          </ul>
        </div>
      ) : null}
      <div className="g-tokens">
        {groups.map((group) => (
          <article key={group.layer} className="g-token-group" aria-label={`${LAYER[group.layer]} tokens`}>
            <header>
              <h3>{group.layer === "varnick" ? "Varnick's tokens" : `${LAYER[group.layer]} tokens`}</h3>
              <span className={`g-layer g-layer-${group.layer}`}>{group.layer === "varnick" ? "defaults" : `${group.tokens.length} set`}</span>
            </header>
            <ul className="g-token-list">
              {group.tokens.map((token) => (
                <li key={token.name} className="g-token">
                  <Swatch value={token.value} />
                  <code>{token.name}{group.layer !== "varnick" && !token.replaces ? " (new)" : ""}</code>
                  <span className="g-token-value">{token.value}</span>
                  {token.replaces ? <span className="g-token-was">replaces Varnick's <code>{token.replaces}</code></span> : null}
                </li>
              ))}
            </ul>
          </article>
        ))}
      </div>
    </section>
  );
}

function Swatch({ value }) {
  // The browser says yes to any value with a var() in it, so a var() counts only as the whole value (`var(--accent)`); `2px solid var(--accent)` is not a colour.
  const colour = typeof CSS !== "undefined" && CSS.supports("color", value) && (!value.includes("var(") || /^var\(--[\w-]+\)$/.test(value));
  if (!colour) return <span className="g-swatch g-swatch-none" aria-hidden="true" />;
  return <span className="g-swatch" aria-hidden="true">{["light", "dark"].map((theme) => <i key={theme} data-theme={theme} style={{ background: value }} />)}</span>;
}

function Notes({ entry }) {
  const notes = [];
  const first = entry.takenBy.find((t) => t.name === entry.name);
  if (first) {
    notes.push(first.layer === entry.layer
      ? <>Another file of this layer, <code>{first.file}</code>, also exports <code>{first.name}</code> and gives it to pages.</>
      : <><strong>Replaced:</strong> pages get {LAYER_FULL[first.layer]} <code>{first.name}</code>{first.file ? <> (<code>{first.file}</code>)</> : null} instead of this one.</>);
    // A replaced piece may be one of a family (Card, CardHeader…): the parts nobody replaced are still this layer's.
    const rest = entry.names.filter((n) => !entry.takenBy.some((t) => t.name === n));
    if (rest.length && entry.layer === "varnick") notes.push(<>Its other parts are unchanged: {rest.map((n) => <code key={n}>{n} </code>)}</>);
  } else if (entry.takenBy.length) {
    notes.push(<>Some of its parts are replaced: {entry.takenBy.map((t) => <span key={t.name}><code>{t.name}</code> by {LAYER_FULL[t.layer]}; </span>)}</>);
  }
  if (entry.replaces.length) {
    notes.push(<><strong>Wins:</strong> pages get this in place of {[...new Set(entry.replaces.map((r) => `${LAYER_FULL[r.layer]} ${r.name}`))].join(", ")}.</>);
  }
  if (entry.layer !== "varnick" && !entry.noPiece && entry.names.length > 1) notes.push(<>Also exports {entry.names.filter((n) => n !== entry.name).map((n) => <code key={n}>{n} </code>)}</>);
  if (entry.noPiece) notes.push(<>The catalog has a line for it, but no file of the layer exports <code>{entry.name}</code>.</>);
  if (entry.layer !== "varnick" && !entry.noPiece && !entry.line) notes.push("Not in the catalog yet, so a session won't know to use it.");
  return notes.length ? <ul className="g-notes">{notes.map((note, i) => <li key={i}>{note}</li>)}</ul> : null;
}

function Entry({ entry, examples }) {
  const replaced = entry.takenBy.some((t) => t.name === entry.name);
  return (
    <article className="g-entry" id={entry.id.replace("/", "-")} data-replaced={replaced || undefined}>
      <header>
        <div className="g-title">
          <h3>{entry.name}</h3>
          <span className={`g-layer g-layer-${entry.layer}`}>{LAYER[entry.layer]}</span>
          {replaced ? <span className="g-flag g-flag-off">Replaced</span> : entry.replaces.length ? <span className="g-flag g-flag-on">Wins</span> : null}
        </div>
        <p className="g-line">{entry.line ?? "No line in the catalog."}</p>
        <Notes entry={entry} />
      </header>
      <Frames entry={entry} examples={examples} />
    </article>
  );
}

class Boundary extends Component {
  state = { error: null };
  static getDerivedStateFromError(error) { return { error }; }
  render() {
    return this.state.error ? <p className="g-problem">The example failed to draw: {String(this.state.error.message ?? this.state.error)}</p> : this.props.children;
  }
}

// The example, imported once for both frames; one that can't be imported or isn't there leaves a line saying so, never the page.
function Frames({ entry, examples }) {
  const [shown, setShown] = useState({ status: entry.example ? "loading" : "none" });
  useEffect(() => {
    if (!entry.example) return;
    let live = true;
    const loader = entry.layer === "varnick" ? examples.varnick : examples[entry.id];
    Promise.resolve()
      .then(() => loader())
      .then((module) => {
        const Example = entry.layer === "varnick" ? module[`${entry.name}Example`] : (module.default ?? module.Example);
        if (live) setShown(typeof Example === "function" ? { status: "ready", Example } : { status: "none" });
      })
      .catch((error) => live && setShown({ status: "failed", message: String(error?.message ?? error) }));
    return () => { live = false; };
  }, [entry.id]);

  if (shown.status === "none") {
    return <p className="g-problem">{entry.exampleProblem ? `The example can't be drawn: ${entry.exampleProblem}` : entry.noPiece ? "No piece to draw." : "No example yet. Ask Claude to write one."}</p>;
  }
  if (shown.status === "failed") return <p className="g-problem">The example failed to load: {shown.message}</p>;
  return (
    <div className="g-frames">
      {["light", "dark"].map((theme) => (
        <figure key={theme} className="g-frame" data-theme={theme}>
          <figcaption>{theme}</figcaption>
          <div className="g-stage">{shown.status === "ready" ? <Boundary><shown.Example /></Boundary> : null}</div>
        </figure>
      ))}
    </div>
  );
}
