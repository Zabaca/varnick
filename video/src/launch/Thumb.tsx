// The YouTube thumbnail, 1280x720: the mark, the name, the tagline, and a piece of the panel finding a session.
import React from "react";
import { AbsoluteFill } from "remotion";
import { Fold, Sprite } from "../Icons";
import { Panel } from "../hero/Panel";
import "../hero/hero.css";
import "../video.css";

export const LaunchThumbnail: React.FC = () => (
  <AbsoluteFill className="vc" style={{ colorScheme: "light" }}>
    <Sprite />
    <div style={{ position: "absolute", left: 70, top: 62, display: "flex", alignItems: "center", gap: 24, fontFamily: "var(--head)", fontWeight: 700, fontSize: 70 }}>
      <Fold size={80} />Varnick
    </div>
    <h1 style={{ position: "absolute", left: 70, top: 215, width: 560, margin: 0, fontFamily: "var(--head)", fontWeight: 600, fontSize: 72, lineHeight: 1.08, letterSpacing: "-.02em", color: "var(--ink)" }}>
      Your Claude Code sessions, one keystroke away
    </h1>
    <div style={{ position: "absolute", left: 640, top: 330, transformOrigin: "top left", transform: "scale(1.12)" }}>
      <div style={{ filter: "drop-shadow(0 30px 40px rgba(60,40,20,.25))" }}><Panel ms={2800} /></div>
    </div>
    <div style={{ position: "absolute", left: 0, right: 0, bottom: 0, height: 22, background: "var(--accent)" }} />
  </AbsoluteFill>
);
