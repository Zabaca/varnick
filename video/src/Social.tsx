// The repository's social preview, 1280x640 (GitHub's size; it trims edges in places, so nothing sits within 40px of one).
// The panel is the hero's own, frozen on the scene where a session has opened a page, read it and exported from it. Made-up data only.
import React from "react";
import { AbsoluteFill } from "remotion";
import { Fold, Sprite } from "./Icons";
import { Panel } from "./hero/Panel";
import { L, timeline } from "./hero/timeline";
import "./hero/hero.css";
import "./video.css";

const SCALE = 0.84;

export const Social: React.FC = () => {
  const saved = timeline().snaps.find((s) => s.tab?.web?.savedAt != null)!;
  const ms = saved.tab!.web!.savedAt! + 900;
  return (
    <AbsoluteFill className="vc" style={{ colorScheme: "light" }}>
      <Sprite />
      <div style={{ position: "absolute", left: 80, top: 78, display: "flex", alignItems: "center", gap: 20, fontFamily: "var(--head)", fontWeight: 700, fontSize: 52 }}>
        <Fold size={60} />Varnick
      </div>
      <h1 style={{ position: "absolute", left: 80, top: 190, width: 450, margin: 0, fontFamily: "var(--head)", fontWeight: 600, fontSize: 54, lineHeight: 1.1, letterSpacing: "-.015em", color: "var(--ink)" }}>
        Your Claude sessions, one keystroke away
      </h1>
      <p style={{ position: "absolute", left: 80, top: 430, width: 450, margin: 0, fontSize: 25, lineHeight: 1.4, color: "var(--muted)" }}>
        Claude Code, terminals and web pages side by side on your Mac.
      </p>
      <div style={{ position: "absolute", left: 80, bottom: 72, font: "600 24px var(--mono)", color: "var(--muted)" }}>github.com/Zabaca/varnick</div>
      <div style={{ position: "absolute", left: 1200 - L.appW * SCALE, top: 170, transformOrigin: "top left", transform: `scale(${SCALE})` }}>
        <Panel ms={ms} />
      </div>
      <div style={{ position: "absolute", left: 0, right: 0, bottom: 0, height: 18, background: "var(--accent)" }} />
    </AbsoluteFill>
  );
};
