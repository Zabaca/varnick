# Releasing

How a **Published build** (CONTEXT.md) is made and put on GitHub Releases, by the maintainer, on the Mac that holds the
signing identity and the notary credential. Why it is shaped this way: ADR [0025](adr/0025-varnick-ships-as-a-notarized-app-beside-the-checkout-build.md)
and [0026](adr/0026-varnick-ships-on-a-disk-image-and-moves-itself-to-applications.md). `make app` never uploads; the steps from 4 on are by hand.

## The key

Every release's zip is signed with an EdDSA key of its own, apart from the Developer ID, and the installed apps check that signature before they extract an update (ADR
[0052](adr/0052-the-installed-app-updates-itself-with-sparkle-loaded-at-run-time-and-a-release-signs-its-zip-with-a-key-of-its-own.md)). The key is made **once**, by the maintainer,
on the Mac that releases. The private half is a 44-character file that never enters the repository, a message or a log; the public half is in `Info.plist` (`SUPublicEDKey`), the only tracked place it
appears. Were it the marked placeholder again, `make app` would refuse to publish, and `make app-bundle CHECK_BUILD=1` would build an app that never starts its updater.

To make it, with the Sparkle tool the build pins (`make sparkle` fetches it into `.build/sparkle/`):

```
make sparkle
.build/sparkle/bin/generate_keys --account varnick-release
.build/sparkle/bin/generate_keys --account varnick-release -x ~/keys/varnick-update-key
chmod 600 ~/keys/varnick-update-key
.build/sparkle/bin/generate_keys --account varnick-release -p
security delete-generic-password -s "https://sparkle-project.org" -a varnick-release
```

The first line of `generate_keys` makes the key and leaves it in the login keychain (service `https://sparkle-project.org`, account `varnick-release`; the keychain may ask
to allow it), `-x` writes the private half to the file, `-p` prints the public half (44 characters of base64, ending in `=`), and the last command removes the keychain copy, so the file is the only
one. Put the public half in `Info.plist` as the `SUPublicEDKey` string and commit it; copy the file to a second place at once, since **losing it strands every installed Mac**: Sparkle's key rotation needs the downloaded file itself
to carry the Developer ID's signature (a signed disk image as the enclosure), which the zip does not, and which is untried (ADR 0052). **A leaked file, with write access to the GitHub
releases, lets whoever holds both install anything on every Mac that updates itself**: Sparkle never checks whose Developer ID signed the new app, only that its code signature is valid. The file and
the release access are what to protect.

**Do not check the key with `sign_update --account ...` after `generate_keys`:** a second program reading the keychain item raises a macOS keychain dialog, which hangs a headless run until someone answers it.
Check the exported file with the file form (`sign_update --ed-key-file <file> -p <any file>`, then `Packages/VarnickPeer/.build/debug/update-tool verify` as `make app-bundle` does) and delete the keychain item first or after, never read it twice.

Then point the build at the file, in `Makefile.local` (git-ignored) or on the command line: `SPARKLE_KEY_FILE := $(HOME)/keys/varnick-update-key`
([`Makefile.local.example`](../Makefile.local.example)). It is read from the file, not the keychain, so a release works with the screen locked. `make app` refuses a missing file, one others can read,
or one that is not the private half of `SUPublicEDKey`, before it waits on the notary service.

## 1. Before you start

- `main` is clean and pushed: `make app` refuses any other checkout unless `CHECK_BUILD=1`, and a check build is never published.
- `Makefile.local` holds the Developer ID Application identity and one notary credential, a keychain profile or an App Store Connect API
  key file; [`Makefile.local.example`](../Makefile.local.example) shows both. Use the key file when the screen is locked, because the
  keychain profile cannot be read then. Neither goes in a tracked file or a message.
