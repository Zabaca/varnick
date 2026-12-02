// The Varnick panel, drawn from one timeline snapshot. Markup and classes follow the page's hero script.
// The page's CSS animations are kept and seeked: paused, with a negative delay equal to the time since they began.
import React from "react";
import { Ic } from "../Icons";
import {
  type BCard, type BoardS, type ColKey, type DomItem, type PItem, type RunRow, type Snap, type TabS, type WebS, cardText, cubic, fadeVal,
  L, panelHeight, snapAt, timeline,
} from "./timeline";

const seek = (elapsedMs: number, durs: number[] = [0]): React.CSSProperties => ({
  animationPlayState: durs.map(() => "paused").join(", "),
  animationDelay: durs.map((d) => `${d - elapsedMs}ms`).join(", "),
});

const Pill: React.FC<{ t: string }> = ({ t }) => <span className="pill">{t}</span>;
const Tile: React.FC<{ id: string; cls?: string }> = ({ id, cls = "claude" }) => <span className={`tile ${cls}`}><Ic id={id} /></span>;
const Kh: React.FC<{ label: string; k: string; press?: boolean; ms: number; at: number }> = ({ label, k, press, ms, at }) => (
  <span className="kh"><span className="kl">{label}</span> <kbd className={press ? "press" : undefined} style={press ? seek(ms - at) : undefined}>{k}</kbd></span>
);

const Row: React.FC<{ d: DomItem; ms: number }> = ({ d, ms }) => {
  const it = d.item;
  const style: React.CSSProperties | undefined = d.anim && ms - d.at < 220 ? { animationName: "ha-in", animationDuration: "220ms", animationTimingFunction: "ease", animationFillMode: "both", ...seek(ms - d.at) } : undefined;
  const kh = (label: string, k: string, press = false) => <Kh label={label} k={k} press={press} ms={ms} at={d.at} />;
  switch (it.type) {
    case "hr": return <hr className={`hr${it.sp4 ? " sp4" : ""}`} style={style} />;
    case "sp8": return <div className="sp8" style={style} />;
    case "lab": return <div className="lab" style={style}>{it.text}</div>;
    case "tab":
      return (
        <div className={`row${it.sel ? " sel" : ""}`} style={style}><Tile id="i-sparkle" />
          <div className="stack"><div className="t1">{it.t}</div><div className="t2">{it.p.map((p) => <Pill key={p} t={p} />)}{it.s}</div></div>
          {it.sel && kh("Open", "↩", it.press)}</div>
      );
    case "cmd":
      return (
        <div className={`row${it.sel ? " sel" : ""}`} style={style}><Tile id={it.sym} cls="transcript" />
          <div className="stack"><div className="t1">{it.title}</div><div className="t2">{it.detail}</div></div>
          <span className="stag">!{it.id}</span>{it.sel && kh("Run", "↩", it.press)}</div>
      );
    case "prow":
      return (
        <div className={`prow${it.sel ? " sel" : ""}`} style={style}><Tile id="i-sparkle" />
          <div className="stack"><div className="t1b">Ask Claude Code {it.peer && <Pill t={it.peer} />}{it.proj && <Pill t={it.proj} />}{it.agent && <Pill t={it.agent} />}</div>
            <div className="t2">{it.sub}</div></div>
          {it.sel && kh("Start", "↩", it.press)}</div>
      );
    case "srow":
      return (
        <div className={`srow${it.sel ? " sel" : ""}`} style={style}><Ic id={it.icon} /><span className="stk">{it.tok}</span>
          <span className="sdet">{it.detail}</span><span className="stag">{it.tag}</span>{it.sel && kh("Use", "⇥", it.press)}</div>
      );
    case "sess":
      return (
        <div className={`row${it.hint ? " sel" : ""}`} style={style}><Tile id="i-sparkle" />
          <div className="stack"><div className="t1">{it.t}</div><div className="t2">{it.p.map((p) => <Pill key={p} t={p} />)}{it.detail}</div></div>
          {it.open && <span className="pill">open</span>}{it.hint && kh(it.hint.label, "↩", it.hint.press)}</div>
      );
  }
};

// Where a card sits inside the board, for the page's FLIP move.
const colW = (L.appW - 2 - 2 * L.bcolsPadX - 2 * L.bcolsGutter) / 3;
const COLS: [ColKey, string][] = [["run", "Running"], ["stop", "Stopped"], ["done", "Completed"]];
const colIdx = (c: ColKey) => COLS.findIndex(([k]) => k === c);

