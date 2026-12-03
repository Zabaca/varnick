// The launch video's sound, from ElevenLabs: one narration clip per scene (src/launch/scenes.json) and a music bed.
// Then it times the video to the narration: each scene lasts its clip plus a breath, written to
// src/launch/timeline.json, which the Launch composition and render-launch.mjs read.
//
//   ELEVEN_LABS_API=<the key, from the environment> bun scripts/launch-audio.ts [id...]
//
// Files that exist are kept (ElevenLabs is not deterministic, and every call costs credits); naming an id, or
// "music", remakes it. With no key, it only rewrites timeline.json from the clips already made.

import { existsSync, mkdirSync, writeFileSync } from 'node:fs'
import { spawnSync } from 'node:child_process'

const HERE = import.meta.dir
const OUT = `${HERE}/../../docs/launch/product-hunt/video/audio`
const API = 'https://api.elevenlabs.io/v1'
// Brian, ElevenLabs' deep, steady standard voice.
const VOICE = { id: 'nPczCjzI2devNBz1zQrb', settings: { stability: 0.55, similarity_boost: 0.75, style: 0.2 } }
const LEAD = 0.5 // seconds of picture before a scene's narration starts
const TAIL = 0.9 // seconds after it ends
const END_TAIL = 2.2 // the end card stays a little longer

// vo is what the captions show; say, when given, is what the narrator reads (a respelling).
type Scene = { id: string; vo: string; say?: string; min?: number; lead?: number }
const scenes: Scene[] = await Bun.file(`${HERE}/../src/launch/scenes.json`).json()
const key = process.env.ELEVEN_LABS_API
const remake = new Set(process.argv.slice(2))
mkdirSync(OUT, { recursive: true })
let calls = 0

async function make(name: string, url: string, body: object) {
  const path = `${OUT}/${name}.mp3`
  if (existsSync(path) && !remake.has(name)) return
  if (!key) throw new Error(`${name}.mp3 is missing and ELEVEN_LABS_API is not set`)
  calls++
  const res = await fetch(`${API}${url}`, {
    method: 'POST',
    headers: { 'xi-api-key': key, 'Content-Type': 'application/json', Accept: 'audio/mpeg' },
    body: JSON.stringify(body),
  })
  if (!res.ok) throw new Error(`${name}: ${res.status} ${await res.text()}`)
  writeFileSync(path, Buffer.from(await res.arrayBuffer()))
  console.log(`made ${name}.mp3`)
}

function seconds(path: string): number {
  const r = spawnSync('ffprobe', ['-v', 'error', '-show_entries', 'format=duration', '-of', 'csv=p=0', path])
  return Number(r.stdout.toString().trim())
}

for (const s of scenes) {
  await make(`vo-${s.id}`, `/text-to-speech/${VOICE.id}?output_format=mp3_44100_128`, {
    text: s.say ?? s.vo,
    model_id: 'eleven_multilingual_v2',
    voice_settings: VOICE.settings,
  })
}

let t = 0
const timeline = scenes.map((s, i) => {
  const vo = seconds(`${OUT}/vo-${s.id}.mp3`)
  const scene = {
    id: s.id,
    start: +t.toFixed(3),
    dur: +Math.max((s.lead ?? LEAD) + vo + (i === scenes.length - 1 ? END_TAIL : TAIL), s.min ?? 0).toFixed(3),
    voStart: +(t + (s.lead ?? LEAD)).toFixed(3),
    voDur: +vo.toFixed(3),
    vo: s.vo,
  }
  t += scene.dur
  return scene
})
const total = +t.toFixed(3)

await make('music', '/music?output_format=mp3_44100_128', {
  prompt:
    'Calm, warm instrumental for a developer tool product video: soft electric piano, light brushed drums, gentle ' +
    'bass, steady and optimistic, unobtrusive under a narrator, no vocals, ends with a soft resolved chord',
  music_length_ms: Math.ceil(total + 1) * 1000,
})

writeFileSync(`${HERE}/../src/launch/timeline.json`, JSON.stringify({ total, scenes: timeline }, null, 2) + '\n')
console.log(`ElevenLabs calls this run: ${calls}`)
console.log(`timeline.json: ${total} s, ${timeline.map((s) => `${s.id} ${s.dur}`).join(' · ')}`)
