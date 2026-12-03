# Varnick on Product Hunt

Everything for the launch form at producthunt.com/posts/new, in the order the form asks for it. Post from a personal
account (company accounts are not allowed) that is at least a week old. Launches go live at 12:01 AM Pacific.

## Name

```
Varnick
```

## Tagline (45 / 60)

```
Your Claude Code sessions, one keystroke away
```

Alternatives: `A floating panel for Claude Code on your Mac` (44) · `Claude Code sessions that use your Mac, talk and team up` (56)

## Description (248 / 260)

```
Varnick is a floating panel for Claude Code on the Mac. Find any session by describing it, and split it beside a terminal, a page or a file. Sessions can use your Mac, talk with you, message each other and run on a schedule. Free, source available.
```

## Links

| Field | Value |
|---|---|
| Website | `https://varnick.com` |
| GitHub | `https://github.com/Zabaca/varnick` |
| Pricing | Free |
| Open source | No. Source available under the Functional Source License (Fair Source); leave the open source box unticked. |

## Launch tags (up to 3)

Developer Tools · Artificial Intelligence · Mac.

## Thumbnail

`thumbnail.png`: 240×240, the Varnick mark.

## Gallery (upload in this order)

The first image is also the launch's social preview. Each is 2540×1520 (Product Hunt's 1270×760 at 2×) and under 250 KB.

1. `gallery/01-sessions.png`: the pitch, with the panel finding a session
2. `gallery/02-workspace.png`: a session beside a web page and a terminal
3. `gallery/03-computer-use.png`: a session uses the Mac, not only a browser
4. `gallery/04-voice.png`: "Hey Varnick", a spoken answer and the transcript
5. `gallery/05-together.png`: sessions message each other, run on a schedule, and reach other Macs and the phone
6. `gallery/06-download.png`: free for the Mac, at varnick.com

The slides' words (headline in two lines, the second in the accent colour):

| Slide | Kicker | Headline | Under it |
|---|---|---|---|
| 01 | For Claude Code, on the Mac | Your Claude Code sessions, / one keystroke away. | A floating panel for Claude Code: sessions, terminals and web pages side by side, and every session you've had one search away. |
| 02 | Workspace | Keep a session next to / what it works on. | Split a tab into panes: a Claude Code session beside a terminal, a web page, a file, or a small web app of your own. |
| 03 | Computer use | A session that uses your Mac, / not only a browser. | It looks at any window, then clicks, types and drags in it. |
| 04 | Voice and transcripts | Say "Hey Varnick". / It answers aloud, and keeps the transcript. | What you say, what it says and what your Mac plays is written down as you go. |
| 05 | More in Varnick | Sessions that work together, / wherever you are. | Four cards: Messages (one session asks another), Automations (a prompt on a schedule), Peers (a session on another Mac or a Linux machine), Phone (your sessions on your phone). |
| 06 | Free · source available | Download it for your Mac. | `varnick.com`, then: Apple silicon Mac · macOS 14 or later · the Claude Code CLI. Not affiliated with or endorsed by Anthropic. |

## Video

`video/varnick-launch.mp4` (60.8 s, 1920×1080, 30 fps, narrated, captioned). Product Hunt takes a YouTube link only:
upload it to YouTube (public or unlisted, not private) and paste the URL. Suggested YouTube title: `Varnick: your
Claude Code sessions, one keystroke away`. YouTube thumbnail: `video/youtube-thumbnail.png` (1280×720).

Uploaded 2026-12-02, unlisted until launch day: `https://youtu.be/OPlHKIvHaoo`. Paste that address into the form's video field. The custom thumbnail is not set yet (the channel must be verified first).

The narration, one line per scene (the captions show the same words):

| Scene | Picture | Narration |
|---|---|---|
| hook | the title, then the panel opening over a desktop | If you run Claude Code all day, you know the feeling: ten sessions, and no idea where anything is. Varnick puts them one keystroke away. |
| find | the panel finds an old session from a few words | Describe what you were doing, and return reopens the session, right where you left it. |
| workspace | a tab splits: a file, a live page, a terminal | Split a tab, and put a session beside a terminal, a file, or a live web page. |
| computer | a session fills in a form in a phone simulator and clicks | A session can use your whole Mac, not only a browser. It looks at a window, then clicks and types. |
| voice | a spoken request, the spoken answer, the transcript | Say "Hey Varnick", and ask out loud. It answers aloud, and keeps the transcript. |
| together | one session messages another; a scheduled run; the phone | Sessions message each other, run on a schedule, and reach you on your other Macs and your phone. |
| end | the mark, varnick.com | Varnick. Free to download for the Mac, at varnick dot com. |

Everything shown is made up, as on the site. The video is the `Launch` composition of the Remotion project in `video/` at the repository root; its README says how to re-render it and its narration (ElevenLabs, the voice Brian).

## Maker's first comment

Written by the maker, in his own words, the moment the launch goes live. Not kept here.

## Regenerating the images

`source/gallery.html` holds the six slides (one `.slide` each, 1270x760 CSS pixels); its tokens and mock pictures are
copied from `site/src/page.html`, so change the site's wording or pictures there first and copy them across.
`source/render.mjs` screenshots each slide at 2x into `gallery/<id>.png`, reduces each to 256 colours with ImageMagick
(that keeps every file under 250 KB), and makes `thumbnail.png` from `source/thumbnail.svg` with `rsvg-convert`.

```
PLAYWRIGHT=/path/to/node_modules/playwright/index.mjs node docs/launch/product-hunt/source/render.mjs
```

Needs Playwright with its Chromium, `magick` and `rsvg-convert` on the path.
