# Releasing

How a **Published build** (CONTEXT.md) is made and put on GitHub Releases, by the maintainer, on the Mac that holds the
signing identity and the notary credential. Why it is shaped this way: ADR [0025](adr/0025-varnick-ships-as-a-notarized-app-beside-the-checkout-build.md)
and [0026](adr/0026-varnick-ships-on-a-disk-image-and-moves-itself-to-applications.md). `make app` never uploads; the steps from 4 on are by hand.

## 1. Before you start

- `main` is clean and pushed: `make app` refuses any other checkout unless `CHECK_BUILD=1`, and a check build is never published.
- `Makefile.local` holds the Developer ID Application identity and one notary credential, a keychain profile or an App Store Connect API
  key file; [`Makefile.local.example`](../Makefile.local.example) shows both. Use the key file when the screen is locked, because the
  keychain profile cannot be read then. Neither goes in a tracked file or a message.
- `uv` is on the PATH: the disk image is built with dmgbuild, which `uvx` runs.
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
- `Varnick.dmg` and `Varnick.dmg.sha256`

It ends by printing the version, build and commit. Both versions come from the commit's time in UTC, so the same commit always
makes the same numbers: `CFBundleShortVersionString` is `2026.10.10` (no leading zeros), `CFBundleVersion` is `20261010.1558`.

`Varnick.app` carries `Zebkit.framework` (Chromium) in `Contents/Frameworks`, signed as ADR [0048](adr/0048-a-chromium-pane-embeds-zebkit-and-serves-cdp-so-a-session-can-drive-the-page-the-user-sees.md)
says. It is 143 MB unpacked; the app zips to 140.2 MB and the framework alone to 61.0 MB (as the reviewer measured on 2026-11-13); the disk image's size is unmeasured.

**Notarization with the framework in the app was tried on 2026-12-01 and passed.** `Varnick.app` built from bb41b80 with `make app CHECK_BUILD=1` (Apple's notary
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
- **Notes**, in a file: what is new; how to install (open the dmg, drag Varnick to Applications); the requirements; how to update; that
  it is signed and notarized; the commit and build; the SHA-256 of `Varnick.dmg` and of `Varnick.zip`; and that Varnick is not affiliated
  with or endorsed by Anthropic. The latest release is the model: `gh release view <tag>`. A release that carries the framework adds a line of its own, and its SHA-256:
  "The source of the browser engine's LGPL parts (zebkit, FFmpeg, libusb and Blink's WebKit-derived code) is attached as `Varnick-engine-source-zebkit-<zebkit version>.tar.xz`;
  `Varnick.app/Contents/Resources/LICENSES/` has the licences and says what is in it."

```
gh release create <tag> --repo Zabaca/varnick --target <full commit> --title "<title>" --notes-file <notes> --latest \
  .build/app/Varnick.dmg .build/app/Varnick.dmg.sha256 .build/app/Varnick.zip .build/app/Varnick.zip.sha256 \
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

A release with the framework also answers 200 for `releases/download/<tag>/Varnick-engine-source-zebkit-<version>.tar.xz`, whose SHA-256 is the one in the notes.

## 6. When a downloaded file's name changes

Update the Download buttons on varnick.com (`site/`, deployed as [`site/README.md`](../site/README.md) says), the README and
[`guide.md`](guide.md) only once a release carries the new name: the links point at the latest release, so a button that names a file
it lacks is a 404 (ADR 0026 kept `Varnick.zip` attached for this reason).
