import React from "react";
import { Composition } from "remotion";
import { Social } from "./Social";
import { FPS as LAUNCH_FPS, Launch, launchFrames } from "./launch/Launch";
import { LaunchThumbnail } from "./launch/Thumb";
import { FPS, totalFrames, Video, type Shape, type Theme } from "./Video";

const SIZES: Record<Shape, { width: number; height: number }> = {
  landscape: { width: 1920, height: 1080 },
  square: { width: 1080, height: 1080 },
};

const comp = (id: string, shape: Shape, theme: Theme) => (
  <Composition
    key={id}
    id={id}
    component={Video}
    durationInFrames={totalFrames()}
    fps={FPS}
    {...SIZES[shape]}
    defaultProps={{ shape, theme }}
  />
);

export const Root: React.FC = () => (
  <>
    {comp("Landscape", "landscape", "light")}
    {comp("Square", "square", "light")}
    {comp("LandscapeDark", "landscape", "dark")}
    {comp("SquareDark", "square", "dark")}
    <Composition id="Launch" component={Launch} durationInFrames={launchFrames()} fps={LAUNCH_FPS} width={1920} height={1080} />
    <Composition id="LaunchThumbnail" component={LaunchThumbnail} durationInFrames={1} fps={LAUNCH_FPS} width={1280} height={720} />
    <Composition id="Social" component={Social} durationInFrames={1} fps={FPS} width={1280} height={640} />
  </>
);
