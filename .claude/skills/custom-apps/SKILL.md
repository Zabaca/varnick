---
name: custom-apps
description: Custom apps for Varnick, local Bun web servers that open in a pane from the split picker. Use when making, changing or debugging a custom app, writing a `varnick.json`, or working in a `.varnick/custom-apps` folder.
---

# Custom apps

A custom app is a local web server the user writes, in a folder of its own. Varnick lists it in the split picker (⌘⇧E / ⌘⇧O), runs it when picked, and shows it in a web pane. There are three Varnick calls, below (send text to the session, hand over a secret, bring up a session), and no other API: everything else the app knows comes from its environment. For why it is shaped this way read `adr-0005.md` in this folder (and `adr-0049.md` and `adr-0062.md` for the first and last of the calls); for the term, **Custom app** in `CONTEXT.md` in this folder (both are links into the Varnick repo, whose root is `"$(readlink ~/.claude/skills/custom-apps)/../../.."`).

## Make one

1. Make `<project>/.varnick/custom-apps/<name>/` (this project only) or `~/.varnick/custom-apps/<name>/` (every project).
2. Write `varnick.json` and the entry file below.
3. Run the entry by hand (see Test). Done when `curl` returns the page and the printed variables are the ones you set.
4. Ask the user to open the picker in a Varnick pane. Done when the app's tile is there; no restart is needed.

Minimal app, `varnick.json`:

```json
{ "name": "Hello", "icon": "hand.wave", "key": "h", "entry": "server.ts" }
```

`server.ts`:

```ts
const server = Bun.serve({
  hostname: "127.0.0.1",
  port: Number(process.env.PORT),
  fetch: () =>
    new Response(
      `<h1>Hello</h1><pre>${JSON.stringify(
        Object.fromEntries(
          Object.entries(process.env).filter(([k]) => k === "PORT" || k.startsWith("VARNICK_")),
        ),
        null,
        2,
      )}</pre>`,
      { headers: { "content-type": "text/html" } },
    ),
});
console.log(`listening on ${server.url}`);
```

## The contract

**Where apps are found.** The picker reads `<project>/.varnick/custom-apps/` and `~/.varnick/custom-apps/` each time it opens. The project is the git repo (a folder with `.git`, directory or file, so a worktree is its own project) containing the focused pane's folder; outside any repo it is that folder, which has no project apps. A repo at the home folder has none either; its apps are the user's. An app is a subfolder of those. A project app hides a user app with the same folder name.

**The catalog.** Apps that ship with Varnick are in the `apps/` folder of its repository (the public one, Zabaca/varnick), and the user turns each on in Settings › Apps, which copies it into `~/.varnick/custom-apps/<name>/` with a hidden `.varnick-catalog` marker file and links its `skill` folder, if it has one, as `~/.claude/skills/<name>`. An app turned on this way is an ordinary user app: edit nothing in it, since an update replaces it; to change one, copy it under another name. A catalog entry is an ordinary app plus an optional `skill` folder, a `bun.lock` beside any `package.json`, and `description` and `network` in its manifest; the rules are in CONTRIBUTING's "Contributing an app", and `make check-apps` checks what it can.

**Manifest.** `varnick.json` in the app's folder:

| Field | Required | Meaning |
|---|---|---|
| `entry` | yes | File Bun runs, relative to the app's folder |
| `name` | no | Shown in the picker; defaults to the folder name |
| `icon` | no | SF Symbol name; defaults to `puzzlepiece.extension`, also used when the name is no symbol |
| `key` | no | One character that picks the app in the picker |
| `description` | no | One sentence, shown on the app's row in Settings › Apps (catalog apps) |
| `network` | no | What the app fetches or sends, and where to, shown on that row. A catalog app whose only fetch is its packages says so |

`description` and `network` are read only by Settings › Apps; the picker and the runner ignore them, so a user's own app may carry them too.

**Picker order and keys.** Claude, Terminal and Browser, then the project's apps, then the user's, each group sorted by name. Built-ins keep C, T and B. Apps are keyed in that order by their `key`, matched in either case, so project apps win clashes.

