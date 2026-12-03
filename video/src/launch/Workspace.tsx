// The page's Workspace demo (site/src/page.html, "Workspace demo"), as a function of the scene's time in seconds.
// Order here: a Claude tab, a terminal beside it, the file tree and a file, then a Scratch page with a chart.
import React from "react";
import { Ic } from "../Icons";
import { ease } from "../hero/timeline";
import { fin, shown } from "./util";

const E = {
  term: 2.7, tree: 3.3, hit: 3.7, file: 3.9, treeOff: 5.15, scratch: 5.2,
  pick1: [1.55, 2.6] as const, pick2: [4.2, 5.15] as const,
};

const Pane: React.FC<{ cls: string; k: string; label: string; icon: string; at: number; t: number; style?: React.CSSProperties; children?: React.ReactNode }> =
  ({ cls, k, label, icon, at, t, style, children }) => {
    const v = fin(t, at, 0.35);
    return (
      <div className={`pane ${cls}`} style={{ "--k": k, opacity: v, transform: `scale(${0.97 + 0.03 * v})`, ...style } as React.CSSProperties}>
        <div className="pk"><Ic id={icon} />{label}</div><br />{children}
      </div>
    );
  };

const Ln: React.FC<{ t: number; at: number; html: string }> = ({ t, at, html }) =>
  t < at ? null : <div style={{ opacity: fin(t, at, 0.25) }} dangerouslySetInnerHTML={{ __html: html }} />;

const Pick: React.FC<{ t: number; on: readonly [number, number]; choose: "Terminal" | "Scratch" }> = ({ t, on, choose }) => {
  const v = Math.min(fin(t, on[0], 0.2), 1 - fin(t, on[1], 0.2));
  if (v <= 0) return null;
  const sel = t > on[0] + 0.45;
  const rows: [string, string, string][] = [["Claude Code", "claude", "i-sparkle"], ["Terminal", "terminal", "i-terminal"], ["Browser", "web", "i-globe"], ["Scratch", "app", "i-align"]];
  return (
    <div className="wsa-pick" style={{ opacity: v, transform: `translate(-50%, ${(1 - v) * -8}px)` }}>
      {rows.map(([n, cls, ic]) => (
        <div key={n} className={`row${sel && n === choose ? " sel" : ""}`}><span className={`tile ${cls}`}><Ic id={ic} /></span><div className="t1">{n}</div></div>
      ))}
    </div>
  );
};

export const Workspace: React.FC<{ t: number }> = ({ t }) => {
  const hasTerm = t >= E.term, hasFile = t >= E.file, hasScratch = t >= E.scratch;
  const treeW = 122 * Math.min(fin(t, E.tree, 0.35), 1 - fin(t, E.treeOff, 0.35));
  const bars: [string, number, boolean, string][] = [["uploads", 62, true, "41 s"], ["billing", 22, false, "14 s"], ["auth", 13, false, "8 s"], ["search", 8, false, "5 s"]];
  const tab2 = fin(t, 0.05, 0.3);
  return (
    <div className="mock lv-ws" style={{ width: 760 }}>
      <div className="app" style={{ width: 760 }}>
        <div className="hdr">
          <div className="tabs"><span className="tabx">Fix flaky upload test</span>
            <span className="tabx on" style={{ opacity: tab2, transform: `scale(${0.97 + 0.03 * tab2})` }}>Why are the tests slow</span></div>
          <span className="pill">#shop-api</span>
        </div>
        <hr className="hr" />
        <div className="wsa-body">
          <div className="wsa-panes" style={{ gridTemplateColumns: hasFile ? "minmax(0,1.1fr) minmax(0,1fr)" : "minmax(0,1fr)", gridTemplateRows: hasTerm ? "minmax(0,1fr) minmax(0,1fr)" : "minmax(0,1fr)" }}>
            <Pane cls="p-claude" k="#e8896a" label="Claude Code" icon="i-sparkle" at={-9} t={t} style={{ gridColumn: 1, gridRow: hasTerm ? 1 : "1 / -1" }}>
              {shown(t, 0.2) && <span className="you" style={{ opacity: fin(t, 0.2, 0.25) }}>› why are the tests slow?</span>}
              <Ln t={t} at={0.7} html='<span class="o">· ran bun test</span>' />
              <Ln t={t} at={1.2} html="uploads takes 41 s of the 68." />
              <Ln t={t} at={5.7} html='<span class="o">· drew a chart in Scratch</span>' />
            </Pane>
            {hasTerm && (
              <Pane cls="p-term" k="#73c78c" label="Terminal" icon="i-terminal" at={E.term} t={t} style={{ gridColumn: 1, gridRow: 2 }}>
                <Ln t={t} at={E.term + 0.1} html='<span class="g">$</span> bun test uploads' />
                <Ln t={t} at={E.term + 0.45} html='<span class="g">✓</span> retries after a timeout' />
                <Ln t={t} at={E.term + 0.8} html='<span class="g">✓</span> gives up after 3 tries' />
                <Ln t={t} at={E.term + 1.15} html='<span class="o">3 pass, 0 fail</span>' />
              </Pane>
            )}
            {hasFile && (
              <Pane cls="p-file" k="#e0b44c" label="retry.test.ts" icon="i-doc" at={E.file} t={t} style={{ gridColumn: 2, gridRow: hasScratch ? 1 : "1 / -1" }}>
                <div dangerouslySetInnerHTML={{ __html:
                  '<div><span class="c1">test</span>(<span class="c3">"retries after a timeout"</span>,</div><div>&nbsp;&nbsp;<span class="c1">async</span> () =&gt; {</div><div>&nbsp;&nbsp;<span class="c1">const</span> t = <span class="c2">useFakeTimer</span>()</div><div>&nbsp;&nbsp;<span class="c1">await</span> <span class="c2">upload</span>(file)</div><div>&nbsp;&nbsp;<span class="c2">expect</span>(t.calls).<span class="c2">toBe</span>(3)</div><div>})</div>' }} />
              </Pane>
            )}
            {hasScratch && (
              <Pane cls="p-scratch web" k="#6699fa" label="Scratch" icon="i-globe" at={E.scratch} t={t} style={{ gridColumn: 2, gridRow: 2 }}>
                <div className="wsa-bars">
                  {bars.map(([n, w, hot, s], i) => (
                    <div key={n}><span>{n}</span><i className={hot ? "hot" : ""} style={{ width: `${w}%`, transform: `scaleX(${ease((t - E.scratch - 0.25 - i * 0.08) / 0.5)})` }} />{s}</div>
                  ))}
                </div>
              </Pane>
            )}
          </div>
          <div className="wsa-col" style={{ width: treeW }}><div>
            <div className="wsa-frow dir">shop-api</div>
            <div className="wsa-frow">▾ uploads</div>
            <div className="wsa-frow in">retry.ts</div>
            <div className={`wsa-frow in${t >= E.hit ? " hit" : ""}`}>retry.test.ts</div>
            <div className="wsa-frow">▸ billing</div>
            <div className="wsa-frow">package.json</div>
          </div></div>
          <Pick t={t} on={E.pick1} choose="Terminal" />
          <Pick t={t} on={E.pick2} choose="Scratch" />
        </div>
      </div>
    </div>
  );
};
