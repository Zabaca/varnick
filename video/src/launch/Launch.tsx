// The Product Hunt launch video: seven scenes timed to the narration (timeline.json, written by scripts/launch-audio.ts),
// with the narration's words as captions. Silent here; scripts/render-launch.mjs mixes the narration and the music in.
// Find, together (messages, Runs) reuse the hero's panel; Workspace, computer and voice are the page's demos as functions of time.
import React from "react";
import { AbsoluteFill, spring, useCurrentFrame } from "remotion";
import { Fold, Ic, Sprite } from "../Icons";
import { Panel } from "../hero/Panel";
import { ease, L, snapAt, timeline } from "../hero/timeline";
import "../hero/hero.css";
import "../video.css";
import "./launch.css";
import tl from "./timeline.json";
import { Story } from "./Story";
import { Workspace } from "./Workspace";
import { clamp01, fin } from "./util";

export const FPS = 30;
export const launchFrames = () => Math.ceil(tl.total * FPS);
const XF = 0.28; // seconds a scene takes to fade in over the one before

type SceneId = "hook" | "find" | "workspace" | "computer" | "voice" | "together" | "end";
const TAGLINE = "Your Claude Code sessions, one keystroke away";

// A mockup centred on the stage, scaled from its top left corner.
const Anchored: React.FC<{ w: number; scale: number; top: number; children: React.ReactNode }> = ({ w, scale, top, children }) => (
  <div className="lv-anchor" style={{ left: (1920 - w * scale) / 2, top, transform: `scale(${scale})` }}>{children}</div>
);

// ---------- hook ----------
const HOOK_TABS: { t: string; p: string[]; s: string }[] = [
  { t: "Rename the billing module", p: ["#shop-api"], s: "Started 40 minutes ago" },
  { t: "Auth callback keeps bouncing back to sign-in", p: ["#shop-api"], s: "Started 5 weeks ago" },
  { t: "Add a date range to the dashboard", p: ["#shop-admin"], s: "Started last month" },
  { t: "Fix flaky upload test", p: ["#shop-api", "@reviewer"], s: "Started 2 days ago" },
  { t: "Update the install guide", p: ["#site"], s: "Started 3 hours ago" },
  { t: "Why is the build slow on CI", p: ["#infra"], s: "Started 2 weeks ago" },
  { t: "Notes on the redirect middleware", p: ["#shop-api"], s: "Started 2 months ago" },
];
const HookPanel: React.FC = () => (
  <div className="mock" style={{ width: L.appW }}>
    <div className="app hero-app" style={{ width: L.appW, height: 292 }}>
      <div className="bar"><Ic id="i-sparkle" className="claude" /><span className="q"><span className="caret" /><span className="ph" style={{ color: "var(--m-ter)" }}>{"Ask Claude Code…   ! commands"}</span></span></div>
      <hr className="hr" />
      <div className="lab">Tabs</div>
      {HOOK_TABS.map((r, i) => (
        <div key={r.t} className={`row${i === 0 ? " sel" : ""}`}><span className="tile claude"><Ic id="i-sparkle" /></span>
          <div className="stack"><div className="t1">{r.t}</div><div className="t2">{r.p.map((p) => <span key={p} className="pill">{p}</span>)}{r.s}</div></div></div>
      ))}
    </div>
  </div>
);

const Desktop: React.FC<{ children: React.ReactNode; dot?: number | null }> = ({ children, dot }) => (
  <div className="lv-desk">
    <div className="lv-mb"><b>Varnick</b><span>Tue 8:00 AM</span>
      <span className="lv-mb-icon"><Fold size={34} color="#1d1d1f" />{dot != null && dot > 0 && <i style={{ transform: `scale(${dot})` }} />}</span></div>
    {children}
  </div>
);

const TitleCard: React.FC<{ t: number }> = ({ t }) => {
  const f = t * FPS;
  const mark = spring({ frame: f, fps: FPS, config: { damping: 14, stiffness: 120 }, durationInFrames: 30 });
  const rise = (delay: number) => { const s = spring({ frame: f - delay, fps: FPS, config: { damping: 200 }, durationInFrames: 22 }); return { opacity: s, transform: `translateY(${(1 - s) * 22}px)` }; };
  return (
    <div className="vc-card" style={{ gap: 30, opacity: 1 - fin(t, 3.25, 0.5) }}>
      <div style={{ opacity: Math.min(1, mark * 1.4), transform: `scale(${0.7 + 0.3 * mark})` }}><Fold size={190} /></div>
      <h2 style={{ fontSize: 132, fontWeight: 600, letterSpacing: "-.02em", lineHeight: 1, ...rise(8) }}>Varnick</h2>
      <h1 style={{ fontSize: 60, fontWeight: 600, letterSpacing: "-.015em", lineHeight: 1.12, maxWidth: "16em", ...rise(18) }}>{TAGLINE}</h1>
    </div>
  );
};