**How it runs.** Varnick runs an interactive login shell (`zsh -l -i`, so `~/.zshrc` puts `bun` on `PATH`) in the app's folder, inside the pane's zmx session: `bun install` first if the folder has a `package.json` and no `node_modules` (`bun install --frozen-lockfile` in Varnick's own installed copy of a catalog app, whose `.varnick-catalog` marker names its own folder, so the lockfile decides the versions; a copy you renamed installs plainly), then `bun run <entry>`. One server per app pane; two panes of an app run two servers. Varnick passes a minimal environment, nothing inherited from itself: the base set (`TERM`, `COLORTERM`, `LANG`, `HOME`, `USER`, `LOGNAME`, `ZMX_*`) and these, to which the login shell adds whatever `~/.zprofile` and `~/.zshrc` export (tokens included, so don't dump `process.env` into a page):

| Variable | Holds |
|---|---|
| `PORT` | The port to listen on, at 127.0.0.1 |
| `VARNICK_PANE_ID` | The app pane's id, a lowercase UUID |
| `VARNICK_SPLIT_FROM` | The id of the pane that was focused when the app was picked, the one the app's pane was split from |
| `VARNICK_PROJECT` | The project path, as above |
| `VARNICK_APP_DATA` | A folder for the app's own data, made before the app runs, under `~/Library/Application Support/Varnick/app-data/`: `user/<folder name>` for a user app, `<repo folder>-<hash of the repo path>/<folder name>` for a project app |
| `VARNICK_APP_MESSAGE` | The command that sends text to the session the app was split from (below). Absent in a server started before Varnick had it: it comes when the pane runs the app again |
| `VARNICK_APP_MESSAGE_TO` | `1` when that command and Varnick can send to a session the app names (`--to`, below). Absent otherwise |
| `VARNICK_APP_SECRET` | The command that hands a secret from the app's page to a destination of the user's (below). Absent in a server started before Varnick had it |
| `VARNICK_APP_SHOW` | The command that brings up a session's tab from a click on the app's page (below). Absent in a server started before Varnick had it |

Claude and terminal panes get `VARNICK_PANE_ID` too, their own id, which stays with the pane across `/clear` and `/resume`, and Claude panes also get `VARNICK_PROJECT`, the same project path an app is given for that pane's folder. Both reach Claude's Bash tool. An app serving a Claude pane's files finds them under `VARNICK_PROJECT` by that pane's id, which `VARNICK_SPLIT_FROM` gives it. A Claude pane started before a Varnick build that sets `VARNICK_PROJECT` has no such variable until it restarts, and one older still has no `VARNICK_PANE_ID`: its id is the name of the folder holding its `VARNICK_SESSION_FILE`. Scratch's layout is in its skill, which is linked as `~/.claude/skills/scratch` while Scratch is on in Settings › Apps (its source is `apps/scratch/skill/SKILL.md` in the Varnick repo).

