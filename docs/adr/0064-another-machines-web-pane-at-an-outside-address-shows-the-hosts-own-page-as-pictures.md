# Another machine's web pane at an outside address shows the host's own page, as pictures

Amends [ADR 0035](0035-remote-web-and-app-panes-go-through-a-port-proxy-in-each-hosts-phone-page-server.md), which set pixel streaming aside ("move pixels, not pages") and left a page at an outside address to load a second time on the viewer. It also amends [ADR 0048](0048-a-chromium-pane-embeds-zebkit-and-serves-cdp-so-a-session-can-drive-the-page-the-user-sees.md): the engine now starts with a DevTools pipe of Varnick's own.

A second load is a second page. The viewer is not signed in where the host is, a half-filled form is not there, and nothing a session does to the host's page over CDP can be seen. The user decided on 2026-12-26 that such a pane shows the host's real page. Pixel streaming was set aside for localhost apps, where the proxy moves the page itself and each port keeps its own origin; for an outside address there is no page to move that carries the host's sign-in, so pixels are the only way, and the proxy stays for everything local.

**Trust model, the user's word of 2026-12-27:** the user's own Macs, listed devices and the programs running as the user are one trusted environment, since anyone there can already reach Claude Code, which can do far more than a shared page. What is kept out is unlisted devices and other websites, and removing a device ends its access.

## Decision

- **Which panes.** A web pane of the host's open tabs at an outside http or https address. A localhost page and a custom app keep the port proxy, unchanged. A headless host has no page to share, so its panes load on the viewer as before. What is checked is the document the engine has committed as well as the pane's address, before every picture and message: a Back can bring a file into the pane, which is never shown.
- **The picture and the input.** Varnick runs `Page.startScreencast` on the pane's page. The page server sends a viewer one picture at a time, after it has drawn the one before, and drops all but the newest of those that wait, so a slow link gets fewer pictures, never a queue; a picture over about 1 MB is taken again at a lower quality or size. It sends a sharp still once the page rests, and turns a fixed list of viewer messages into `Input.*`, history and navigation commands (`parseViewerMessage` in `PhonePage/sharing.ts`, `SharedPage.take`). The last viewer to do something in the page sets its size (`Emulation.setDeviceMetricsOverride`), after a click has landed, never before it; input at the host takes the size back; it is cleared when the last viewer leaves. Nothing runs while nobody watches, and there is no time limit while someone does.
- **A private pipe, not the CDP endpoint.** The served endpoint is turned on for sessions alone (ADR 0048). zebkit has no in-process DevTools call, so the engine starts with `--remote-debugging-pipe`: two pipes on descriptors 3 and 4 of Varnick's own process, close-on-exec, listening nowhere (`EnginePipe`). `--disable-blink-features=AutomationControlled` goes with it, or `navigator.webdriver` turns true and sites refuse a sign-in.
- **No new door.** The Phone page server carries it on its own port: `/shared/<pane id>` is the viewer page and `/ws/shared` its socket. It reaches the app through `share.sock` in the support folder, which the user's own programs can open. The viewer names a pane id and never a DevTools target or method; the server rebuilds each message from its checked fields.
- **Who.** The port proxy's rule (ADR 0035): a listed device or a listed Mac, the user's own untagged node by `tailscale whois`, decided on connect and every 2 s. The app checks its own lists again, four times a second and before each message. Same `Host` and `Origin` checks as the page's other sockets. The Voice session's tab is a device's alone.
- **The listing says where** (`share`, `shareNote` on `PeerPane`, beside `proxy`; optional fields, no protocol bump). A viewer takes only an address on the host's own node (`PeerProxyAddress.acceptsShare`). An older viewer ignores it and loads its own copy; an older host sends none and the pane says so, with the own copy one click away.
- **The viewer is one web page** on every screen: a Mac's pane loads it under the pane's own address bar, which shows and drives the host's page, and the phone's tab view frames it with a bar of its own. "Use my own copy" is that viewer's alone, and starts at the address shown.
- **A page nobody has on screen is still drawn.** Varnick moves its view into a window that is never ordered in, and holds a process activity while anyone watches, so a hidden tab, a hidden Varnick and a sleeping display give frames. A sleeping Mac gives none, and the pane says so.
- **What the system would draw at the host** goes to the viewer instead: a `<select>`'s menu is cancelled and its choices listed there; a file chooser is intercepted and the files are sent over (200 MB, 20 files, kept in `shared-uploads` until the page moves to another document or its pane closes, and removed at quit and at launch); a JavaScript dialog is shown on both; a popup opens as a pane on the host and so appears on the viewer.
- **Nothing of a viewer's is logged:** opens, closes and counts only. Copy returns the selection to the viewer that asked and nothing from a password field.

## Considered options

- **Carrying the host's cookies to the viewer:** rejected. It copies sign-ins to a second machine, loses form and script state, and shows nothing a session does.
- **WebRTC video:** rejected for now. It needs an encoder, signalling and ICE to carry what JPEG frames with backpressure carried well in a trial, Mac to Mac at 35 ms.
- **The served CDP endpoint, passed through:** rejected, above. Raw CDP to a viewer would also reach every page and the browser itself.
- **A native viewer in Swift:** rejected. The phone needs a web page anyway, and two viewers would drift.

## Consequences

- **A viewer acts as the user on any signed-in site of a shared pane,** as someone at the host would. A host admits only the devices and Macs it lists itself.
- **Every engine now has a DevTools pipe,** shared or not. Only Varnick's process holds it. Code running inside Varnick could already drive the pages.
- **The host needs the Phone page on, and nothing more.** Shared pages travel on the page's own port, so they don't wait for the certificate the port proxy needs.
- **Not in the picture:** date, time and colour pickers, autofill lists and tooltips, which Chromium draws as windows of its own on the host. Sound and video with protection don't travel. A site's own Copy button writes the host's clipboard, and a download saves on the host.
- **A folder upload is not supported,** and a "send this form again?" question is asked at the host only. A menu or a copy inside a frame from another site works at the host only, and the viewer is told.
