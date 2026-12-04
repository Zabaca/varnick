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
    </div>
  );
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