const Card: React.FC<{ c: BCard; board: BoardS; pos: { col: ColKey; idx: number }; ms: number }> = ({ c, board, pos, ms }) => {
  let dx = 0, dy = 0;
  const f = board.flip, was = f?.before[c.id];
  if (f && was) {
    const e = cubic(0.25, 0.8, 0.25, 1, (ms - f.at) / 750);
    dx = (colIdx(was.col) - colIdx(pos.col)) * (colW + L.bcolsGutter) * (1 - e);
    dy = (was.idx - pos.idx) * (L.cardH + L.gap) * (1 - e);
  }
  const fly = c.flyAt != null && ms - c.flyAt < 800;
  const g = fadeVal(c.glow, ms, 500);
  const style: React.CSSProperties = {
    background: `color-mix(in srgb, var(--m-sel) ${g * 100}%, var(--m-tile))`,
    borderColor: `color-mix(in srgb, color-mix(in srgb, var(--c-claude) 60%, transparent) ${g * 100}%, var(--m-hair))`,
    ...(c.landAt != null ? seek(ms - c.landAt) : null),
  };
  return (
    <div style={{ transform: dx || dy ? `translate(${dx}px, ${dy}px)` : undefined, position: "relative", zIndex: fly ? 2 : undefined }}>
      <div className={`bcard${c.landAt != null ? " landing" : ""}${fly ? " fly" : ""}`} style={style}>
        <div className="t1">{c.t}</div>
        <div className="bpills">{c.p.map((p) => <Pill key={p} t={p} />)}</div>
        <div className="bmeta"><span className="bt">{cardText(c, ms)}</span>
          {c.mkAt != null && <span className="mk pop" style={seek(ms - c.mkAt, [0, 450])}>Needs permission</span>}</div>
      </div>
    </div>
  );
};

const BoardHead: React.FC<{ tab: BoardS["tab"] }> = ({ tab }) => (
  <>
    <div className="bh"><Ic id="i-split3" />
      <span className={`bht${tab === "sessions" ? " on" : ""}`}>Sessions</span>
      <span className={`bht${tab === "runs" ? " on" : ""}`}>Runs</span><span className="sp" />
      <span className="hint">
        <span className="kh"><span className="kl">Open</span> <kbd>↩</kbd></span>
        <span className="kh"><span className="kl">Switch</span> <kbd>⇥</kbd></span>
        <span className="kh"><span className="kl">Close</span> <kbd>esc</kbd></span>
      </span></div>
    <hr className="hr" />
  </>
);

// The Runs tab (RunsBoard.swift): one row per run, a state dot, the automation, what became of the run, and an orange mark when it waits on you.
const RUN_TEXT = { running: "Running", waiting: "Waiting on you: Needs permission", done: "Done" } as const;
const RUN_DOT = { running: "run", waiting: "wait", done: "ok" } as const;
const RunsList: React.FC<{ rows: RunRow[]; ms: number }> = ({ rows, ms }) => (
  <div className="rlist">
    {rows.filter((r) => r.inAt !== null).map((r) => {
      const style: React.CSSProperties | undefined = r.inAt && ms - r.inAt < 220
        ? { animationName: "ha-in", animationDuration: "220ms", animationTimingFunction: "ease", animationFillMode: "both", ...seek(ms - r.inAt) } : undefined;
      return (
        <div className={`rrow${r.sel ? " sel" : ""}`} key={r.id} style={style}>
          <i className={`rd ${RUN_DOT[r.state]}`} />
          <div className="rtx"><div className="t1">{r.name}</div><div className="rs">{RUN_TEXT[r.state]}</div><div className="rw">{r.when}</div></div>
          {r.mkAt != null && <span className="mk pop" style={seek(ms - r.mkAt, [0, 450])}>Needs you</span>}
        </div>
      );
    })}
  </div>
);

const Board: React.FC<{ b: BoardS; ms: number }> = ({ b, ms }) => (
  <>
    <BoardHead tab={b.tab} />
    {b.tab === "runs" ? <RunsList rows={b.runs} ms={ms} /> : (
    <div className="bcols">
      {COLS.map(([k, name]) => {
        const ids = b.cols[k];
        const need = ids.filter((id) => b.cards[id].mkAt != null).length;
        const hit = k === "done" ? fadeVal(b.hit, ms, 300) : 0;
        return (
          <div className="bcol" data-col={k} key={k} style={hit > 0 ? {
            background: `color-mix(in srgb, var(--c-claude) ${10 * hit}%, transparent)`,
            boxShadow: `inset 0 0 0 1.5px color-mix(in srgb, var(--c-claude) ${60 * hit}%, transparent)`,
          } : undefined}>
            <div className="bch"><i className={`cd ${k}`} />{name}<span className="cnt">{ids.length}</span>
              <span className="need">{k === "stop" && need ? `${need} need${need === 1 ? "s" : ""} permission` : ""}</span></div>
            <div className="bcards">
              {ids.length
                ? ids.map((id, idx) => <Card key={id} c={b.cards[id]} board={b} pos={{ col: k, idx }} ms={ms} />)
                : <div className="bempty">{k === "done" ? "Nothing marked done" : "No sessions"}</div>}
            </div>
          </div>
        );
      })}
    </div>)}
  </>
);

