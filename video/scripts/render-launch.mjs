// Renders the Product Hunt launch video and its YouTube thumbnail into docs/launch/product-hunt/video/.
//
//   node scripts/render-launch.mjs            # silent video, then the mix, then the thumbnail
//   node scripts/render-launch.mjs video      # just the video (silent render, then the mix)
//   node scripts/render-launch.mjs mix        # just the mix, from out/launch-silent.mp4 (after a change to the audio)
//   node scripts/render-launch.mjs thumbnail  # just the thumbnail
//
// The narration and the music are made by scripts/launch-audio.ts (it needs the ElevenLabs key in the environment, and
// only for clips that do not exist yet). The mix: music low under everything, faded in and out; each scene's narration
// at its voStart (src/launch/timeline.json).
import { spawnSync } from "node:child_process";
import { mkdirSync, readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const dest = join(root, "..", "docs", "launch", "product-hunt", "video");
const audio = join(dest, "audio");
const out = join(root, "out");
mkdirSync(out, { recursive: true });
const timeline = JSON.parse(readFileSync(join(root, "src", "launch", "timeline.json"), "utf8"));

const run = (cmd, args) => {
  console.log(`$ ${cmd} ${args.join(" ")}`);
  const r = spawnSync(cmd, args, { cwd: root, stdio: "inherit" });
  if (r.status !== 0) process.exit(r.status ?? 1);
};
const remotion = (...args) => run(join(root, "node_modules/.bin/remotion"), args);

const want = new Set(process.argv.slice(2));
if (!want.size) ["video", "thumbnail"].forEach((w) => want.add(w));

const silent = join(out, "launch-silent.mp4");
if (want.has("video")) remotion("render", "src/index.ts", "Launch", silent, "--codec=h264", "--crf=16", "--pixel-format=yuv420p");

if (want.has("video") || want.has("mix")) {
  const inputs = ["-i", silent, "-i", join(audio, "music.mp3")];
  const total = timeline.total;
  const parts = [`[1:a]volume=0.16,afade=t=in:d=1,afade=t=out:st=${(total - 2.5).toFixed(2)}:d=2.5,atrim=0:${total}[music]`];
  const mix = ["[music]"];
  let n = 2;
  for (const s of timeline.scenes) {
    inputs.push("-i", join(audio, `vo-${s.id}.mp3`));
    const ms = Math.round(s.voStart * 1000);
    parts.push(`[${n}:a]loudnorm=I=-16:TP=-1.5,adelay=${ms}|${ms}[v${n}]`);
    mix.push(`[v${n}]`);
    n++;
  }
  parts.push(`${mix.join("")}amix=inputs=${mix.length}:normalize=0:duration=first,alimiter=limit=0.95[a]`);
  run("ffmpeg", [
    "-hide_banner", "-loglevel", "error", "-y", ...inputs, "-filter_complex", parts.join(";"), "-map", "0:v", "-map", "[a]",
    "-c:v", "libx264", "-preset", "slow", "-crf", "23", "-pix_fmt", "yuv420p", "-r", "30",
    "-c:a", "aac", "-b:a", "160k", "-ar", "44100", "-t", String(total), "-movflags", "+faststart", join(dest, "varnick-launch.mp4"),
  ]);
}

if (want.has("thumbnail")) remotion("still", "src/index.ts", "LaunchThumbnail", join(dest, "youtube-thumbnail.png"));