const Hook: React.FC<{ t: number }> = ({ t }) => {
  const open = spring({ frame: (t - 3.55) * FPS, fps: FPS, config: { damping: 16, stiffness: 110 }, durationInFrames: 26 });
  const scale = 1.75 + 0.1 * clamp01((t - 3.6) / 6.6);
  return (
    <>
      <Desktop>
        <div style={{ opacity: clamp01(open * 1.3), transform: `translateY(${(1 - open) * -26}px)` }}>
          <Anchored w={L.appW} scale={scale} top={170}><HookPanel /></Anchored>
        </div>
      </Desktop>
      {t < 3.8 && <div style={{ position: "absolute", inset: 0 }}><TitleCard t={t} /></div>}
    </>
  );
};

// ---------- panel scenes ----------
const Find: React.FC<{ t: number }> = ({ t }) => (
  <div className="lv-stage"><Anchored w={L.appW} scale={2.2} top={150}><Panel ms={Math.min(6150, 300 + t * 1100)} /></Anchored></div>
);

const MenuStrip: React.FC<{ ms: number }> = ({ ms }) => {
  const mb = snapAt(timeline(), ms).mb;
  if (!mb) return null;
  const vis = ease((ms - mb.at) / 300), dot = mb.dot == null ? 0 : ease((ms - mb.dot) / 160);
  return (
    <div className="lv-mb" style={{ opacity: vis, background: "color-mix(in srgb, var(--bg) 70%, transparent)", borderBottom: "1px solid var(--edge)" }}>
      <span>Tue 8:00 AM</span>
      <span className="lv-mb-icon"><Fold size={34} color="var(--ink)" />{dot > 0 && <i style={{ transform: `scale(${dot})` }} />}</span>
    </div>
  );
};

const PHONE_AT = 4.9;
const Phone: React.FC = () => (
  <div className="mock lv-phone" style={{ width: 300 }}>
    <div className="phone">
      <div className="hd"><div><h4>Desk Mac</h4><p className="sub">This phone</p></div><span className="rb">Refresh</span></div>
      <span className="np">New session</span>
      <h5>Open sessions</h5>
      <div className="li"><b>Fix flaky upload test</b><div className="meta"><code>shop-api</code><span className="ag">reviewer</span></div><div className="ctl">Controlled on Desk Mac</div></div>
      <div className="li"><b>Rename the billing module</b><div className="meta"><code>shop-api</code></div><div className="ctl me">Last controlled on this phone</div></div>
      <h5>Recent</h5>
      <div className="li"><b>Update the install guide</b><div className="meta"><code>site</code><span>3 hours ago</span></div></div>
    </div>
  </div>
);

const Together: React.FC<{ t: number }> = ({ t }) => {
  // The words: "Sessions message each other," 2.0 to 3.6, "run on a schedule," 3.6 to 4.6, then the phone's. The Runs row turns to Needs you at 31906 ms of the hero script.
  const msgMs = Math.min(24300, 19900 + t * 1200);
  const runMs = Math.min(33300, 30100 + Math.max(0, t - 3.3) * 2400);
  const runsIn = fin(t, 3.25, 0.2), phoneIn = fin(t, PHONE_AT, 0.3);
  return (
    <div className="lv-stage">
      <Anchored w={L.appW} scale={2.2} top={150}><Panel ms={msgMs} /></Anchored>
      {t >= 3.25 && (
        <div style={{ position: "absolute", inset: 0, opacity: runsIn, background: "var(--panel)" }}>
          <MenuStrip ms={runMs} />
          <Anchored w={L.appW} scale={2.2} top={150}><Panel ms={runMs} /></Anchored>
        </div>
      )}
      {t >= PHONE_AT && (
        <div style={{ position: "absolute", inset: 0, opacity: phoneIn, background: "var(--panel)" }}>
          <Anchored w={300} scale={1.62} top={30}>
            <div style={{ transform: `translateY(${(1 - phoneIn) * 40}px)` }}><Phone /></div>
          </Anchored>
        </div>
      )}
    </div>
  );
};