- `uv` is on the PATH: the disk image is built with dmgbuild, which `uvx` runs.
- **The key is made** ([The key](#the-key)): the real public key is committed in `Info.plist` and `Makefile.local` names `SPARKLE_KEY_FILE`. `make check-sparkle` passes (`make app` runs it): Sparkle's licence
  is in `LICENSES/` and the notices name the pinned version.
- **Anthropic's legal agreements were read on 2026-10-21**, before the first release that shipped the Agent SDK, which `agent.js` in the app contains
  (ADR 0029; `THIRD_PARTY_NOTICES.md` records it and the SDK's licence). Read them again (https://code.claude.com/docs/en/legal-and-compliance) before a change in who
  uses Varnick as large as a launch: they bear on whether the text helper, which runs the user's own `claude` under their own login, may be offered to many people.
  Option 02 of `docs/problems/text-generation-ignores-the-claude-subscription/` is the way back if they don't allow it.
- `TextHelper/check.sh` passes against the build.
- **The engine's licences are in `LICENSES/`** and `make check-licences` passes (`make app` runs it): the LGPL 2.1 text, Chromium's third-party notices, the notices of
  what zebkit compiles in itself (Playwright, yaml, pixelmatch) and `Engine-source.txt`, in step with `scripts/engine-licences.pins` and the `ZEBKIT_VERSION` the build fetches. A new zebkit makes the check fail until its commit, Chromium
  revision, notices and source digests are pinned and the three files say so (step 4 says how the source file is made).

## 2. Build

```
make app
```

It builds, signs, notarizes and staples `Varnick.app`, zips it, then makes the disk image from that same app and notarizes and staples
that too. Each is assessed by `spctl` before the target succeeds. It leaves, in `.build/app/`:

- `Varnick.app`
- `Varnick.zip` and `Varnick.zip.sha256`
- `appcast.xml`, the feed every installed Varnick reads (step 4 attaches it)
- `Varnick.dmg` and `Varnick.dmg.sha256`

The appcast is written once the zip exists: the zip is signed with the key in `SPARKLE_KEY_FILE`, the signature is checked under the `SUPublicEDKey` the app carries, and one item is written
for the zip at its release's address. That address names the tag, which is `v` and the short version (`v2026.10.10`) unless a release of the same date exists: then run
`make app RELEASE_TAG=v2026.10.10-2` with the tag step 4 will use. The build prints the tag it wrote, and `update-tool` refuses a tag that doesn't match the version. **The appcast
holds the newest build only**, and is not edited by hand: a wrong one is rebuilt with `make app-appcast` (its comment in the `Makefile` says how) from the zip it signs.

It ends by printing the version, build and commit. Both versions come from the commit's time in UTC, so the same commit always
makes the same numbers: `CFBundleShortVersionString` is `2026.10.10` (no leading zeros), `CFBundleVersion` is `20261010.1558`.

`Varnick.app` carries `Zebkit.framework` (Chromium) in `Contents/Frameworks`, signed as ADR [0048](adr/0048-a-chromium-pane-embeds-zebkit-and-serves-cdp-so-a-session-can-drive-the-page-the-user-sees.md)
says. It is 152 MB unpacked; the app zips to 150.5 MB and the framework alone to 68.5 MB (measured 2026-12-27 with `ditto -c -k` on a local build); the disk image's size is unmeasured.

**Notarization with the framework in the app was tried on 2026-12-01 and passed** (zebkit 0.4.0; not repeated since the pin moved to 0.8.1). `Varnick.app` built from bb41b80 with `make app CHECK_BUILD=1` (Apple's notary
service answered Accepted with no issues, submission a5ef25da-2e1c-4e36-95d8-07351152b9cb), was stapled, and a quarantined copy passed `spctl` as `source=Notarized Developer ID`.
Not yet run: the Chromium check below, from a bundle. The trial sends the app (not the disk image) to Apple's notary service and publishes nothing; to repeat it, from a clean
checkout of `main` with the notary credential in `Makefile.local`:

```
make app CHECK_BUILD=1
d=$(mktemp -d)
ditto .build/app/Varnick.app "$d/Varnick.app"
xattr -w com.apple.quarantine "0081;$(printf '%x' "$(date +%s)");Safari;" "$d/Varnick.app"
spctl -a -vv -t exec "$d/Varnick.app"
```

`spctl` must say `source=Notarized Developer ID`. A refusal prints `notarytool`'s log, which names the file and the reason (`Zebkit Helper` and `Zebkit` are the ones to look for).
Then quit the checkout's Varnick (the account lock admits one), `open "$d/Varnick.app"` and make the Chromium check below. Remove `$d` afterwards. Don't use step 3's disk image
for this: a check build writes `Varnick-check.dmg`, never notarized, and leaves any older `Varnick.dmg` where it was.

## 3. Check it like a download

A file straight off the build was never quarantined, so Gatekeeper judges it more kindly than it will judge a download. Quarantine a copy:

```
d=$(mktemp -d)
cp .build/app/Varnick.dmg "$d/"
xattr -w com.apple.quarantine "0081;$(printf '%x' "$(date +%s)");Safari;" "$d/Varnick.dmg"
spctl -a -vv -t open --context context:primary-signature "$d/Varnick.dmg"
mkdir "$d/mnt"
hdiutil attach -nobrowse -readonly -mountpoint "$d/mnt" "$d/Varnick.dmg"
spctl -a -vv -t exec "$d/mnt/Varnick.app"
hdiutil detach "$d/mnt"
rm -r "$d"
```

Both `spctl` lines must say `source=Notarized Developer ID`.

**The Chromium check**, on the copy the trial opened or, for a release, the app mounted above (with the checkout's Varnick quit), which no agent has run from a bundle:

- A Browser pane at a script-heavy public site renders, with nothing from Gatekeeper or the keychain.
- `ps -axo command | grep '[Z]ebkit Helper.*--type=renderer'` shows a renderer running from inside that copy's `Contents/Frameworks`.
- The page survives quitting the app and opening it again.
- A blank page or a helper that exits at once leaves a crash report in `~/Library/Logs/DiagnosticReports`; where-it-breaks, Signing, says what each signature suggests, and the way out
  (the `chromiumOff` default, whose commands are in the guide's Pages section; Varnick has no other browser for a page).

Don't publish a build whose Chromium failed this check: Chromium is the only engine for a page, so a Browser pane would be blank for everyone.

## 4. Tag and publish

- **Tag:** `v` and the short version, `v2026.10.10`. A later release built from a commit of the same date takes `-2`, `-3`:
  `v2026.10.10-2`. `gh release list` shows what exists.
- **Title:** `Varnick <short version> (build <CFBundleVersion>)`.
- **Target:** the full SHA of the commit the app was built from (the commit the build printed), not `main`, which may have moved.
- **The engine's source file**, which the LGPL parts of `Zebkit.framework` need (`LICENSES/Engine-source.txt` is the offer the app carries). `make engine-source` builds
  `.build/engine-source/Varnick-engine-source-zebkit-<zebkit version>.tar.xz` and its `.sha256` from public upstream repositories, each at the revision and with the
  content `scripts/engine-licences.pins` pins (zebkit at its release tag; Chromium's FFmpeg; Chromium's libusb, Blink and symphonia files), and stops at any mismatch.
  It needs the network and several minutes; it uploads nothing. Its SHA-256 goes in the notes. The file is the same for every release that carries the same zebkit, so a
  release may attach the one an earlier release made, if its checksum is the same.
- **The appcast** is attached with the zip, to the release this step creates as the latest: Sparkle reads `releases/latest/download/appcast.xml`, which names the latest release that is not a
  pre-release or a draft, so a release made as either carries a feed no one reads. Its zip address names this step's tag, so the tag must be the one `make app` printed.
- **Notes**, in a file: what is new; how to install (open the dmg, drag Varnick to Applications); the requirements; how to update; that
  it is signed and notarized; the commit and build; the SHA-256 of `Varnick.dmg` and of `Varnick.zip`; and that Varnick is not affiliated
  with or endorsed by Anthropic. The latest release is the model: `gh release view <tag>`. A release that carries the framework adds a line of its own, and its SHA-256:
  "The source of the browser engine's LGPL parts (zebkit, FFmpeg, libusb and Blink's WebKit-derived code) is attached as `Varnick-engine-source-zebkit-<zebkit version>.tar.xz`;
  `Varnick.app/Contents/Resources/LICENSES/` has the licences and says what is in it."
  **A release that ends running sessions says so in the notes' first line**, for whoever opens the release page: Sparkle's offer shows one line linking to that page, never the notes themselves (seen 2026-12-02, updating v2026.12.2-3 to v2026.12.2-4), so before Install a person is told only by the question the installed build asks, which lists the panes that end when that build knows of them (it cannot know for a zmx bump). This applies to the release that bumps the zmx pin ([below](#a-bump-of-the-zmx-pin)), and the first release
  without the Keep sessions running setting, whose notes say the update ends open sessions once on an install that had the setting off.

```
gh release create <tag> --repo Zabaca/varnick --target <full commit> --title "<title>" --notes-file <notes> --latest \
  .build/app/Varnick.dmg .build/app/Varnick.dmg.sha256 .build/app/Varnick.zip .build/app/Varnick.zip.sha256 .build/app/appcast.xml \
  .build/engine-source/Varnick-engine-source-zebkit-<zebkit version>.tar.xz .build/engine-source/Varnick-engine-source-zebkit-<zebkit version>.tar.xz.sha256
```

**Where the choice of offer lives.** Attaching the source is the default way of meeting the LGPL's source duty; the alternative is a written offer, valid for three years, to send the
source on request, which is a promise in Zabaca's name for that long. Switching to it changes every place that says the source is attached, and these are all of them:
the "Where the source is" part of `LICENSES/Engine-source.txt`; the "Where the source is" sentence of the zebkit row in `THIRD_PARTY_NOTICES.md`; the end of item 12 in
`docs/agents/where-it-breaks.md`; in this step, the engine source bullet, the notes line and the two attached files in the command above, and the line in step 5;
and `check()` in `scripts/engine-licences.sh`, which requires the attached file's name in `Engine-source.txt` and in this file (drop those two lines).
`make engine-source` and the pins stay, since the source is still made, for whoever asks.

## 5. Verify the links

`releases/latest/download/Varnick.dmg` and `releases/latest/download/Varnick.zip` (under `https://github.com/Zabaca/varnick/`) must answer
200, and the SHA-256 of the dmg downloaded from the link must match the one in the notes:

```
curl -sIL -o /dev/null -w '%{http_code}\n' https://github.com/Zabaca/varnick/releases/latest/download/Varnick.zip
curl -sL https://github.com/Zabaca/varnick/releases/latest/download/Varnick.dmg | shasum -a 256
```

The feed and the zip it names must answer 200, and the feed must name this release (what every installed Varnick reads next):

```
curl -sIL -o /dev/null -w '%{http_code}\n' https://github.com/Zabaca/varnick/releases/latest/download/appcast.xml
curl -sL https://github.com/Zabaca/varnick/releases/latest/download/appcast.xml | grep -o 'releases/download/[^/]*/Varnick.zip'
curl -sIL -o /dev/null -w '%{http_code}\n' https://github.com/Zabaca/varnick/releases/download/<tag>/Varnick.zip
```

The second line prints this release's tag, and the third is the address the feed gives. A release whose feed is missing or names another tag leaves installed copies on their build, or sends them to a zip that isn't there.

**Then ask the feed as an installed copy does.** Open the build just published (installed from the release's own disk image, not a local build; `make app-bundle CHECK_BUILD=1` builds never ask the real feed) and choose **Check for Updates…**: it must say Varnick is up to date. "Update Error! An error occurred in retrieving update information." means the feed is missing, unreadable or not on the latest release (the first run in a virtual machine on 2026-12-01 saw it because the latest public release then carried no feed), and the release is not finished until it answers up to date. Run it before telling anyone the release is out.

A release with the framework also answers 200 for `releases/download/<tag>/Varnick-engine-source-zebkit-<version>.tar.xz`, whose SHA-256 is the one in the notes.

## 6. When a downloaded file's name changes

Update the Download buttons on varnick.com (`site/`, deployed as [`site/README.md`](../site/README.md) says), the README and
[`guide.md`](guide.md) only once a release carries the new name: the links point at the latest release, so a button that names a file
it lacks is a 404 (ADR 0026 kept `Varnick.zip` attached for this reason).

## A bump of the zmx pin

Every install's panes run in zmx (ADR 0004, amended 2026-12-02), so a new zmx reaches all of them. A zmx release that changes its protocol can neither attach to
nor end the sessions the previous one started, and their names stay taken: those panes would fail to start while the old Claude processes run on unseen until the Mac restarts.
The pin stays where it is until a fix needs a bump. The release that bumps it, and only that one:

- carries the previous zmx in the bundle under its own name, for that one release;
- ends the old sessions with it at its first launch after the update, so the panes resume as after a restart of the Mac;
- says in the first line of its notes that the update ends running sessions once.

The mechanism (the second binary, the first-launch step) does not exist yet: it is built with the first bump, and the release after it drops the previous zmx again.

## 7. Checking an update

Three parts need no Mac to run an update: `make check-update`, `make check-sparkle-delegate` (Sparkle's delegate methods against the pinned framework) and `make app-bundle CHECK_BUILD=1`, which checks Sparkle's signatures. The rest needs two builds and a Mac running one, the
virtual machine or the test account. It ran in the virtual machine on 2026-12-01 with test builds and a test feed, and on 2026-12-02 a published 2026.12.2 updated itself to v2026.12.2-2 from the public feed (signature checked, panes kept, about 15 seconds).

**Making the test builds.** A check build carries the release public key and starts its updater only when a test feed is set, so it cannot ask the real feed by accident. To test with a key
of your own, make a throwaway key as in [The key](#the-key) with another `--account` (its keychain item deleted the same way) and build both builds with its public half:
`make app-bundle CHECK_BUILD=1 SPARKLE_PUBLIC_KEY=<throwaway public half>`, N from one commit and N+1 from a later one (the version comes from the commit's time). Zip each `Varnick.app` (`ditto -c -k --keepParent`),
and write N+1's feed with `make app-appcast APP=<N+1 app> APP_ZIP=<N+1 zip> APP_APPCAST=<file> SPARKLE_KEY_FILE=<throwaway key file> RELEASE_TAG=<tag>` (it signs the zip itself, so sign nothing by hand, and checks the signature under the build's public key; the default tag is made from the checked-out commit, which is not N+1's unless N+1 is checked out, so pass `RELEASE_TAG=v<N+1's short version>`; edit the entry's `url` to
`http://127.0.0.1:8000/Varnick.zip`). Serve the folder with `python3 -m http.server 8000 --bind 127.0.0.1`, open N, and point it at the feed with a setting only a terminal writes, **before** it opens:
`defaults write com.zabaca.varnick sparkleTestFeed http://127.0.0.1:8000/appcast.xml` (`defaults delete` removes it; the log says when the test feed is read). Only https, or http to this Mac, is taken.

Each case is by hand:

- **A checkout build makes no feed request.** `otool -L .build/release/Varnick | grep -ci sparkle` prints 0, `.build/release/` holds no `Sparkle.framework`, and a checkout's `~/Library/Logs/Varnick.log` has no Sparkle line.
  A check build with no test feed logs "updates are off: a check build with no test feed", starts nothing, and Settings › Updates says so.
- **A feed entry with a wrong EdDSA signature is refused, at the first check.** Put a signature of another key file in N+1's entry: N downloads the zip and refuses it ("improperly signed" in Sparkle's window, `Varnick: update stopped` in the log, "EdDSA signature does not match")
  and keeps running. Sparkle's rotation fallback does not apply to a `ditto` zip, which has no Apple signature of its own (ADR 0052), so N+1 built with the same Developer ID is refused at the same point.
- **N finds N+1 (the real update).** Once: there is no setting to run it with on and off. With a Claude pane, a terminal pane running a loop, an app pane and a Browser pane open: Check for Updates… opens Sparkle's window; Install Update downloads; Install and Relaunch
  brings up Varnick's question, "Install the update and restart Varnick on <this Mac>?", which lists no pane as ending and says how many reconnect. **Restart Varnick**: N quits with no Quit card, N+1 opens within seconds (`plutil -extract CFBundleVersion raw <the app>/Contents/Info.plist` names N+1's build), the log has no error, and every pane reconnects
  (the terminal's loop is the same process, still writing; the app's server kept its port). When N is a build up to 2026-12-02 with Keep sessions running off or never stored, its question lists the panes as ending and they do end, once: the tabs come back in N+1 and their panes start in zmx.
- **Nothing stalls while the question waits.** Leave the question up for ten minutes: a Claude pane still ends when its session exits, the Browser pane still draws and answers, timers and the menu bar icon still move (the quit is cancelled, not held, so AppKit stays in its ordinary run loop).
- **Not now, then a later Quit.** Answer Not now: N keeps running, nothing installs, and Varnick hides if the question had brought it up (see The question's keys). Check for Updates… shows "Ready to Install", and Install and Relaunch asks the question again. Quit Varnick from the menu: with a session running the Quit card comes up with its line "The update installs as Varnick quits."; Keep Running (or End Sessions) quits, and with none running Quit asks nothing. N+1 installs **and opens**; say so
  to anyone who chose Quit and wonders. After Keep Running the terminal's loop is still the same process in N+1.
- **Menu Restart Varnick with an update staged.** After Not now, choose Restart Varnick in the menu: it is the update's question (the same card and wording); Restart installs and opens N+1, one Varnick, the new build's resources. With no update staged, Restart Varnick is the plain restart as before.
- **Logout with an update staged** (after Not now): log out and back in. The question does not hold the logout up, and the update **may not install** (seen 2026-12-01: Sparkle's installer logged "Agent connection invalidated before installation began"; it aborts when its agent's connection ends before it has seen the app quit, an ordering, not a rule, so either result can happen); Varnick is the old build and is not running unless Open at login is on, and the next Check for Updates offers the update again, which installs.
- **The question's keys.** With the question up, ↩ and esc both answer Not now, never Restart; type in a terminal pane while the download finishes and press ↩ when the card comes up: Varnick stays running, the panes are untouched, and your window stays on screen with the keyboard back in the pane (the ↩ is used up by the answer, so it does not run the half-typed command and the keys you go on typing reach the pane, never Finder or another app). The same for esc and the Not now button. A panel that was not on screen when the question came up (you were in another app) hides again after Not now. The plain Restart Varnick card (no update staged) still restarts on ↩. Look at the card over a dark terminal pane and over the search panel, in light and in dark appearance: every line, the orange note included, reads.
- **The offer's versions.** Two builds made on one day: Sparkle's offer shows "(build yyyymmdd.hhmm)" after both versions; builds of different days show the plain versions. Its sentence's em dash and the second-launch question's "from the Varnick menu" are Sparkle's own and stay.
- **Hiding.** Hiding Varnick with the question showing answers Not now.
- **A scheduled check finds an update while you are in another app.** With N running and N+1 on the feed, set Sparkle's last check a day back before N opens (`defaults write com.zabaca.varnick SULastCheckTime -date "$(date -v-1d -v+30S)"`, about 30 to 60 seconds, then the check falls due in the background; `defaults delete com.zabaca.varnick SULastCheckTime` for one at launch) and work in another app (Finder, TextEdit, typing in it) and then in Varnick: no window comes in front, no keyboard is taken, the menu bar icon gets a small blue dot, and the menu's top line reads "Update available: <version>…" (the version carries the build number when two builds share one day). Choose the line: Sparkle's offer comes in front. The log has no gentle-reminders warning.
- **The same check while you are in Varnick** (a window is up and key, typing in a pane): the same, and not a window: no offer comes behind or in front, no key goes anywhere but the pane, and the icon has the dot and the menu the line (Sparkle's own offer, shown for a scheduled check while the app is active, would sit behind every window and the update would be unseen). **Check for Updates…** chosen by hand always shows the offer at once.
- **When the dot goes.** Bring the offer in front from the menu line: the dot and the line are gone as soon as the offer is up. Answer Remind Me Later: nothing shows until Sparkle's next scheduled check (a day, or set `SULastCheckTime` back again), when the dot and line return if you are elsewhere. Answer Skip This Version: nothing returns for that version. Install and Relaunch: "Restart to update…" takes the top line.
- **A staged update has a line.** After Not now, the menu's top line reads "Restart to update…" (no dot), and choosing it opens Varnick's update question; Restart installs and opens N+1. After the install the line is gone.
- **The second launch** asks whether to check automatically, and the answer shows in Settings › Updates.
- **The real feed, through GitHub's redirect** (done 2026-12-02: a published 2026.12.2 on a clean virtual machine, no test feed set, found v2026.12.2-2 through `releases/latest/download/appcast.xml`, which GitHub redirects to the asset, and installed it, EdDSA signature checked, panes kept, about 15 seconds). Repeat it for a release that changes how updating works, since a build already installed is the only one that can prove its own update path.
- **Key rotation** (untried, only if the key is ever lost): a release whose enclosure is a Developer ID signed disk image and whose app carries a new `SUPublicEDKey`; see ADR 0052.