// A tab's panes: a Claude session, a page it opened beside itself, or two sessions. A new pane takes half of the first one's place.
const web = (w: WebS, ms: number) => {
  const ranged = w.rangeAt != null, shipped = w.exportAt != null;
  const ring = (at: number | null) => at != null && ms - at < 700
    ? <span className="wring" style={{ animationName: "ha-ring", animationDuration: "650ms", animationTimingFunction: "ease-out", animationFillMode: "both", ...seek(ms - at) }} /> : null;
  const bars = [38, 52, 44, 61, 70, 58, 66, 80, 74, 69, 88, 92];
  return (
    <>
      <div className="wp-title">Orders</div>
      <div className="wp-chips">
        <span className="wp-chip">Last 7 days</span>
        <span className={`wp-chip${ranged ? " on" : ""}`}>Last 30 days{ring(w.rangeAt)}</span>
        <span className="wp-chip">This year</span>
      </div>
      <div className="wp-chart">
        {ranged
          ? bars.map((h, i) => <i key={i} style={{ height: h + "%", animationName: "ha-grow", animationDuration: "400ms", animationDelay: `${i * 18 - (ms - w.rangeAt!)}ms`, animationFillMode: "both", animationPlayState: "paused" }} />)
          : <span className="wp-empty">Choose a date range</span>}
      </div>
      <div className="wp-foot">
        <span className={`wp-btn${ranged ? " ok" : ""}`} style={shipped && ms - w.exportAt! < 300 ? { transform: "scale(.94)" } : undefined}>Export{ring(w.exportAt)}</span>
      </div>
    </>
  );
};

const splitLeft = (t: TabS, ms: number) => {
  if (t.panes.length < 2) return 1;
  const p = t.panes[1], final = p.kind === "web" ? 0.56 : 0.5;
  return 1 - (1 - final) * cubic(0.25, 0.8, 0.25, 1, (ms - p.at) / 450);
};
const TabView: React.FC<{ t: TabS; ms: number }> = ({ t, ms }) => {
  const left = splitLeft(t, ms);
  return (
    <>
      <div className="hdr"><div className="tabs"><span className="tabx on">{t.name}</span><span className="tabx">+</span></div>
        {t.pills.map((p) => <Pill key={p} t={p} />)}</div>
      <hr className="hr" />
      <div className="tpanes" style={{ height: L.paneH }}>
        {t.panes.map((p, i) => {
          const share = i === 0 ? left : 1 - left;
          if (share <= 0.001) return null;
          const lines = p.lines.map((l, j) => <div key={j} className="ln" style={seek(ms - l.at)} dangerouslySetInnerHTML={{ __html: l.html }} />);
          const fade = i === 0 ? 1 : Math.min(1, Math.max(0, (ms - p.at) / 220));
          return (
            <div key={i} className={`tpane ${p.kind}`} style={{ flex: `0 0 calc(${share * 100}% - ${i === 0 && t.panes.length > 1 ? 1 : 1}px)`, opacity: fade }}>
              {p.kind === "claude"
                ? <><div className="pk"><Ic id="i-sparkle" />Claude Code</div>{lines}</>
                : <div className="wp-in"><div className="pk"><Ic id="i-globe" />Web page</div><div className="url">{t.web!.url}</div>{web(t.web!, ms)}
                    {t.web!.savedAt != null && <div className="wp-saved" style={seek(ms - t.web!.savedAt)}>Saved report.csv to Downloads</div>}</div>}
            </div>
          );
        })}
      </div>
    </>
  );
};

const Bar: React.FC<{ s: Snap; ms: number }> = ({ s, ms }) => {
  const mag = s.q[0] === "!";
  return (
    <div className="bar ha-bar"><Ic id={mag ? "i-search" : "i-sparkle"} className={mag ? "" : "claude"} />
      <span className="q">{s.q}<span className="caret" style={seek(ms - s.barAt)} />{!s.q && <span className="ph">{"Ask Claude Code…   ! commands"}</span>}</span></div>
  );
};

export const Panel: React.FC<{ ms: number }> = ({ ms }) => {
  const tl = timeline();
  const s = snapAt(tl, ms);
  const view = seek(ms - s.viewAt);
  return (
    <div className="mock" style={{ width: L.appW }}>
      <div className="app hero-app ha-app" data-view={s.view} style={{ width: L.appW, height: panelHeight(tl, ms) }}>
        <div className="ha-in">
          <Bar s={s} ms={ms} />
          <div className="hav hav-prompt" style={view}>
            {s.dom.map((d) => <Row key={d.item.k} d={d} ms={ms} />)}
          </div>
          <div className="hav hav-tab" style={view}>{s.tab && <TabView t={s.tab} ms={ms} />}</div>
          <div className="hav hav-board" style={view}><Board b={s.board} ms={ms} /></div>
        </div>
      </div>
    </div>
  );
};

export type { PItem };
