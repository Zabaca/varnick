// The page's story demo (site/src/page.html, the story section's demo), as a function of the scene's time in seconds:
// "computer" is its first part (a session uses the Simulator), "voice" its second and third (a spoken request, the
// spoken answer, the transcript). No password is ever typed: the form has an email and a name.
import React from "react";
import { sceneSvg } from "./sceneSvg";
import { clamp01, fin } from "./util";

// A transcript line. The strip is narrow here, so a line wraps: no column padding.
const T = (t: string, who: string, cls?: string) => `<span>${t}</span> <em${cls ? ` class="${cls}"` : ""}>${who}</em> `;
const typed = (s: string, t: number, at: number, perSec: number) => s.slice(0, Math.max(0, Math.floor((t - at) * perSec)));

const EMAIL_PLUS = "sam+test@example.com", EMAIL_OK = "sam@example.com", NAME = "Sam Rivera";
interface Line { at: number; html: string }

function computer(t: number) {
  const lines: Line[] = [
    { at: 0.4, html: "<em>› try signing up in the Simulator</em>" },
    { at: 3.7, html: "· looked at the Simulator window" },
    { at: 5.7, html: "· typed an email and a name" },
    { at: 6.5, html: '· clicked "Continue"' },
    { at: 7.4, html: "<em>Continue does nothing: the email check rejects a plus sign.</em>" },
  ];
  const email = typed(EMAIL_PLUS, t, 4.5, 36), name = typed(NAME, t, 5.2, 30);
  const arrow = Math.min(fin(t, 5.9, 0.25), 1 - fin(t, 7.1, 0.25)); // on screen for 1.2 s
  return { lines, scene: { email, name, welcome: false, arrow } };
}

function voice(t: number) {
  const wave = (on: boolean) => on
    ? `<span class="wave">${[0, 1, 2].map((i) => `<i style="transform:scaleY(${(0.3 + 0.7 * Math.abs(Math.sin(t * 9 + i * 1.3))).toFixed(2)})"></i>`).join("")}</span>` : "";
  const dot = (on: boolean) => (on ? `<i class="dot" style="opacity:${Math.floor(t * 2) % 2 === 0 ? 1 : 0.25}"></i>` : "");
  const mic = (live: boolean) => T("14:02:11", "mic") + "Hey Varnick, try it without the plus sign" + dot(live);
  const varnick = (live: boolean) => T("14:02:24", "varnick", "v") + "That works. The plus sign was the problem." + wave(live);
  let lines: Line[];
  if (t < 4.8) {
    lines = [{ at: 0.6, html: mic(t < 1.9) }, { at: 3.6, html: varnick(t < 4.7) }];
  } else {
    lines = [
      { at: 4.8, html: '<div class="hd" style="display:block">Transcript · Today</div>' },
      { at: 5.1, html: T("13:40:52", "system", "s") + "so can we say the 12th for the launch?" },
      { at: 5.4, html: T("13:41:03", "mic") + "The 12th works if signup is fixed." },
      { at: 5.8, html: mic(false) },
      { at: 5.8, html: varnick(false) },
    ];
  }
  const email = t < 1.9 ? EMAIL_PLUS : EMAIL_OK;
  const arrow = Math.min(fin(t, 2.1, 0.25), 1 - fin(t, 3.3, 0.25)); // on screen for 1.2 s
  return { lines, scene: { email, name: NAME, welcome: t >= 3.4, arrow: clamp01(arrow) } };
}

export const Story: React.FC<{ part: "computer" | "voice"; t: number }> = ({ part, t }) => {
  const { lines, scene } = part === "computer" ? computer(t) : voice(t);
  return (
    <div className="mock lv-story" style={{ width: 780 }}>
      <div className="app" style={{ width: 780 }}>
        <div className="scene" dangerouslySetInnerHTML={{ __html: sceneSvg(scene) }} />
        <div className="tr va-strip">
          {lines.filter((l) => t >= l.at).map((l, i) => (
            <div key={i} style={{ opacity: fin(t, l.at, 0.25) }} dangerouslySetInnerHTML={{ __html: l.html }} />
          ))}
        </div>
      </div>
    </div>
  );
};