// ---------- the rest ----------
const Work: React.FC<{ t: number }> = ({ t }) => (
  <div className="lv-stage"><Anchored w={760} scale={2.2} top={150}><Workspace t={t} /></Anchored></div>
);
const StoryScene: React.FC<{ part: "computer" | "voice"; t: number }> = ({ part, t }) => (
  <div className="lv-stage"><Anchored w={780} scale={2.3} top={120}><Story part={part} t={t} /></Anchored></div>
);

const End: React.FC<{ t: number }> = ({ t }) => {
  const f = t * FPS;
  const mark = spring({ frame: f, fps: FPS, config: { damping: 14, stiffness: 120 }, durationInFrames: 30 });
  const rise = (delay: number) => { const s = spring({ frame: f - delay, fps: FPS, config: { damping: 200 }, durationInFrames: 22 }); return { opacity: s, transform: `translateY(${(1 - s) * 22}px)` }; };
  return (
    <div className="vc-card" style={{ gap: 34, paddingBottom: 110 }}>
      <div style={{ opacity: Math.min(1, mark * 1.4), transform: `scale(${0.7 + 0.3 * mark})` }}><Fold size={170} /></div>
      <h2 style={{ fontSize: 124, fontWeight: 600, letterSpacing: "-.02em", lineHeight: 1, ...rise(6) }}>varnick.com</h2>
      <p style={{ fontSize: 34, color: "var(--ink)", lineHeight: 1.4, ...rise(14) }}>Free · Apple silicon Mac, macOS 14 or later · the Claude Code CLI</p>
      <p style={{ fontSize: 24, color: "var(--muted)", lineHeight: 1.4, ...rise(20) }}>Source available. Not affiliated with or endorsed by Anthropic.</p>
    </div>
  );
};

const SCENE: Record<SceneId, React.FC<{ t: number }>> = {
  hook: Hook, find: Find, workspace: Work, computer: (p) => <StoryScene part="computer" {...p} />,
  voice: (p) => <StoryScene part="voice" {...p} />, together: Together, end: End,
};

// ---------- captions: the narration's words, a clause at a time, spread over the clip by length ----------
const chunks = (vo: string): string[] => {
  const parts = vo.split(/(?<=[,:.])\s+/);
  const out: string[] = [];
  for (const p of parts) {
    if (out.length && out[out.length - 1].length < 18) out[out.length - 1] += " " + p;
    else out.push(p);
  }
  if (out.length > 1 && out[out.length - 1].length < 18) out.splice(-2, 2, out[out.length - 2] + " " + out[out.length - 1]);
  return out;
};
const CAPS = tl.scenes.map((s) => {
  const cs = chunks(s.vo), total = cs.reduce((n, c) => n + c.length, 0);
  let acc = 0;
  return cs.map((text) => { const from = s.voStart + (acc / total) * s.voDur - 0.05; acc += text.length; return { text, from, to: s.voStart + (acc / total) * s.voDur }; });
}).flat();

const Caption: React.FC<{ t: number }> = ({ t }) => {
  const i = CAPS.findLastIndex((c) => t >= c.from);
  if (i < 0) return null;
  const c = CAPS[i], last = i === CAPS.length - 1 || CAPS[i + 1].from - c.to > 0.5;
  const v = Math.min(fin(t, c.from, 0.18), last ? 1 - fin(t, c.to + 0.35, 0.3) : 1);
  if (v <= 0) return null;
  return <div className="lv-cap" style={{ opacity: v, transform: `translateY(${(1 - v) * 8}px)` }}>{c.text}</div>;
};

export const Launch: React.FC = () => {
  const t = useCurrentFrame() / FPS;
  const i = tl.scenes.findLastIndex((s) => t >= s.start);
  const cur = tl.scenes[i], prev = tl.scenes[i - 1];
  const inV = prev ? fin(t, cur.start, XF) : 1;
  const View = (s: (typeof tl.scenes)[number]) => { const C = SCENE[s.id as SceneId]; return <C t={t - s.start} />; };
  return (
    <AbsoluteFill className="vc" style={{ colorScheme: "light" }}>
      <Sprite />
      {prev && inV < 1 && <AbsoluteFill key={prev.id}>{View(prev)}</AbsoluteFill>}
      <AbsoluteFill key={cur.id} style={{ opacity: inV }}>{View(cur)}</AbsoluteFill>
      <div className="lv-band" />
      <Caption t={t} />
    </AbsoluteFill>
  );
};