**Send text to the session.** Run `$VARNICK_APP_MESSAGE --app-message [--to <pane id>] [--port <n> --address <a>] [--origin <value>] [--guest]` from the app's server, with the text on standard input, never through a shell string built from the text (`Bun.spawn([process.env.VARNICK_APP_MESSAGE, "--app-message", ...], { stdin })`). Without `--to` it sends to the Claude session of the pane the app was split from (`VARNICK_SPLIT_FROM`); the app's own pane is `VARNICK_PANE_ID`. It prints one line written for the person at the page and exits 0 when sent, 1 when refused (the line says why) and 2 when Varnick isn't answering. `adr-0049.md` and `adr-0063.md` in this folder have the rules: what the line can say, the limits, and how Varnick decides whose word the text is (the user's own words, approvals included, only when it came in from their own screens and from the app's own page, whichever app sends it; anything else a guest's note).
- **For text that came from a page, give the connection:** `--port` and `--address` are the client port and address of the request that carried it, as your server saw them (`server.requestIP(request)` in Bun's `serve`, `request.socket.remotePort` and `.remoteAddress` in Node's http), and go together. Without them the text is a guest's note, which is right for an app that sends on its own.
- **And the page: `--origin` with the request's `Origin` header, exactly as your server received it,** on every send that came from a page (`request.headers.get("origin") ?? ""`, or `request.headers.origin ?? ""` in Node). Never write your own, rebuild it or clean it up: it is how Varnick tells your page from a website that posts to your server. It is the user's word only when it is `http://127.0.0.1:<PORT>` or `http://localhost:<PORT>` (a phone or a paired Mac arrives as the second); anything else, or none, is a guest's note and `--to` is refused. **So a sending route is a POST,** sent with `fetch`: a same-origin GET carries no `Origin`, and a form posted from a `no-referrer` page says `null`. An app server started before an update of Varnick keeps its old code until its pane is closed and opened again. `--guest` says the text is a guest's whatever the connection: use it for a request that carries what a tunnel adds (Cloudflare's `cf-` headers), and for one that doesn't say it is your page's own: no `Sec-Fetch-Site: same-origin`, and, when a browser sent no such header, no `Origin` that is your server's (`http://localhost:<PORT>` or `http://127.0.0.1:<PORT>`).
- **`--to` names the session,** for an app many sessions post to: the user's answer goes back to the one that asked, as their own word (ADR 0049, amendment of 2026-12-23).
  - Pass it only when `VARNICK_APP_MESSAGE_TO` is `1`; without it, tell the user to close the pane and open the app again. **Never send without `--to` in its place,** there or after a refusal: the text would reach the session beside the app.
  - `<pane id>` is the asking session's own `VARNICK_PANE_ID`, which it gives the app with its item.
  - It goes only as the user's word: the connection flags and the `--origin` of the user's own request, no `--guest`. Anything else is refused with a line; show it.
  - An app's page speaks as the user to every session on the Mac, so send only on the user's press. Varnick can't check that the text is for the session you name: show the user which session gets it, and put what is being answered in the text, since the session sees only the text and the app's name.
- **Guard every route that sends,** as Scratch's does (`apps/scratch/send.ts`). There is no switch to stand behind: what comes from your page on the user's screens is their word. Varnick reads a website's post as a guest's by the `Origin` you pass on, and your guard keeps it from being sent at all: refuse a request whose `Host` is not your server's own local address (`127.0.0.1:<PORT>` or `localhost:<PORT>`), and one a browser marks as from another site (`Sec-Fetch-Site` anything but `same-origin` when it is there), so a page of another site open in a browser on this Mac can't post to it. Never build a shell command from the text. Your page speaks as the user, so send only what the user typed or pressed (never what the page's address, a link or a message from another page says), load only code you wrote or installed, show outside content as text, and answer every request with `Content-Security-Policy: frame-ancestors 'self'` so no other site can frame the page and draw over its buttons (the port proxy adds the Phone page, whose tab view frames it).

**Never take a secret through that call.** Its text becomes the session's conversation. For a key or a token the user types into a page, the call is `$VARNICK_APP_SECRET --app-secret --dest <name> --port <n> --address <a> --origin <value>`, with the value on standard input and the same connection flags and `Origin` (ADR 0060; a store from anything but your own page is refused, `--describe` needs no `--origin`). With `--describe` and no input it prints one line of JSON saying what the destination is (`ok`, `state`, `text`, `name`, `description`, `layer`, `project`): show the user that name and description, never words of the page's. Without, it hands the value to the destination and prints `{"stored": …, "line": …}`; the session is told the destination's name and stored or refused, and nothing of the value. Exit 0 is ready or stored, 1 refused, 2 Varnick not answering. `<name>` is `keychain:<name>`, or an id from the user's list (`~/.varnick/secret-destinations.json`) or the project's (the same file in its `.varnick/`), which the user allows in Settings › Apps before it takes anything. Only a request from the user's own screens stores, at most five a minute. The value must reach your server in a way the page's own script can't read, which a field in the page's document is not: Scratch's way (`apps/scratch/secret.ts`: a frame of no origin that seals the value for the server, refused to anything but a frame's own same-origin load) is the one to copy, with its guards. Never log the value, put it in an address or an argument, or keep it.

**Bring up a session.** When the user clicks a session's name on the app's page, run `$VARNICK_APP_SHOW --app-show --session <pane id> --port <n> --address <a>` from the app's server, with the connection flags of the request that carried the click, while it is still open (ADR 0062). Send that request as a `POST`: a GET from a paired Mac is refused. The pane id is what that session's own `VARNICK_PANE_ID` holds, so a session that gives the app something can give that too. Its tab comes up with the pane focused, and a closed one is reopened, on the screen the click was made on: the app's pane on the Mac the app runs on, or on a paired Mac that shows the pane, which brings it up in its own Varnick after its own checks. It prints one line for the page and exits 0 only when brought up, 1 when refused or not confirmed and 2 when Varnick isn't answering; it can take up to 40 s, so give it no shorter deadline. A phone or another browser is refused, ten a minute pass. Guard the route as a route that sends, and draw the name as plain text when the variable is absent.

**The pane.** A web pane on `http://127.0.0.1:$PORT/`. Until the server listens it shows "Waiting for … to start" and retries. Its label is the page's title, else the app's `name`. The port is chosen when the pane opens and kept with the pane, so it is the same after a restart if nothing else holds it.

**From another machine.** A pane of an app in a tab of this Mac loads on another Mac, and on the phone, through this Mac's port proxy (ADR 0035): at `https://<this Mac's tailnet name>:<PORT>/`, for the user's listed devices and paired Macs only, while the server answers on localhost. The app changes nothing, but from there:
- It is its own origin at the root, so relative and absolute paths both work, its storage is its own, and its hot-reload socket works. The server sees `Host: localhost:<PORT>`.
- **A request to another port fails.** A page that fetches from a second server on localhost (another port) works here and is refused from afar. Reach the second server through the app's own server, which keeps it same-origin (Vite's `server.proxy`, or a route in the app that forwards).
- An address written as `http://127.0.0.1:<PORT>` or `localhost` into a page goes to the viewer's own machine, and is mixed content besides: build addresses from `location`, or leave them relative. Vite's fallback socket has this problem; its main one doesn't.
- Listen on `127.0.0.1`, as above. A server bound to every address (Node's default `listen(port)`) already answers on the tailnet address, and the proxy leaves its port alone.
- It isn't proxied below port 1024. A page that sends `X-Frame-Options` or `frame-ancestors` won't show in the phone's frame; its Open alone link still works.
- Cookies are per name, not per port: apps of one Mac share them from afar, as they do on 127.0.0.1.
- Another Mac in control of the tab, or the phone (Add pane), can split it with one of this Mac's apps from its split picker (the picker lists the apps this Mac can run from the pane's folder); the app runs here as if picked here.

**Lifetime.** The server runs in zmx, as every pane's process does. Closing the pane (⌘W or ×) kills the server, also for a pane restored after a restart and not yet shown. If the server exits while the pane is open, the pane shows what it printed and says it exited; reload (⌘R) runs the app again on the same port if that is free, else on a new one. Quitting Varnick from its menu asks whether to keep sessions running: Keep Running leaves every app server up, End Sessions stops them all. A restart of Varnick (`make run`), an update or a crash leaves them running.

**Restore.** App panes are saved with the others and come back after a restart, but only if the app can still be found from the pane's folder (project first, then user): delete the app and its pane is gone and its server killed. A restored pane waits until first shown. Then, if its zmx session is still running, it reconnects to that server and keeps its port. Otherwise it runs the app again with the same `VARNICK_PANE_ID`, `VARNICK_SPLIT_FROM` and, if it is free, `PORT`; if the port is taken it takes a new one and loads the app's root there.

## Test

- **Outside Varnick.** From the app's folder, with a clean environment like Varnick's and the variables set: `env -i HOME="$HOME" PATH="$PATH" PORT=47321 VARNICK_PANE_ID=test VARNICK_SPLIT_FROM=test VARNICK_PROJECT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)" VARNICK_APP_DATA="$(mktemp -d)" bun run server.ts`, in the background on a free port (change 47321 if it is taken), then `curl http://127.0.0.1:47321/` and kill the server. `VARNICK_PROJECT` is the project's root, not the app's folder; an app that serves a Claude pane's files needs `VARNICK_SPLIT_FROM` set to that pane's id. Make a demo app in a temp folder, not in the user's real `~/.varnick/custom-apps`: every Varnick picker lists that folder.
- **A route that sends,** outside Varnick: set `VARNICK_APP_MESSAGE` to a stand-in script that writes its arguments and standard input to a file and prints one line, run the app as above, and `curl` the route: with the server's own `Host` and no `Sec-Fetch-Site` it must reach the stand-in, with `Sec-Fetch-Site: cross-site` or another `Host` it must be refused, and a `cf-connecting-ip` header must add `--guest`. The real command's answers (the three kinds, the refusals) need Varnick, with Messages between sessions on and the app's pane and the session beside it started after the build; ask the user to try it, and don't send from your own pane to test it.
- **In Varnick.** The picker re-reads disk each time it opens, so a new app or an edited manifest shows on the next open. Pick the app and check the page.
- **Output.** After a crash the pane shows it. While running, everything the server printed is in `~/Library/Application Support/Varnick/app-logs/<app pane id>.log`, one file per app pane, emptied when the server starts and deleted when the pane closes: `ls -t` that folder, and the newest is usually the app just picked. The file's name is the pane id; `zmx list` also shows the app's session, `varnick-<pane id>`, on the row whose cmd contains `varnick-app`. To read that session with Varnick's zmx, use the app's pane id, not yours: `ZMX_DIR=/tmp/zmx-$(id -u) "$(readlink ~/.claude/skills/custom-apps)/../../../.build/release/zmx" history varnick-<pane id>` (the path needs `make install`'s link; inside the Varnick repo use `.build/release/zmx`).
- **Restarts** end every Claude session open in Varnick, possibly yours. Leave them to the user; none is needed to test an app.

## Gotchas

- Listen on `127.0.0.1` and exactly `PORT`.
- A folder with no readable `varnick.json`, or with no `entry`, is skipped silently.
- A `key` that is taken or is not one character becomes the first free digit 1 to 9; past nine the app has no key and is reached by arrows.
- `bun` must be on the `PATH` an interactive login shell builds (`~/.zshrc` counts); otherwise the pane shows the shell's error.
- `bun install` runs only when `node_modules` is missing. After adding a package, run it by hand.
- Ignore `node_modules` in the app's folder (an app in a project's repo commits its own `.gitignore`).
- A server keeps running across pane reloads, so a change to server code needs the pane closed and the app picked again.
- The pane it was split from may not be a Claude pane.
- The data folder is shared by every pane of the app in that project (or by every pane of a user app, in every project); per-pane state belongs on disk in `$VARNICK_APP_DATA/$VARNICK_PANE_ID/` (nothing removes it when the pane closes), since a restart either keeps the old process or runs the app again, and memory survives only the first.
- No sandbox: an app runs with the user's rights, and picking one runs its code. A cloned repo's apps appear in the picker.
- Listing runs nothing; Varnick only reads manifests.
- A Vite server started from the entry through `createServer` works under Bun, but give it real paths (`realpathSync`) for `root`, `cacheDir` and `fs.allow`: `VARNICK_PROJECT` can go through a link (`/tmp`, `/var`), Vite resolves modules to real paths, and a link in `fs.allow` leaves the page blank. Working example: the catalog's Scratch, `apps/scratch/server.ts` in the public Varnick repository (github.com/Zabaca/varnick), or `~/.varnick/custom-apps/scratch/server.ts` while Scratch is on in Settings › Apps.
