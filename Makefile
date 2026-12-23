# SIGN_IDENTITY (optional): what to sign with, set here or in the git-ignored Makefile.local; scripts/signing-identity.sh has the rules.
-include Makefile.local
export SIGN_IDENTITY

LABEL := com.zabaca.varnick
PLIST := $(HOME)/Library/LaunchAgents/$(LABEL).plist
LOG := $(HOME)/Library/Logs/Varnick.log
DOMAIN = gui/$(shell id -u)

# MLX's Metal shaders, prebuilt: `swift build` can't compile them without Xcode. Taken from the
# mlx-metal wheel matching the MLX core inside mlx-swift (pinned in Package.swift); update together.
MLX_METAL_WHEEL := https://files.pythonhosted.org/packages/f7/ab/ba1952908c5d2a5070cf1cfbfea0161c4751ea62299e2776819810917483/mlx_metal-0.32.2-py3-none-macosx_14_0_arm64.whl
MLX_METAL_SHA256 := 3825fff379dbc107dd3413e564a06caeaa24819910ec49c0439e454c06a1b9b8
METALLIB := .build/release/mlx.metallib
# Named after the wheel, so a new pin fetches again instead of keeping a mismatched metallib.
METAL_STAMP := .build/release/mlx.metallib.$(MLX_METAL_SHA256)

# zmx keeps pane processes alive across Varnick restarts (ADR 0004). Pinned to one release: a
# release that changes its IPC protocol can't talk to daemons the previous one started, so bumping
# this ends running sessions once. Varnick only ever uses the copy next to its binary.
ZMX_VERSION := 0.8.1
ZMX_SHA256 := 1d86b1c9fba47fa707a6f0e976b20510b07c1c26d0ed010b9414b2a2c5e6beef
ZMX_URL := https://github.com/neurosnap/zmx/releases/download/v$(ZMX_VERSION)/zmx-$(ZMX_VERSION)-macos-aarch64.tar.gz
ZMX_STAMP := .build/release/zmx.$(ZMX_SHA256)
# Page panes: zebkit's engine, Chromium as a library (LGPL-2.1), pinned like zmx and put beside the binary, and by `make app` in the bundle's
# Contents/Frameworks (Sources/Varnick/Chromium.swift, ResourceFolder). 44 MB fetched, 143 MB unpacked, never committed. Varnick dlopens it the
# first time a page pane shows, so a build without it runs and its pages say Chromium isn't in it (`ChromiumEngine.unavailableNote`).
# A new version also needs its licences and source pinned in scripts/engine-licences.pins (`make check-licences` refuses a release build until it does).
ZEBKIT_VERSION := 0.4.0
ZEBKIT_SHA256 := b94bf42c6485b6226b667fe5cdb80f341b24d1a4a1d41297039d79ccd02945c8
ZEBKIT_PACKAGE := zebkit-$(ZEBKIT_VERSION)-aarch64-apple-darwin
ZEBKIT_URL := https://github.com/ikey4u/zebkit/releases/download/v$(ZEBKIT_VERSION)/$(ZEBKIT_PACKAGE).tar.xz
ZEBKIT_STAMP := .build/release/zebkit.$(ZEBKIT_SHA256)
ZEBKIT := .build/release/Zebkit.framework
# The text helper (ADR 0029) runs on a plain Bun, pinned like zmx and fetched by `make build`: the same binary builds agent.js and ships
# in Varnick.app. A Bun release is the build tool and the runtime both, so bumping this changes what runs on the user's Mac.
BUN_VERSION := 1.3.14
BUN_SHA256 := d8b96221828ad6f97ac7ac0ab7e95872341af763001e8803e8267652c2652620
BUN_URL := https://github.com/oven-sh/bun/releases/download/bun-v$(BUN_VERSION)/bun-darwin-aarch64.zip
BUN_STAMP := .build/release/bun.$(BUN_SHA256)
BUN_IDENTIFIER := $(LABEL).bun
# Self-update (ADR 0052): Sparkle 2, carried like the Chromium framework: pinned by version and checksum, fetched only by `make app-bundle` (and `make sparkle`), put only in
# the app's Contents/Frameworks, signed inside out (`sparkle-codesign`), loaded at run time only by the app (Sources/Varnick/Updates.swift). A checkout neither fetches,
# links nor loads it, and makes no feed request. The pin names the release tarball; its LICENSE is carried as LICENSES/Sparkle-LICENSE.txt, and the fetch refuses a
# tarball whose LICENSE differs from that file. A new version also needs its SHA-256 here, `check-sparkle` to agree and ADR 0052 to say so.
SPARKLE_VERSION := 2.10.1
SPARKLE_SHA256 := 1a856d2a9edb8e628de88121d7be04cf0e2167f8641650b78fca00b14244cf27
SPARKLE_LICENSE_SHA256 := 389a4e4e9a32f059775b13a06e25a591445ba229d2838d26dd3e7c0c45127cfe
SPARKLE_URL := https://github.com/sparkle-project/Sparkle/releases/download/$(SPARKLE_VERSION)/Sparkle-$(SPARKLE_VERSION).tar.xz
SPARKLE_DIR := .build/sparkle
SPARKLE_STAMP := $(SPARKLE_DIR)/stamp.$(SPARKLE_SHA256)
# The one address every installed Varnick reads: the appcast attached to the latest release (docs/releasing.md, "The key" and step 4).
SPARKLE_FEED_URL := https://github.com/Zabaca/varnick/releases/latest/download/appcast.xml
# SPARKLE_PUBLIC_KEY (a check build only, `make app-bundle CHECK_BUILD=1 SPARKLE_PUBLIC_KEY=<base64>`): a throwaway key's public half in the bundle's Info.plist in place of the release key's,
# for the hand test of an update, which then signs its zips with that throwaway key. A check build carries `VarnickCheckBuild` and starts its updater only with a test feed (ADR 0052).
# SPARKLE_KEY_FILE (optional here, required by `make app`): the path of the EdDSA private key file, set in the git-ignored Makefile.local or on the command line. Never in
# a tracked file; owner-only; read at the release only, as the notary key is, so it works with the screen locked.
# The helper's source and its build: TextHelper/ is bundled to one file with `bun build` (no --compile), and the reminders filter of
# @zabaca/agent is copied beside it as real files, since `claude` can't read a path inside a compiled binary.
TEXT_HELPER_DIR := TextHelper
AGENT_JS := .build/release/agent.js
AGENT_MODS := .build/release/mods

# What the build signs with: a certificate's SHA-1, or - for ad hoc. `build` resolves it once and hands it to the sub-makes.
SIGN_ID ?= -
# Which signature the zmx in place carries, so a new identity (or the first one) re-signs it without fetching again.
# Named by the first 8 characters of the SHA-1, never the whole of it: make prints a failed target's name in its "*** [target] Error" line.
SIGN_SHORT = $(if $(filter -,$(SIGN_ID)),adhoc,$(shell printf '%.8s' '$(SIGN_ID)'))
ZMX_SIGNER_STAMP = .build/release/zmx.signer.$(SIGN_SHORT)
# The secure timestamp is left out: only notarization needs it, and it calls Apple on every build.
ZMX_CODESIGN = $(if $(filter -,$(SIGN_ID)),codesign -f -s -,codesign -f -s "$(SIGN_ID)" -o runtime --timestamp=none)
# bun carries Bun.entitlements: allow-jit and nothing else. Ad hoc, it keeps the signature it was fetched with, as zmx does.
BUN_SIGNER_STAMP = .build/release/bun.signer.$(SIGN_SHORT)
# The framework is signed with Varnick's identity, its helper first as nested code, by `zebkit-codesign`: how and why is ADR 0048 ("Signed with
# Varnick's identity"). A checkout signs with no timestamp and the hardened runtime, which ZEBKIT_CHECKOUT_RUNTIME= (empty, in Makefile.local)
# turns off there only; `make app` always has it. The stamp ends in a hash of the expanded codesign command and Zebkit.entitlements, so changing
# either re-signs.
# Ad hoc, it keeps the package's signature.
ZEBKIT_CHECKOUT_RUNTIME ?= -o runtime
ZEBKIT_SIGNER_STAMP = .build/release/zebkit.signer.$(SIGN_SHORT).$(ZEBKIT_SIGN_HASH)
ZEBKIT_TIMESTAMP := --timestamp=none
ZEBKIT_RUNTIME = $(if $(filter -,$(SIGN_ID)),,$(if $(filter --timestamp,$(ZEBKIT_TIMESTAMP)),-o runtime,$(ZEBKIT_CHECKOUT_RUNTIME)))
ZEBKIT_CODESIGN = codesign -f -s "$(SIGN_ID)" $(ZEBKIT_RUNTIME) $(ZEBKIT_TIMESTAMP)
ZEBKIT_HELPER_ENTITLEMENTS = $(if $(ZEBKIT_RUNTIME),--entitlements Zebkit.entitlements)
ZEBKIT_SIGN_HASH := $(shell printf '%s' '$(ZEBKIT_CODESIGN) $(ZEBKIT_HELPER_ENTITLEMENTS)' | cat - Zebkit.entitlements | shasum -a 256 | cut -c1-8)
BUN_CODESIGN = $(if $(filter -,$(SIGN_ID)),codesign -f -s -,codesign -f -s "$(SIGN_ID)" -o runtime --timestamp=none --entitlements Bun.entitlements -i $(BUN_IDENTIFIER))
# Matches Varnick's binary by its path only, as scripts/restart.sh does: an unanchored pattern also
# matches any process whose arguments mention the path, such as a pane started with a prompt that
# names it, which would kill a session that should survive.
VARNICK_PROCESS := ^($(shell pwd -P)/)?\.build/release/Varnick$$

# The skill linked into the user's own (custom-apps): a link to this checkout's folder, made only where the path is free. SKILL_RETIRED are skills
# this checkout no longer has (tasks, removed 2026-11-12): a link to the path `skill-link` once wrote for one is removed, since it would point nowhere.
SKILL_NAMES := custom-apps
SKILL_RETIRED := tasks
SKILL_FOLDER := $(HOME)/.claude/skills

# The Phone page's server (ADR 0011): Varnick clones this copy next to its binary, as it does zmx, at each launch (the
# launch snapshot), so edits in a checkout reach a running server only through a build and a restart. The tests and
# their fixtures stay behind, and a file left unchanged is left alone, so building twice changes nothing.
PHONE_PAGE_DIR := .build/release/PhonePage

# The catalog (option 01 of custom-apps-must-be-written-first): apps/, copied next to the binary as the Phone page is, and into
# the bundle's Resources by app-bundle, both through scripts/copy-catalog.sh: tracked files only, so a release carries committed
# files, and never node_modules or .DS_Store. Settings > Apps reads it from the resource folder, so the app and a checkout build
# share one path.
APPS_CATALOG_DIR := .build/release/apps

# The line `BuildStamp` reads, written as the last step of `make build` (where-it-breaks, Peers, has the rules).
BUILD_STAMP := .build/release/build-stamp
# The last good binary, kept while a build runs so a failed one can put it back.
GOOD_COPY := .build/release/Varnick.good

.PHONY: build build-steps check-peer check-apps check-licences engine-source check-mcp check-slots check-runs check-voice check-open check-messages check-secrets check-watches stop-watches check-scratch check-kit check-scratch-kit check-cookies check-engine check-download check-load check-titles check-transcripts check-update check-first-run check-banners check-report check-blurb check-keys check-zoom check-log check-windows check-move check-sparkle check-sparkle-delegate sparkle apps-catalog run stop install uninstall skill-link skill-unlink clean phone-page build-stamp sign-varnick sign-zmx sign-bun sign-zebkit sign-zebkit-locked zebkit-codesign text-helper check-tree check-saved check-panes bench-panes check-tree-zmx leftovers

# The metallib goes beside the binary in .build/release (the resource folder, which a bundle's Contents/Resources replaces; see
# ResourceFolder). After swift build, which creates .build/release. Signing Varnick binds the Info.plist the linker embeds (Package.swift):
# the linker's own ad-hoc signature leaves it unbound, and macOS needs it bound to find the
# microphone and system audio usage strings. SwiftPM doesn't relink when only Info.plist
# changed, so a newer Info.plist removes the binary first. Varnick and zmx are signed with the identity
# scripts/signing-identity.sh chooses; a build that can't choose or sign fails rather than signing ad hoc.
#
# A build that fails leaves the last good binary where it was, so a restart never starts a relinked, unsigned one: when the
# build stamp is no older than the binary (a good build), a clone of the binary is put back if any step fails. A build that was
# interrupted (^C, a kill) left its clone behind: the next build puts it back first, before it takes a new one.
build:
	@if [ -f $(GOOD_COPY) ]; then mv -f $(GOOD_COPY) .build/release/Varnick; echo "restored the build an interrupted one left"; fi; if [ -f .build/release/Varnick ] && [ -f $(BUILD_STAMP) ] && [ ! .build/release/Varnick -nt $(BUILD_STAMP) ]; then cp -c .build/release/Varnick $(GOOD_COPY); fi
	@[ ! Info.plist -nt .build/release/Varnick ] || rm -f .build/release/Varnick
	@$(MAKE) --no-print-directory build-steps || { \
	  if [ -f $(GOOD_COPY) ]; then mv -f $(GOOD_COPY) .build/release/Varnick; echo "restored the previous build"; fi; \
	  exit 1; }
	@rm -f $(GOOD_COPY)

# SwiftPM's saved plan watches Sources/Varnick, Package.swift and Package.resolved, not the folders of a package under Packages/: a file added
# there is left out of every build in a checkout that has built before ("has no member"). A newer Package.swift makes it plan again.
build-steps:
	@[ ! -f .build/release.yaml ] || [ -z "$$(find Packages -name .build -prune -o -type d -path '*/Sources/*' -newer .build/release.yaml -print)" ] || touch Package.swift
	swift build -c release
	@test -f $(METAL_STAMP) || $(MAKE) $(METAL_STAMP)
	@id=$$(scripts/signing-identity.sh) || exit 1; \
	  if [ "$$id" = - ] && [ "$$SIGN_IDENTITY" != - ] && ls .build/release/zmx.signer.* 2>/dev/null | grep -qv 'zmx\.signer\.adhoc$$'; then \
	    echo "error: signing: this checkout has been signed with an identity, and none is usable now. Fix the keychain, or set SIGN_IDENTITY=- to sign ad hoc on purpose." >&2; exit 1; fi; \
	  lockf .build/sign.lock $(MAKE) --no-print-directory sign-varnick sign-zmx sign-bun sign-zebkit SIGN_ID="$$id"
	@$(MAKE) --no-print-directory text-helper
	@$(MAKE) --no-print-directory phone-page
	@$(MAKE) --no-print-directory apps-catalog
	@$(MAKE) --no-print-directory build-stamp

# Without an identity, ad hoc and nothing else, as before. With one: the hardened runtime and the one entitlement in
# Varnick.entitlements. Either way the signature is verified strictly. The certificate's SHA-1 stays out of the log (@).
sign-varnick:
ifeq ($(SIGN_ID),-)
	codesign -f -s - -i $(LABEL) .build/release/Varnick
else
	@codesign -f -s "$(SIGN_ID)" -o runtime --timestamp=none --entitlements Varnick.entitlements -i $(LABEL) .build/release/Varnick
endif
	@codesign --verify --strict .build/release/Varnick

sign-zmx:
ifneq ($(SIGN_ID),-)
	@if [ ! -f $(ZMX_SIGNER_STAMP) ] && [ -f .build/release/zmx.signer.$(SIGN_ID) ]; then mv -f .build/release/zmx.signer.$(SIGN_ID) $(ZMX_SIGNER_STAMP); fi
endif
	@test -f $(ZMX_STAMP) || $(MAKE) --no-print-directory $(ZMX_STAMP)
	@test -f $(ZMX_SIGNER_STAMP) || $(MAKE) --no-print-directory $(ZMX_SIGNER_STAMP)

sign-bun:
ifneq ($(SIGN_ID),-)
	@if [ ! -f $(BUN_SIGNER_STAMP) ] && [ -f .build/release/bun.signer.$(SIGN_ID) ]; then mv -f .build/release/bun.signer.$(SIGN_ID) $(BUN_SIGNER_STAMP); fi
endif
	@test -f $(BUN_STAMP) || $(MAKE) --no-print-directory $(BUN_STAMP)
	@test -f $(BUN_SIGNER_STAMP) || $(MAKE) --no-print-directory $(BUN_SIGNER_STAMP)

# One at a time (two builds within a second, a merge's and an Upgrade's, would otherwise move one framework into the other), and a framework
# that is missing or whose root fails the strict check is fetched again. Ad hoc, the package's own signature has no seal to check.
sign-zebkit:
	@lockf .build/zebkit.lock $(MAKE) --no-print-directory sign-zebkit-locked

sign-zebkit-locked:
	@{ test -f $(ZEBKIT)/Versions/A/Zebkit && { [ "$(SIGN_ID)" = - ] || codesign --verify --strict $(ZEBKIT) 2>/dev/null; }; } || rm -f $(ZEBKIT_STAMP)
	@test -f $(ZEBKIT_STAMP) || $(MAKE) --no-print-directory $(ZEBKIT_STAMP)
	@test -f $(ZEBKIT_SIGNER_STAMP) || $(MAKE) --no-print-directory $(ZEBKIT_SIGNER_STAMP)

# agent.js and the reminders filter next to it. The packages install from the committed lockfile (frozen), without the Agent SDK's
# optional native Claude Code packages, which the helper never uses (it drives the user's own claude). Each file is written by rename,
# so a request during a build never reads half a file.
text-helper: $(AGENT_JS) $(AGENT_MODS)/reminders

$(AGENT_JS): $(TEXT_HELPER_DIR)/agent.ts $(TEXT_HELPER_DIR)/package.json $(TEXT_HELPER_DIR)/bun.lock $(BUN_STAMP)
	.build/release/bun install --cwd $(TEXT_HELPER_DIR) --frozen-lockfile --omit optional
	.build/release/bun build $(TEXT_HELPER_DIR)/agent.ts --target=bun --outfile=$@.tmp
	mv -f $@.tmp $@

# Only the filter's own files: its tests and tsconfig stay behind.
$(AGENT_MODS)/reminders: $(AGENT_JS)
	mkdir -p $(AGENT_MODS)/reminders
	rsync -a --delete --exclude 'tests/' --exclude 'tsconfig.json' $(TEXT_HELPER_DIR)/node_modules/@zabaca/agent/mods/reminders/ $(AGENT_MODS)/reminders/
	@touch $@

phone-page:
	mkdir -p $(PHONE_PAGE_DIR)
	rsync -a --delete --exclude '.DS_Store' --exclude '*.test.ts' --exclude 'fixtures/' PhonePage/ $(PHONE_PAGE_DIR)/

apps-catalog:
	scripts/copy-catalog.sh $(CURDIR)/$(APPS_CATALOG_DIR)

# Offline checks of every catalog entry (scripts/check-apps.sh; the rules are in CONTRIBUTING). `app-guard` runs it, so a release
# never ships a broken entry. `make check-apps APPS=<folder>` checks another folder.
APPS ?= apps
check-apps:
	@scripts/check-apps.sh $(APPS)

# The engine's licences and source (scripts/engine-licences.sh, pinned in scripts/engine-licences.pins; docs/releasing.md). `check-licences` is offline and
# `app-guard` runs it with the ZEBKIT_VERSION and ZEBKIT_SHA256 the build fetches with (a command line override included), so a build never ships
# the framework with a licences folder or pins that are not its own. `engine-source` fetches the
# source of every LGPL part at its pinned revision into .build/engine-source/, the one file a release attaches; it uploads nothing.
check-licences:
	@ZEBKIT_VERSION=$(ZEBKIT_VERSION) ZEBKIT_SHA256=$(ZEBKIT_SHA256) scripts/engine-licences.sh check

engine-source:
	@ZEBKIT_VERSION=$(ZEBKIT_VERSION) ZEBKIT_SHA256=$(ZEBKIT_SHA256) scripts/engine-licences.sh source

# What `Varnick --mcp` lists for each set of tools, with no running Varnick (scripts/check-mcp.sh). After `make build`;
# `make check-mcp BIN=<binary>` checks another build.
# It also builds the headless relay (Packages/VarnickPeer's `varnick-peer`, which the Mac build does not) and checks its tool server and its channel server.
BIN ?= .build/release/Varnick
RELAY ?= Packages/VarnickPeer/.build/debug/varnick-peer
check-mcp:
	@swift build --package-path Packages/VarnickPeer --product varnick-peer
	@scripts/check-mcp.sh $(BIN) $(RELAY)

# The slot function of automations (`AutomationSlot`, Packages/VarnickPeer) over a table of cases, with no Varnick and no files. Builds the
# check first, in the package's own folder (the headless relay builds there too), so it needs no `make build`.
check-slots:
	@swift run --package-path Packages/VarnickPeer slot-check

# The runs file (`TaskRunFile`, `TaskRunList`, `RunState`; Packages/VarnickPeer) over a table of cases, with no Varnick, no model and no network: an
# automation's Run written byte for byte as slice 1 wrote it, the file at versions 1, 2 and 3, and a Run an earlier build's Tasks wrote read and written
# back unchanged. Built the same way as check-slots.
check-runs:
	@swift run --package-path Packages/VarnickPeer runs-check

# The voice session's pure seams (`VoiceSession`, Packages/VarnickPeer; option 09 of listening-never-answers) over a table of cases: which session takes
# a request, the hint, what is typed in, the reply's cleaning, the Stop input's reading, a request's events and the search tool's arguments. No
# Varnick, no zmx, no claude and no network; its one file, a transcript, is written in a scratch folder. Built the same way as check-slots.
check-voice:
	@swift run --package-path Packages/VarnickPeer voice-check

# The pure parts of `tab_open` (`TabOpen`, `ClaudeSessionFile`, `OpenerNote`, Packages/VarnickPeer; option 01 of sessions-cant-start-sessions-in-other-projects)
# and of the note option 04 gives the session it opens: which project a word means, a session's name picked out of sample session files by id (in a scratch
# folder), the paragraph and its saved form, and where the appended system prompt goes in the claude command; and the decision of `tab_done` (`TabDone`, option 06):
# which marks, turns, closing and control let a session mark a tab Done, and which refusal is told first; and whether a Claude client that ended did so because the login shell found no
# `claude` (`ClaudeCommand.shellFoundNoClaude`, from the exit status or the raw wait status) and which line a pane that ended in its first seconds shows
# (`ClaudeCommand.quickExitLine`: a pane in zmx reports no status, so the login shell's answer decides). No Varnick, no claude and no network. Built
# the same way as check-slots.
check-open:
	@swift run --package-path Packages/VarnickPeer open-check

# The pure parts of messages between sessions (`SessionMessage`, `SendRules`, `MessageQueue`, `ChannelServer`, `ChannelPlugin`, `ChannelPolicy`,
# `ChannelChecklist`, `UserSettingsEdit`, Packages/VarnickPeer; option 01 of sessions-cant-reach-each-other-reliably): the plugin folder's files, the claude
# arguments with and without the channel, the channel server's answers and pushes, the queue (in a scratch folder), the reading of machine policy and the file
# Varnick writes, each checklist row's decision from what was read, the edit of Claude Code's user settings, and who may send to whom. No Varnick, no claude and
# no network. Built the same way as check-slots; `scripts/check-mcp.sh` runs the channel server's binary.
check-messages:
	@swift run --package-path Packages/VarnickPeer message-check

# The rules of a page's secret field (`AppSecret`, Packages/VarnickPeer; ADR 0060): which names are destinations, the user's list over the project's, what a list
# leaves out (a command Settings could not show whole, a character that hides or reorders), what an allowance holds (the entry and the content of the files its
# command names) and when it stops matching, the decision in its order (the door, the destination, the allowance, the rate), the value's own rules, the session's
# line, the command between an app's server and Varnick against a stand-in for Varnick (the value is in no request and no printed line), a listed command run in a
# scratch folder with the value on its standard input alone, and the Keychain destination against a throwaway keychain file made and deleted here: the item has no
# trusted reader, a read with no question allowed returns nothing, a value of any length up to the longest is stored whole, and a refused store (too long, a
# locked keychain) leaves the item that was there as it was; what a store ended after each of its steps leaves is planted and mended, a put-back that fails
# is said as it is, and eight stores of one name at once take turns. No Varnick, no network, and never the login keychain. Built the same way as check-slots.
check-secrets:
	@swift run --package-path Packages/VarnickPeer secret-check

# The pure parts of watches (`Watch`, `WatchRequest`, `WatchLines`, `WatchFilter`, `WatchPoll`, `WatchFold`, `WatchHeld`, `WatchRoute`, `WatchAutomation`, `WatchBackoff`,
# `WatchFolder`, `PollStateFile`, `WatchStream` and the watches file, Packages/VarnickPeer; slice f of the-inbox-reads-millions-of-rows-an-hour-while-nothing-happens, ADR 0054):
# the arguments of watch_start, the lines of a stream's file, the filter, a poll's baseline and seen lines, folding, the cap, the held events, the route's decision, the rule
# for an automation's run, the backoff, the files in a scratch folder, and the stream's script run for real in a scratch folder. No Varnick, no zmx and no network.
check-watches:
	@swift run --package-path Packages/VarnickPeer watch-check

# Ends every zmx session of a watch (varnick-watch-*): the first step of going back to a build without watches (ADR 0054, "Going back"). `make stop-watches ZMX=<zmx>` names another zmx.
stop-watches:
	@scripts/stop-watches.sh $(ZMX)

# Scratch's Send route (apps/scratch/send.ts, option 02 of `apps-cant-message-their-session`) over real HTTP, with a stand-in for Varnick's command: the host and
# cross-site guards, the connection's port, a guest's note for a request through Cloudflare or one that doesn't say it is the page's own, and the frame headers (ADR 0059), and the command's three exit statuses (scripts/scratch-send.test.ts).
# The secret field's route (apps/scratch/secret.ts, ADR 0060) the same way (scripts/scratch-secret.test.ts): the frame's document is given only to a frame's load of the
# page's own origin, with Varnick's words for the destination and a policy that gives it no origin; a store reaches the stand-in on standard input alone and is in no
# address, answer or logged line; cross-site, tunnelled, replayed and forged posts store nothing; and what the skill teaches. scripts/scratch-secret-frame.test.ts
# tries the frame in a headless Chromium, where the page's own script fails to read it, relabel it or fetch it (skipped, saying so, with no Chromium).
# No Varnick, no Vite and no network; it runs on the Bun `make build` fetches.
check-scratch:
	@.build/release/bun test scripts/scratch-send.test.ts scripts/scratch-secret.test.ts scripts/scratch-secret-frame.test.ts

# Varnick's kit (apps/scratch/kit; option 01 of `scratch-pages-start-from-nothing`) is add-only by version: what each version exports is recorded in kit/exports.json and the
# check fails when anything is gone or renamed, when the record or the catalog (skill/kit.md) lacks something, or when a colour can't be read in a theme (scripts/check-kit.ts);
# and freezing a page (skill/freeze.ts), with the layers above Varnick's (the user's folder and the project's: nearest piece wins, tokens cascade; scripts/kit-layers.test.ts) and
# which keys the kit's script gives a deck and a tab (scripts/kit-keys.test.ts), the gallery's model, a layer's catalog and examples and keeping a piece into a layer
# (scripts/kit-gallery.test.ts), that every piece of Varnick's kit is in the gallery with an example (check-kit.ts), and the markup layer (data-kit-markup) in kit.js against a stand-in document
# (scripts/kit-markup.test.ts; where its bar sits, in a headless Chromium when one is found: scripts/kit-markup-bar.test.ts) and the script that reads a round of marks over a stand-in CDP socket (skill/read-marks.ts; scripts/kit-markup-read.test.ts). Offline, on the Bun `make build` fetches. `app-guard` runs it. After an addition:
# `bun scripts/check-kit.ts --record`.
check-kit:
	@.build/release/bun scripts/check-kit.ts
	@.build/release/bun test scripts/kit.test.ts scripts/kit-layers.test.ts scripts/kit-keys.test.ts scripts/kit-gallery.test.ts scripts/scratch-freeze.test.ts scripts/kit-markup.test.ts scripts/kit-markup-bar.test.ts scripts/kit-markup-read.test.ts

# Scratch's server over real HTTP against a temporary project: the kit by one name, one React shared by a page and the kit, the kit's stylesheet and script by path, pages written
# before the kit loading as before, a frozen page, and the user's and the project's layers made after the server started (the nearest piece, the tokens, one React for pieces outside
# the scratch root, a reload told when a piece comes or goes, a frozen page keeping the merged kit; under a temporary HOME), and the gallery (its module, an example served only by
# its layer and name when it can be drawn, the catalog and examples still no files for a page, the gallery told, and no page reloaded, when one changes) (scripts/scratch-kit.test.ts). Fetches Vite (`bun install --frozen-lockfile` in apps/scratch) and React (Scratch's own install in the
# temporary project), so a local check, not part of the build. It runs on the Bun on the PATH, the one Scratch runs under in a pane: the bundled one's signature refuses Vite's native module.
check-scratch-kit:
	@cd apps/scratch && bun install --frozen-lockfile
	@bun test scripts/scratch-kit.test.ts

# What a page pane says when its page fails to load and when it tries again (`LoadFailure`, Packages/VarnickPeer; option 02 of `two-browser-panes`, step 6):
# the waiting text and 1.5 s of a local address, the host's reason and 3 s of a proxied page, the cases with no card, and which address the engine reports
# is the pane's own. No Varnick and no engine. Built the same way as check-slots.
check-load:
	@swift run --package-path Packages/VarnickPeer load-check

# The pure rule of WebKit's logins carried into Chromium once (`CookieCarry`, Packages/VarnickPeer; option 02 of two-browser-panes, step 4) over made-up cookies:
# what Chromium is given for a WebKit cookie's fields, which cookies are left out, which wins when Chromium holds one already, and when the copy is done; and the rule of
# session logins kept across a restart (`SessionLogins`, ADR 0048, 2026-12-21): which jar cookies are given an expiry 30 days ahead, which of those are refreshed, the cap. No
# Varnick, no WebKit and no engine. Built the same way as check-slots.
check-cookies:
	@swift run --package-path Packages/VarnickPeer cookie-check

# Which processes Resources gives the Chromium engine's row (`EngineHelpers`, Packages/VarnickPeer; option 02 of two-browser-panes, step 7) over made-up paths: a
# child of Varnick inside the framework's Helpers folder, and not another parent's, a lookalike folder's or another app's. No Varnick and no engine. Built the
# same way as check-slots.
check-engine:
	@swift run --package-path Packages/VarnickPeer engine-check

# The notes a page pane shows for a download its engine hook never hears of, because a session driving the page over CDP set its own download behavior, which goes ahead of the hook
# (`PageDownloadEvents` and `PageDownloadLedger`, Packages/VarnickPeer): the CDP messages read, a note held for the hook's claim and shown after it, never twice for a download the hook
# put a note over, progress at most twice a second, and the end. Made-up messages and times, no Varnick, no engine and no CDP. Built the same way as check-slots.
check-download:
	@swift run --package-path Packages/VarnickPeer download-check

# The rules of the title Varnick writes for a session with no name of its own (`SessionTitleRules`, Packages/VarnickPeer; ADR 0051) over made-up sessions: which are
# asked for a title and from which block, when a kept title is written again or dropped, the order, and what reply is taken for a title. No Varnick, no model
# and no database. Built the same way as check-slots.
check-titles:
	@swift run --package-path Packages/VarnickPeer title-check

# Listening's transcripts between paired Macs (`TranscriptDays`, `TranscriptFolders`, `TranscriptNote` and the `transcripts` request, Packages/VarnickPeer; option 01 of
# `transcripts-stay-on-one-mac`) over a scratch folder: which files the answering Mac sends and which lines, the budget and the whole-line cut, how the asking Mac appends,
# replaces and deletes, the folder per Mac and its naming, and the note sessions are told. No Varnick, no peer and no network. Built the same way as check-slots.
check-transcripts:
	@swift run --package-path Packages/VarnickPeer transcripts-check

# The self-update's pure rules (`SelfUpdate`, Packages/VarnickPeer; ADR 0052) over made-up values, with no Varnick, no Sparkle and no network: what a public key may be, the
# appcast entry a release writes and what it refuses, whether a signature verifies under the key the app carries, which feed a test may use, which quit the update's
# Restart question is asked for, and what every quit does (which asks the Quit card, which ends sessions, the card's keys). Built the same way as check-slots. `update-tool` is the same code, which `app-guard` and `app-appcast` run.
check-update:
	@swift run --package-path Packages/VarnickPeer update-check

# The small rules of a stranger's first hour (`FirstRun`, Packages/VarnickPeer; step 7 of released-but-not-launched) over made-up values, with no Varnick: what a pane's shell is
# given from the app's own environment, the line on the empty panel, when Open at login warns, and what Settings > Peers says of an installed copy.
check-first-run:
	@swift run --package-path Packages/VarnickPeer first-run-check

# When a notice gets a macOS banner and what it says (`NoticeBanner`, Packages/VarnickPeer; option 03 of sessions-finish-unnoticed) over made-up values, with no Varnick and no
# notification center: never outside an installed app, never with the switch off or for the pane being looked at, asked of macOS once at the first notice and never again after
# a refusal, the title and line alone with no transcript text, and what a click carries. Built the same way as check-slots.
check-banners:
	@swift run --package-path Packages/VarnickPeer banners-check

# What "Report a Problem…" and the crash offer open (`ProblemReport`, `CrashSummary`, Packages/VarnickPeer; vn-report) over made-up values, with no Varnick, no network and no browser:
# the address and the three facts it carries, that the field ids are the ones in `.github/ISSUE_TEMPLATE`, which crash report is offered and once, and that the crash summary holds no home
# path, user name, project or session name and fits the address. Built the same way as check-slots.
check-report:
	@swift run --package-path Packages/VarnickPeer report-check

# What a session row of the launcher's list shows of a match (`SessionBlurb`, `SessionRowLayout`, Packages/VarnickPeer) over made-up sessions, with no Varnick, no database and no screen: the
# words searched for, the exchanges that hold them with context and their labels and numbers, the emphasis of the words, the line saying what a session is and the order it falls back
# in, what a row says it is doing, and how tall each row is as the selection moves. Built the same way as check-slots.
check-blurb:
	@swift run --package-path Packages/VarnickPeer blurb-check

# Which keys move the launcher's selection before the search field sees them (`LauncherKeys`, Packages/VarnickPeer) over made-up presses, with no Varnick: ↑ and ↓ alone move it, and a chord,
# an input method's candidates, a Space's rename field and every other key are left to the field. Built the same way as check-slots.
check-keys:
	@swift run --package-path Packages/VarnickPeer keys-check

# A page pane's zoom levels (`PageZoom`, Packages/VarnickPeer; ADR 0048's amendment of 2026-12-15): the steps ⌘+ and ⌘− take from any level, the level a saved number is read as, what is saved
# (nothing at 100) and the script that sets it, with no Varnick and no engine. Built the same way as check-slots.
check-zoom:
	@swift run --package-path Packages/VarnickPeer zoom-check

# The app log's rotation (`LogRotation`, Packages/VarnickPeer) in a scratch folder, with no Varnick: the older files' names, when the log moves and how its older files
# move up, and that only a log this process writes its standard error to is turned over, the next lines going to a fresh file; and when a repeated failure is logged (`FailureRuns`). Built the same way as check-slots.
check-log:
	@swift run --package-path Packages/VarnickPeer log-check

# The session board's order (`BoardOrder`: newest update first in every column, ties by title), its Space and window list and what a card dropped on it does (`BoardSpaces`), and the pure rules of tab windows (`TabWindowPlacement`, `TabDrop`, `SearchOverlay`, `BoardOverlay`, `WindowFocus` and `WindowTabs`, Packages/VarnickPeer; option 01 of tabs-tied-to-one-window,
# slice 1) over made-up displays, with no Varnick and no screen: where a window goes when its display is gone and back and where a new one opens, what a tab dropped at a point does, where the launcher's and the board's overlays go, which pointer events a window beneath an overlay is not sent (`PointerShield`), which window and pane a focus key reaches, and which tabs a strip lists, where a new tab lands, which tab a window shows after one goes and whether a window is a new, empty one. Built the same way as check-slots.
check-windows:
	@swift run --package-path Packages/VarnickPeer windows-check

# The pure rules of moving a pane to another tab (`PaneMove`, Packages/VarnickPeer; option 01 of panes-cant-leave-their-tab) over made-up tabs and layouts, with no Varnick and no screen; the header of PaneMove.swift says which. Built the same way as check-slots.
check-move:
	@swift run --package-path Packages/VarnickPeer move-check

# What ends with a pane (`SessionTree`, `PaneProcesses`, `ProcessList`, Packages/VarnickPeer; option 01 of closed-panes-leave-their-processes-running, ADR 0057): which
# processes under a pane's program end with it and which stay (a zmx process, one that ignores hangup, each with what is under it), over made-up process tables, Linux's
# /proc lines, and then for real: a tree of the check's own processes in a scratch folder, each command in a process session of its own as Claude Code starts them, under a copy
# of the check named zmx, ended as `Zmx.kill` ends a pane's, and what an ended pane left running (`Leftovers`; option 03), named for a zmx folder of the check's own. No Varnick, no zmx and no network; it signals only processes it started. Built the same way as check-slots.
check-tree:
	@swift run --package-path Packages/VarnickPeer tree-check

# What a launch makes of saved data that is partly or wholly damaged (`decodeEach`, `SkippedEntry`, `DamagedDatabase`, Packages/VarnickPeer): a saved list read entry by
# entry, so one bad tab is left out and named and the rest load (as `SessionStore.State` reads `sessions.json`), which SQLite files count as a damaged database (and a
# locked, unreadable, empty or missing one doesn't), and the move aside that keeps a damaged one, its WAL with it, under a name with the time. Made-up entries and SQLite
# files in a scratch folder, no Varnick. Built the same way as check-slots.
check-saved:
	@swift run --package-path Packages/VarnickPeer saved-check

# What a Claude pane's watch finds changed in its files (`PaneFiles`, Packages/VarnickPeer) in a scratch folder, with no Varnick: the session file, the message file, the turn file
# and the transcript, each written in place, replaced by rename, truncated, deleted and made again, and changed with its date kept; what a look leaves unread, a look off the
# caller's thread, and the lines of a transcript's last 64 KB (`TranscriptReader`). Built the same way as check-slots.
check-panes:
	@swift run --package-path Packages/VarnickPeer pane-check

# What that look costs the main thread with 30 working Claude panes, in the timer's body and off the main thread as the app takes it (Packages/VarnickPeer/Sources/pane-check/Bench.swift):
# made-up panes in a scratch folder, no Varnick. A measure, not a check: it fails nothing and no other target runs it. Built for release, as the app is. `make bench-panes ARGS="--panes 40 --seconds 20"`.
bench-panes:
	@swift run -c release --package-path Packages/VarnickPeer pane-check bench $(ARGS)

# Every check above that needs no `make build`, no zmx and no network: the package's pure seams, in one target. CI runs it on a macOS runner
# (.github/workflows/ci.yml), which builds the package first so each `swift run` only links. A new check of that kind is added here too.
PEER_CHECKS := check-slots check-runs check-voice check-open check-messages check-secrets check-watches check-load check-cookies check-engine check-download check-titles check-transcripts check-update check-first-run check-banners check-report check-blurb check-keys check-zoom check-log check-windows check-move check-tree check-saved check-panes
check-peer: $(PEER_CHECKS)

# The same through zmx itself: a pane's zmx session per way of ending one (`Zmx.killNow`, `endConfirmed`, `endConfirmed(all:)`, `kill`), its program the same tree, in a throwaway
# zmx folder (`VARNICK_ZMX_DIR`), never the user's zmx sessions. After `make build`, whose zmx it links beside the check for the run (`Zmx.binary` looks nowhere else) and removes
# after, since the relay `check-mcp` builds in that folder must find none. `make check-tree-zmx ZMX_BIN=<zmx>` names another zmx. A local check, not part of the build.
ZMX_BIN ?= $(CURDIR)/.build/release/zmx
check-tree-zmx:
	@test -x "$(ZMX_BIN)" || { echo "error: check-tree-zmx: no zmx at $(ZMX_BIN) (make build first, or give ZMX_BIN)" >&2; exit 1; }
	@swift build --package-path Packages/VarnickPeer --product tree-check
	@bin=$$(swift build --package-path Packages/VarnickPeer --show-bin-path) && dir=$$(mktemp -d /tmp/zmx-check.XXXXXX) && ln -sf "$(ZMX_BIN)" "$$bin/zmx" && \
	  { VARNICK_ZMX_DIR=$$dir "$$bin/tree-check" --zmx; status=$$?; rm -f "$$bin/zmx"; rm -rf "$$dir"; exit $$status; }

# What this machine's Varnick would end now as left by ended panes (`Zmx.leftovers`; option 03 of closed-panes-leave-their-processes-running), from the user's own zmx folder:
# one line a process, with its pid, age, name and the start of its command line. It reads and prints and ends nothing: for a look before a build that ends them is run. After
# `make build`, whose zmx it links beside the check for the run, as check-tree-zmx does.
leftovers:
	@test -x "$(ZMX_BIN)" || { echo "error: leftovers: no zmx at $(ZMX_BIN) (make build first, or give ZMX_BIN)" >&2; exit 1; }
	@swift build --package-path Packages/VarnickPeer --product tree-check
	@bin=$$(swift build --package-path Packages/VarnickPeer --show-bin-path) && ln -sf "$(ZMX_BIN)" "$$bin/zmx" && \
	  { env -u VARNICK_ZMX_DIR "$$bin/tree-check" --leftovers; status=$$?; rm -f "$$bin/zmx"; exit $$status; }

# Offline: Sparkle's licence text is carried as LICENSES/Sparkle-LICENSE.txt, byte for byte the pinned release's LICENSE, and the notices name Sparkle. `app-guard` runs it;
# the fetch (`$(SPARKLE_STAMP)`) compares the tarball's own LICENSE with the file.
check-sparkle:
	@test -f LICENSES/Sparkle-LICENSE.txt || { echo "error: sparkle: LICENSES/Sparkle-LICENSE.txt is missing" >&2; exit 1; }
	@[ "$$(shasum -a 256 LICENSES/Sparkle-LICENSE.txt | cut -d' ' -f1)" = "$(SPARKLE_LICENSE_SHA256)" ] || { echo "error: sparkle: LICENSES/Sparkle-LICENSE.txt is not the licence of Sparkle $(SPARKLE_VERSION) that the Makefile pins" >&2; exit 1; }
	@grep -qF "Sparkle $(SPARKLE_VERSION)" THIRD_PARTY_NOTICES.md || { echo "error: sparkle: THIRD_PARTY_NOTICES.md does not name Sparkle $(SPARKLE_VERSION)" >&2; exit 1; }

# Sparkle's standard user driver delegate as Varnick implements it (gentle scheduled reminders, the version displayer) against the pinned framework: the protocol's method types,
# the selectors, and their spelling in Updates.swift. Fetches the framework (`make sparkle`) when it isn't there; no network after that. A wrong selector is a silent no-op in
# every installed copy and a wrong type a crash, and nothing else would say so.
check-sparkle-delegate: $(SPARKLE_STAMP)
	@scripts/check-sparkle-delegate.sh $(SPARKLE_DIR)/Sparkle.framework

# Moved into place by rename, so a reader never sees half a line. `git diff HEAD` looks at tracked files only:
# untracked ones don't make a build dirty. Outside a git checkout there is no commit to name, so there is no stamp.
build-stamp:
	@if commit=$$(git rev-parse HEAD 2>/dev/null); then \
	  dirty=0; git diff --quiet HEAD -- || dirty=1; \
	  branch=$$(git branch --show-current); \
	  line="commit=$$commit dirty=$$dirty$${branch:+ branch=$$branch} time=$$(date -u +%Y-%m-%dT%H:%M:%SZ)"; \
	  echo "$$line" > $(BUILD_STAMP).tmp && mv -f $(BUILD_STAMP).tmp $(BUILD_STAMP) && echo "stamp: $$line"; \
	else \
	  rm -f $(BUILD_STAMP); echo "not a git checkout: no build stamp"; \
	fi

$(METAL_STAMP):
	curl -sfL -o .build/mlx-metal.whl $(MLX_METAL_WHEEL)
	echo "$(MLX_METAL_SHA256)  .build/mlx-metal.whl" | shasum -a 256 -c -
	unzip -o -j -q .build/mlx-metal.whl mlx/lib/mlx.metallib -d $(dir $@)
	rm -f .build/mlx-metal.whl .build/release/mlx.metallib.*
	@touch $@

# Signed in the fetch folder and moved into place by rename, so daemons still running the old zmx keep their file
# (signing it in place would change pages under them). Without an identity it keeps the linker's own signature.
$(ZMX_STAMP):
	rm -rf .build/zmx-fetch && mkdir -p .build/zmx-fetch
	curl -sfL -o .build/zmx-fetch/zmx.tar.gz $(ZMX_URL)
	echo "$(ZMX_SHA256)  .build/zmx-fetch/zmx.tar.gz" | shasum -a 256 -c -
	tar -xzf .build/zmx-fetch/zmx.tar.gz -C .build/zmx-fetch zmx
	@if [ "$(SIGN_ID)" != - ]; then $(ZMX_CODESIGN) .build/zmx-fetch/zmx && codesign --verify --strict .build/zmx-fetch/zmx; fi
	mv -f .build/zmx-fetch/zmx .build/release/zmx
	rm -rf .build/zmx-fetch .build/release/zmx.*
	@touch $@ $(ZMX_SIGNER_STAMP)

# The same release signed by another identity (or by the first one): its protocol is unchanged, so running sessions
# survive, unlike a pin bump (ADR 0004). A Mac that has never signed zmx and still has no identity has nothing to do.
$(ZMX_SIGNER_STAMP):
	@if [ "$(SIGN_ID)" = - ] && ! ls .build/release/zmx.signer.* >/dev/null 2>&1; then \
	  echo "zmx: keeps the signature it was fetched with"; \
	else \
	  rm -rf .build/zmx-fetch && mkdir -p .build/zmx-fetch && cp .build/release/zmx .build/zmx-fetch/zmx && \
	  $(ZMX_CODESIGN) .build/zmx-fetch/zmx && codesign --verify --strict .build/zmx-fetch/zmx && \
	  mv -f .build/zmx-fetch/zmx .build/release/zmx && rm -rf .build/zmx-fetch; \
	fi
	rm -f .build/release/zmx.signer.*
	@touch $@

# bun is fetched, checked against its pinned hash and signed in the fetch folder, then moved into place by rename, as zmx is. Without an
# identity it keeps the signature Oven gave it.
$(BUN_STAMP):
	rm -rf .build/bun-fetch && mkdir -p .build/bun-fetch
	curl -sfL -o .build/bun-fetch/bun.zip $(BUN_URL)
	echo "$(BUN_SHA256)  .build/bun-fetch/bun.zip" | shasum -a 256 -c -
	unzip -q -j .build/bun-fetch/bun.zip bun-darwin-aarch64/bun -d .build/bun-fetch
	chmod +x .build/bun-fetch/bun
	@if [ "$(SIGN_ID)" != - ]; then $(BUN_CODESIGN) .build/bun-fetch/bun && codesign --verify --strict .build/bun-fetch/bun; fi
	mv -f .build/bun-fetch/bun .build/release/bun
	rm -rf .build/bun-fetch .build/release/bun.*
	@touch $@ $(BUN_SIGNER_STAMP)

# The same release signed by another identity (or by the first one): nothing is fetched again.
$(BUN_SIGNER_STAMP):
	@if [ "$(SIGN_ID)" = - ] && ! ls .build/release/bun.signer.* >/dev/null 2>&1; then \
	  echo "bun: keeps the signature it was fetched with"; \
	else \
	  rm -rf .build/bun-fetch && mkdir -p .build/bun-fetch && cp .build/release/bun .build/bun-fetch/bun && \
	  $(BUN_CODESIGN) .build/bun-fetch/bun && codesign --verify --strict .build/bun-fetch/bun && \
	  mv -f .build/bun-fetch/bun .build/release/bun && rm -rf .build/bun-fetch; \
	fi
	rm -f .build/release/bun.signer.*
	@touch $@

# Unpacked and checked in the fetch folder, then moved into place. A Chromium pane open in a running Varnick keeps the framework it mapped; a new pin
# shows in the next start. The package's Libraries link points at nothing (0.4.0 has no Libraries folder), which codesign refuses, so it goes.
$(ZEBKIT_STAMP):
	rm -rf .build/zebkit-fetch && mkdir -p .build/zebkit-fetch
	curl -sfL -o .build/zebkit-fetch/zebkit.tar.xz $(ZEBKIT_URL)
	echo "$(ZEBKIT_SHA256)  .build/zebkit-fetch/zebkit.tar.xz" | shasum -a 256 -c -
	tar -xJf .build/zebkit-fetch/zebkit.tar.xz -C .build/zebkit-fetch $(ZEBKIT_PACKAGE)/Zebkit.framework
	@if [ -L .build/zebkit-fetch/$(ZEBKIT_PACKAGE)/Zebkit.framework/Libraries ] && [ ! -e .build/zebkit-fetch/$(ZEBKIT_PACKAGE)/Zebkit.framework/Libraries ]; then \
	  rm .build/zebkit-fetch/$(ZEBKIT_PACKAGE)/Zebkit.framework/Libraries; fi
	@if [ "$(SIGN_ID)" != - ]; then $(MAKE) --no-print-directory zebkit-codesign ZEBKIT_DIR=.build/zebkit-fetch/$(ZEBKIT_PACKAGE)/Zebkit.framework; fi
	rm -rf $(ZEBKIT) && mv -f .build/zebkit-fetch/$(ZEBKIT_PACKAGE)/Zebkit.framework $(ZEBKIT)
	rm -rf .build/zebkit-fetch .build/release/zebkit.*
	@touch $@ $(ZEBKIT_SIGNER_STAMP)

# The same framework signed by another identity, or in another way: nothing is fetched again. Signed as a clone and moved into place, since a
# running Varnick holds the framework's pages and its helpers run from it, and signing in place would change them under it. The old one is
# moved aside first and deleted last, so an interrupted build leaves a framework in place (or none, which `sign-zebkit` fetches again).
$(ZEBKIT_SIGNER_STAMP):
	@if [ "$(SIGN_ID)" = - ] && ! ls .build/release/zebkit.signer.* >/dev/null 2>&1; then \
	  echo "zebkit: keeps the signature it was fetched with"; \
	else \
	  rm -rf .build/zebkit-fetch && mkdir -p .build/zebkit-fetch && cp -cR $(ZEBKIT) .build/zebkit-fetch/Zebkit.framework && \
	  $(MAKE) --no-print-directory zebkit-codesign ZEBKIT_DIR=.build/zebkit-fetch/Zebkit.framework && \
	  mv $(ZEBKIT) .build/zebkit-fetch/old.framework && test ! -e $(ZEBKIT) && mv .build/zebkit-fetch/Zebkit.framework $(ZEBKIT) && rm -rf .build/zebkit-fetch; \
	fi
	rm -f .build/release/zebkit.signer.*
	@touch $@

# The helper first, as nested code, then the framework; never --deep.
zebkit-codesign:
	@$(ZEBKIT_CODESIGN) $(ZEBKIT_HELPER_ENTITLEMENTS) "$(ZEBKIT_DIR)/Versions/A/Helpers/Zebkit Helper.app"
	@$(ZEBKIT_CODESIGN) $(ZEBKIT_DIR)/Versions/A
	@codesign --verify --strict --deep $(ZEBKIT_DIR)/Versions/A

# Sparkle, unpacked and checked in the fetch folder, then moved into place: the framework, the two tools a release needs (`sign_update`; `generate_keys` makes the key once)
# and the licence. Nothing here runs in a checkout's build. The framework stays as Sparkle signed it (ad hoc) until `sparkle-codesign` signs the copy in the app.
sparkle: $(SPARKLE_STAMP)

$(SPARKLE_STAMP):
	rm -rf .build/sparkle-fetch && mkdir -p .build/sparkle-fetch
	curl -sfL -o .build/sparkle-fetch/sparkle.tar.xz $(SPARKLE_URL)
	echo "$(SPARKLE_SHA256)  .build/sparkle-fetch/sparkle.tar.xz" | shasum -a 256 -c -
	tar -xJf .build/sparkle-fetch/sparkle.tar.xz -C .build/sparkle-fetch ./Sparkle.framework ./bin/sign_update ./bin/generate_keys ./LICENSE
	cmp .build/sparkle-fetch/LICENSE LICENSES/Sparkle-LICENSE.txt
	test -f .build/sparkle-fetch/Sparkle.framework/Versions/B/Sparkle
	rm -rf $(SPARKLE_DIR) && mkdir -p $(SPARKLE_DIR)
	mv .build/sparkle-fetch/Sparkle.framework .build/sparkle-fetch/bin $(SPARKLE_DIR)/
	rm -rf .build/sparkle-fetch
	@touch $@

# Inside out, never --deep (the XPC services and helpers first, the framework last), each with the identity, the hardened runtime and the secure timestamp; Sparkle's own
# documentation ("Sandboxing", Code Signing) gives the order and the flags. Varnick isn't sandboxed, so the two XPC services are signed but never used. The Downloader keeps the
# entitlements it was shipped with (none, in 2.10.1); the others lose theirs, which drops Autoupdate's `com.apple.application-identifier`, a restricted entitlement that would
# keep it from launching under a Developer ID. `$(SPARKLE_FRAMEWORK_DIR)` is the framework to sign and `$(SIGN_ID)` the identity.
sparkle-codesign:
	@codesign -f -s "$(SIGN_ID)" -o runtime --timestamp $(SPARKLE_FRAMEWORK_DIR)/Versions/B/XPCServices/Installer.xpc
	@codesign -f -s "$(SIGN_ID)" -o runtime --timestamp --preserve-metadata=entitlements $(SPARKLE_FRAMEWORK_DIR)/Versions/B/XPCServices/Downloader.xpc
	@codesign -f -s "$(SIGN_ID)" -o runtime --timestamp $(SPARKLE_FRAMEWORK_DIR)/Versions/B/Autoupdate
	@codesign -f -s "$(SIGN_ID)" -o runtime --timestamp $(SPARKLE_FRAMEWORK_DIR)/Versions/B/Updater.app
	@codesign -f -s "$(SIGN_ID)" -o runtime --timestamp $(SPARKLE_FRAMEWORK_DIR)
	@codesign --verify --strict --deep $(SPARKLE_FRAMEWORK_DIR)

# The restart runs in its own session so it outlives a Varnick session that ran `make run`.
run: build
	nohup perl -MPOSIX -e 'POSIX::setsid(); exec @ARGV' scripts/restart.sh >/dev/null 2>&1 &

stop:
	-@pkill -a -f '$(VARNICK_PROCESS)' || true

# Start at login via a LaunchAgent that runs this repo's release build (so `make build`
# updates what the next login starts). Also starts it now, and links the custom-apps skill into
# the user's skills so agents in any project find them (linked, not copied: one source). A link is
# made only when the path is free or already ours; anything else there is left alone.
install: build stop
	mkdir -p $(dir $(PLIST)) $(dir $(LOG))
	scripts/varnick-plist.sh $(LABEL) $(CURDIR) $(LOG) > $(PLIST)
	plutil -lint $(PLIST)
	-@launchctl bootout $(DOMAIN)/$(LABEL) 2>/dev/null || true
	launchctl bootstrap $(DOMAIN) $(PLIST)
	@$(MAKE) --no-print-directory skill-link

uninstall:
	-@launchctl bootout $(DOMAIN)/$(LABEL) 2>/dev/null || true
	rm -f $(PLIST)
	@$(MAKE) --no-print-directory skill-unlink

# "Ours" is a link whose target is the path `skill-link` writes. A dangling link or a file or folder
# of the user's own is not ours. Neither target fails when it leaves the entry alone.
skill-link:
	@for name in $(SKILL_NAMES); do \
	  link="$(SKILL_FOLDER)/$$name"; target="$(CURDIR)/.claude/skills/$$name"; \
	  if [ ! -e "$$link" ] && [ ! -L "$$link" ]; then \
	    mkdir -p "$(SKILL_FOLDER)" && ln -sfn "$$target" "$$link" && echo "linked $$link"; \
	  elif [ "$$(readlink "$$link")" = "$$target" ]; then \
	    echo "$$link already links here"; \
	  else \
	    echo "left $$link alone: it is not a link to $$target"; \
	  fi; \
	done
	@for name in $(SKILL_RETIRED); do \
	  link="$(SKILL_FOLDER)/$$name"; target="$(CURDIR)/.claude/skills/$$name"; \
	  if [ -L "$$link" ] && [ "$$(readlink "$$link")" = "$$target" ]; then \
	    rm -f "$$link" && echo "removed $$link: its skill is gone"; \
	  fi; \
	done

skill-unlink:
	@for name in $(SKILL_NAMES) $(SKILL_RETIRED); do \
	  link="$(SKILL_FOLDER)/$$name"; target="$(CURDIR)/.claude/skills/$$name"; \
	  if [ -L "$$link" ] && [ "$$(readlink "$$link")" = "$$target" ]; then \
	    rm -f "$$link" && echo "removed $$link"; \
	  elif [ -e "$$link" ] || [ -L "$$link" ]; then \
	    echo "left $$link alone: it is not a link to $$target"; \
	  fi; \
	done

# Leaves db/: it holds history Chrome may have already dropped.
clean:
	rm -rf .build

# `make app` (the maintainer's, on the Mac that holds the signing identity and the notary credentials): Varnick.app, signed inside
# out, notarized, stapled and zipped as .build/app/Varnick.zip, then the disk image Varnick.dmg made from that same app (`app-image`);
# the user attaches both to a GitHub release by hand (docs/releasing.md; ADR 0025, ADR 0026). Nothing is uploaded but to the notary service.
# The notary credential is one of two, on the command line or else in the git-ignored Makefile.local, and like the identity stays out of
# every tracked file: NOTARY_PROFILE names the keychain profile `notarytool` reads (which can't be read while the screen is locked), or
# NOTARY_KEY, NOTARY_KEY_ID and NOTARY_ISSUER give an App Store Connect API key file (which can). A key set wins over a profile.
# CHECK_BUILD=1 lets a build off main run every step but the zip. `app-bundle` stops before anything is sent, so the signed bundle can be checked first.
export NOTARY_PROFILE NOTARY_KEY NOTARY_KEY_ID NOTARY_ISSUER
# The one place that turns the credential into notarytool arguments, for every submit and log. The values stay in the environment, and
# every recipe line that uses this starts with @, so make never prints them.
NOTARY_AUTH = $(if $(NOTARY_KEY),--key "$$NOTARY_KEY" --key-id "$$NOTARY_KEY_ID" --issuer "$$NOTARY_ISSUER",--keychain-profile "$$NOTARY_PROFILE")
APP_DIR := .build/app
APP := $(APP_DIR)/Varnick.app
APP_ZIP := $(APP_DIR)/Varnick.zip
APP_DMG := $(APP_DIR)/Varnick.dmg
# The appcast every Mac reads (`app-appcast`), attached to the release beside the disk image and the zip.
APP_APPCAST := $(APP_DIR)/appcast.xml
# The release's own rules for the self-update (Packages/VarnickPeer, `update-tool`): the key check and the appcast entry. Built by `app-guard`.
UPDATE_TOOL := Packages/VarnickPeer/.build/debug/update-tool
# A check build's image has another name, so it never looks publishable.
APP_DMG_CHECK := $(APP_DIR)/Varnick-check.dmg
# What dmgbuild writes: a published image is moved to Varnick.dmg only once it has passed every step.
DMG_BUILD = $(if $(filter 1,$(CHECK_BUILD)),$(APP_DMG_CHECK),$(APP_DIR)/Varnick-building.dmg)
# dmgbuild writes the image window's layout (the .DS_Store) itself, with no Finder window, so it runs with the screen locked. Nothing of
# it ships. Pinned with its two libraries, all pure Python and MIT; uvx runs it (the badge-icon extra, which needs PyObjC, is not used).
DMGBUILD := uvx --from dmgbuild==1.6.7 --with ds_store==1.3.3 --with mac_alias==2.2.3 dmgbuild
# Both numbers come from the commit's time in UTC: 2026.10.9 and 20261009.1954. The short one has no leading zeros.
APP_COMMIT_TIME = $(shell git show -s --format=%ct HEAD)
APP_SHORT_VERSION = $(shell date -u -r $(APP_COMMIT_TIME) +%Y.%m.%d | sed 's/\.0*\([0-9]\)/.\1/g')
APP_BUILD_VERSION = $(shell date -u -r $(APP_COMMIT_TIME) +%Y%m%d.%H%M)

.PHONY: app app-bundle app-assemble bed-app bed app-guard app-image app-appcast sparkle-codesign

# Every refusal is one `error:` line, and none reaches the build. The identity's script says its own reasons.
app-guard:
	@$(MAKE) --no-print-directory check-apps
	@$(MAKE) --no-print-directory check-kit
	@$(MAKE) --no-print-directory check-licences
	@if ! git diff --quiet HEAD --; then echo "error: app: the checkout has changes to tracked files; a published build matches a commit" >&2; exit 1; fi
	@scripts/signing-identity.sh --developer-id >/dev/null || { echo "error: app: no Developer ID Application identity to sign with (an app is never ad hoc); fix SIGN_IDENTITY in Makefile.local" >&2; exit 1; }
	@command -v uvx >/dev/null || { echo "error: app: no uvx on the PATH; the disk image is built with dmgbuild, which uvx runs (uv: https://docs.astral.sh/uv/)" >&2; exit 1; }
	@$(MAKE) --no-print-directory check-sparkle
	@$(MAKE) --no-print-directory check-sparkle-delegate
	@swift build -q --package-path Packages/VarnickPeer --product update-tool
	@if [ "$(CHECK_BUILD)" = 1 ]; then \
	  $(UPDATE_TOOL) check-key "$$(plutil -extract SUPublicEDKey raw -o - Info.plist)" 2>/dev/null || echo "note: app: SUPublicEDKey in Info.plist is not a usable key, so the app built here never starts the updater (a check build, never published)"; \
	  echo "note: app: a check build starts its updater only with a test feed (the sparkleTestFeed default), and carries the release key unless SPARKLE_PUBLIC_KEY is given"; \
	else \
	  $(UPDATE_TOOL) check-key "$$(plutil -extract SUPublicEDKey raw -o - Info.plist 2>/dev/null)" || { echo "error: app: a published build needs the real public key in Info.plist (SUPublicEDKey); the app would refuse every update it was sent. CHECK_BUILD=1 builds without it" >&2; exit 1; }; \
	fi
	@if [ -n "$$NOTARY_KEY$$NOTARY_KEY_ID$$NOTARY_ISSUER" ]; then \
	  if [ -z "$$NOTARY_KEY" ] || [ -z "$$NOTARY_KEY_ID" ] || [ -z "$$NOTARY_ISSUER" ]; then echo "error: app: the notary API key is incomplete; NOTARY_KEY, NOTARY_KEY_ID and NOTARY_ISSUER go together (Makefile.local.example)" >&2; exit 1; fi; \
	  if [ ! -f "$$NOTARY_KEY" ] || [ ! -r "$$NOTARY_KEY" ]; then echo "error: app: NOTARY_KEY isn't a readable file" >&2; exit 1; fi; \
	elif [ -z "$$NOTARY_PROFILE" ]; then echo "error: app: no notary credential; set NOTARY_PROFILE, or NOTARY_KEY with NOTARY_KEY_ID and NOTARY_ISSUER, in Makefile.local or on the command line (Makefile.local.example)" >&2; exit 1; fi
	@if [ "$(CHECK_BUILD)" != 1 ]; then \
	  if [ -z "$(SPARKLE_KEY_FILE)" ]; then echo "error: app: no EdDSA private key file for the update's signature; set SPARKLE_KEY_FILE in Makefile.local or on the command line (docs/releasing.md, \"The key\")" >&2; exit 1; fi; \
	  if [ ! -f "$(SPARKLE_KEY_FILE)" ] || [ ! -r "$(SPARKLE_KEY_FILE)" ]; then echo "error: app: SPARKLE_KEY_FILE isn't a readable file" >&2; exit 1; fi; \
	  case "$$(stat -L -f %Lp "$(SPARKLE_KEY_FILE)")" in 400|600) ;; *) echo "error: app: SPARKLE_KEY_FILE can be read by others; chmod 600 it" >&2; exit 1 ;; esac; \
	  if [ "$$(git branch --show-current)" != main ] || ! git merge-base --is-ancestor HEAD origin/main 2>/dev/null; then \
	    echo "error: app: a published build comes from main, with HEAD in origin/main as last fetched; CHECK_BUILD=1 builds anything else, without the zip" >&2; exit 1; fi; fi

# The files of Varnick.app, unsigned, from what `make build` left and the Sparkle framework: one recipe for the release (`app-bundle`) and the test
# bed (`bed-app`), so what the bed runs is laid out as what ships. It builds and signs nothing.
app-assemble:
	rm -rf $(APP) $(APP_DIR)/Varnick.iconset
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	cp -c .build/release/Varnick $(APP)/Contents/MacOS/Varnick
	cp -c .build/release/zmx $(APP)/Contents/MacOS/zmx
	mkdir -p $(APP)/Contents/Helpers
	cp -c .build/release/bun $(APP)/Contents/Helpers/bun
	mkdir -p $(APP)/Contents/Frameworks
	cp -cR $(ZEBKIT) $(APP)/Contents/Frameworks/Zebkit.framework
	cp -cR $(SPARKLE_DIR)/Sparkle.framework $(APP)/Contents/Frameworks/Sparkle.framework
	cp -c .build/release/agent.js $(APP)/Contents/Resources/agent.js
	rsync -a .build/release/mods/ $(APP)/Contents/Resources/mods/ --exclude '.DS_Store'
	cp -c .build/release/mlx.metallib $(APP)/Contents/Resources/mlx.metallib
	rsync -a PhonePage/ $(APP)/Contents/Resources/PhonePage/ --exclude '.DS_Store' --exclude '*.test.ts' --exclude 'fixtures/'
	scripts/copy-catalog.sh $(CURDIR)/$(APP)/Contents/Resources/apps
	cp .build/release/build-stamp $(APP)/Contents/Resources/build-stamp
	mkdir -p $(APP)/Contents/Resources/skills
	for name in $(SKILL_NAMES); do cp -RL .claude/skills/$$name $(APP)/Contents/Resources/skills/$$name || exit 1; done
	find $(APP) -name .DS_Store -delete
	cp LICENSE THIRD_PARTY_NOTICES.md $(APP)/Contents/Resources/
	cp -R LICENSES $(APP)/Contents/Resources/LICENSES
	swiftc -O -parse-as-library scripts/make-icon.swift Sources/Varnick/FoldMark.swift -o $(APP_DIR)/make-icon
	$(APP_DIR)/make-icon $(APP_DIR)/Varnick.iconset
	iconutil -c icns -o $(APP)/Contents/Resources/Varnick.icns $(APP_DIR)/Varnick.iconset
	cp Info.plist $(APP)/Contents/Info.plist
	plutil -insert CFBundleExecutable -string Varnick $(APP)/Contents/Info.plist
	plutil -insert CFBundlePackageType -string APPL $(APP)/Contents/Info.plist
	plutil -insert CFBundleIconFile -string Varnick $(APP)/Contents/Info.plist
	plutil -insert CFBundleShortVersionString -string $(APP_SHORT_VERSION) $(APP)/Contents/Info.plist
	plutil -insert CFBundleVersion -string $(APP_BUILD_VERSION) $(APP)/Contents/Info.plist
	plutil -insert LSMinimumSystemVersion -string 14.0 $(APP)/Contents/Info.plist
	plutil -insert LSUIElement -bool YES $(APP)/Contents/Info.plist
	plutil -insert VarnickCommit -string "$$(git rev-parse HEAD)" $(APP)/Contents/Info.plist
	plutil -insert SUFeedURL -string "$(SPARKLE_FEED_URL)" $(APP)/Contents/Info.plist
	plutil -insert SUEnableSystemProfiling -bool NO $(APP)/Contents/Info.plist
	plutil -insert SUVerifyUpdateBeforeExtraction -bool YES $(APP)/Contents/Info.plist
	plutil -insert SUAllowsAutomaticUpdates -bool NO $(APP)/Contents/Info.plist

# The bundle the test bed runs in a virtual machine (scripts/bed): the release's own layout, signed ad hoc so it needs no identity, and marked a check
# build so it never starts its updater. It builds ad hoc, so it refuses in a checkout a Varnick is running from, whose next restart would start a build
# with none of its macOS permissions.
bed-app:
	@! pgrep -a -f '$(VARNICK_PROCESS)' >/dev/null || { echo "error: bed-app: a Varnick is running from this checkout; build the bed from a worktree" >&2; exit 1; }
	@SIGN_IDENTITY=- $(MAKE) --no-print-directory build
	@$(MAKE) --no-print-directory $(SPARKLE_STAMP)
	@$(MAKE) --no-print-directory app-assemble
	plutil -insert VarnickCheckBuild -bool YES $(APP)/Contents/Info.plist
	@$(MAKE) --no-print-directory zebkit-codesign ZEBKIT_DIR=$(APP)/Contents/Frameworks/Zebkit.framework SIGN_ID=-
	codesign -f -s - -i $(LABEL) $(APP)
	codesign --verify --strict --deep $(APP)

# This checkout's build, run and driven in a throwaway virtual machine (docs/test-bed.md): it touches no Varnick of this Mac's.
bed: bed-app
	uv run scripts/bed/bed.py smoke

# Signing is inside out, never --deep: zmx, bun and the framework (`zebkit-codesign`) first, then the bundle with its entitlements and
# identifier. All carry the secure timestamp that only notarization needs. Lines that name the identity start with @.
app-bundle: app-guard
	@$(MAKE) --no-print-directory build
	@$(MAKE) --no-print-directory $(SPARKLE_STAMP)
	@if [ "$(CHECK_BUILD)" != 1 ]; then \
	  signature=$$($(SPARKLE_DIR)/bin/sign_update --ed-key-file "$(SPARKLE_KEY_FILE)" -p Info.plist) && \
	  $(UPDATE_TOOL) verify --archive Info.plist --signature "$$signature" --public-key "$$(plutil -extract SUPublicEDKey raw -o - Info.plist)" \
	    || { echo "error: app: SPARKLE_KEY_FILE doesn't hold the private half of SUPublicEDKey in Info.plist; found now, not after the notary service has waited (docs/releasing.md, \"The key\")" >&2; exit 1; }; fi
	rm -f $(APP_ZIP) $(APP_ZIP).sha256 $(APP_APPCAST)
	@$(MAKE) --no-print-directory app-assemble
	@if [ "$(CHECK_BUILD)" = 1 ]; then \
	  plutil -insert VarnickCheckBuild -bool YES $(APP)/Contents/Info.plist; \
	  if [ -n "$(SPARKLE_PUBLIC_KEY)" ]; then \
	    $(UPDATE_TOOL) check-key "$(SPARKLE_PUBLIC_KEY)" && plutil -replace SUPublicEDKey -string "$(SPARKLE_PUBLIC_KEY)" $(APP)/Contents/Info.plist || exit 1; fi; fi
	plutil -lint $(APP)/Contents/Info.plist
	@id=$$(scripts/signing-identity.sh --developer-id 2>/dev/null) || { echo "error: app: no Developer ID Application identity" >&2; exit 1; }; \
	  codesign -f -s "$$id" -o runtime --timestamp $(APP)/Contents/MacOS/zmx || exit 1; \
	  codesign -f -s "$$id" -o runtime --timestamp --entitlements Bun.entitlements -i $(BUN_IDENTIFIER) $(APP)/Contents/Helpers/bun || exit 1; \
	  $(MAKE) --no-print-directory zebkit-codesign ZEBKIT_DIR=$(APP)/Contents/Frameworks/Zebkit.framework ZEBKIT_TIMESTAMP=--timestamp SIGN_ID="$$id" || exit 1; \
	  $(MAKE) --no-print-directory sparkle-codesign SPARKLE_FRAMEWORK_DIR=$(APP)/Contents/Frameworks/Sparkle.framework SIGN_ID="$$id" || exit 1; \
	  codesign -f -s "$$id" -o runtime --timestamp --entitlements Varnick.entitlements -i $(LABEL) $(APP) || exit 1
	@helper="$(APP)/Contents/Frameworks/Zebkit.framework/Versions/A/Helpers/Zebkit Helper.app"; \
	  { codesign -d --verbose=2 "$$helper" 2>&1 | grep -q 'flags=0x[0-9a-f]*([a-z,]*runtime' && codesign -d --entitlements - --xml "$$helper" 2>/dev/null | grep -q 'com.apple.security.cs.allow-jit'; } \
	  || { echo "error: app: the framework's helper lacks the hardened runtime or the allow-jit entitlement (Zebkit.entitlements, ADR 0048); notarization wouldn't say" >&2; exit 1; }
	@for part in XPCServices/Installer.xpc XPCServices/Downloader.xpc Autoupdate Updater.app .; do \
	  piece="$(APP)/Contents/Frameworks/Sparkle.framework/Versions/B/$$part"; \
	  info=$$(codesign -d --verbose=2 "$$piece" 2>&1); \
	  { printf '%s\n' "$$info" | grep -q 'flags=0x[0-9a-f]*([a-z,]*runtime' && printf '%s\n' "$$info" | grep -q '^Timestamp=' && ! printf '%s\n' "$$info" | grep -q 'Signature=adhoc'; } \
	    || { echo "error: app: Sparkle's $$part lacks the hardened runtime, the secure timestamp or the identity; notarization wouldn't say which (docs/agents/where-it-breaks.md, Signing)" >&2; exit 1; }; \
	  if codesign -d --entitlements - --xml "$$piece" 2>/dev/null | grep -q 'application-identifier'; then \
	    echo "error: app: Sparkle's $$part still carries com.apple.application-identifier, a restricted entitlement a Developer ID can't hold" >&2; exit 1; fi; \
	done
	codesign --verify --deep --strict --verbose=2 $(APP)

# The notary service answers in minutes, the first time perhaps longer. Anything but Accepted prints its log and fails.
app: app-bundle
	@rm -f $(APP_DIR)/notarize.zip
	ditto -c -k --keepParent $(APP) $(APP_DIR)/notarize.zip
	@echo "submitting to the notary service, and waiting for its answer"
	@xcrun notarytool submit $(APP_DIR)/notarize.zip $(NOTARY_AUTH) --wait > $(APP_DIR)/notary.out 2>&1; \
	  rm -f $(APP_DIR)/notarize.zip; cat $(APP_DIR)/notary.out; \
	  id=$$(sed -n 's/^ *id: *//p' $(APP_DIR)/notary.out | head -1); status=$$(sed -n 's/^ *status: *//p' $(APP_DIR)/notary.out | tail -1); \
	  if [ "$$status" != Accepted ]; then \
	    echo "error: app: the notary service didn't accept the app (status: $${status:-none}); what notarytool said is above" >&2; \
	    if [ -n "$$id" ]; then xcrun notarytool log "$$id" $(NOTARY_AUTH); fi; exit 1; fi
	xcrun stapler staple $(APP)
	xcrun stapler validate $(APP)
	@spctl -a -vv -t exec $(APP) 2>&1 | tee $(APP_DIR)/spctl.out; grep -q 'source=Notarized Developer ID' $(APP_DIR)/spctl.out || { echo "error: app: Gatekeeper doesn't accept the app as notarized" >&2; exit 1; }
	@if [ "$(CHECK_BUILD)" = 1 ]; then echo "CHECK_BUILD=1: no zip written"; else \
	  rm -f $(APP_ZIP) $(APP_ZIP).sha256 && ditto -c -k --keepParent $(APP) $(APP_ZIP) && \
	  (cd $(APP_DIR) && shasum -a 256 Varnick.zip > Varnick.zip.sha256 && cat Varnick.zip.sha256); fi
	@if [ "$(CHECK_BUILD)" != 1 ]; then $(MAKE) --no-print-directory app-appcast || exit 1; fi
	@$(MAKE) --no-print-directory app-image FROM_APP=1
	@if [ "$(CHECK_BUILD)" != 1 ]; then \
	  echo "version $$(plutil -extract CFBundleShortVersionString raw $(APP)/Contents/Info.plist) ($$(plutil -extract CFBundleVersion raw $(APP)/Contents/Info.plist)), commit $$(plutil -extract VarnickCommit raw $(APP)/Contents/Info.plist)" && \
	  echo "the published build: $(APP_DMG), $(APP_ZIP) and $(APP_APPCAST)"; fi

# The appcast, written once the zip is stapled and zipped (`app`), or by hand for a zip made some other way (`make app-appcast APP_ZIP=<zip> APP=<app> APP_APPCAST=<file>`): the
# zip signed with the EdDSA key in SPARKLE_KEY_FILE, that signature checked under the SUPublicEDKey of the app the zip holds (a key file that isn't the release key would make
# an appcast no Mac accepts), and the entry written by `update-tool` (ADR 0052). RELEASE_TAG is the tag docs/releasing.md step 4 creates, `v` and the short version unless a
# release of the same date already exists; the zip's address in the appcast is that release's. Nothing is uploaded.
RELEASE_TAG ?= v$(APP_SHORT_VERSION)
app-appcast:
	@swift build -q --package-path Packages/VarnickPeer --product update-tool
	@test -f "$(APP_ZIP)" || { echo "error: app-appcast: no $(APP_ZIP) to sign" >&2; exit 1; }
	@test -n "$(SPARKLE_KEY_FILE)" && test -f "$(SPARKLE_KEY_FILE)" || { echo "error: app-appcast: SPARKLE_KEY_FILE isn't a file (docs/releasing.md, \"The key\")" >&2; exit 1; }
	@$(MAKE) --no-print-directory $(SPARKLE_STAMP)
	@signature=$$($(SPARKLE_DIR)/bin/sign_update --ed-key-file "$(SPARKLE_KEY_FILE)" -p "$(APP_ZIP)") || { echo "error: app-appcast: sign_update didn't sign the zip" >&2; exit 1; }; \
	  rm -f $(APP_APPCAST).tmp; \
	  $(UPDATE_TOOL) appcast --archive "$(APP_ZIP)" --signature "$$signature" \
	    --public-key "$$(plutil -extract SUPublicEDKey raw -o - $(APP)/Contents/Info.plist)" \
	    --short "$$(plutil -extract CFBundleShortVersionString raw -o - $(APP)/Contents/Info.plist)" \
	    --build "$$(plutil -extract CFBundleVersion raw -o - $(APP)/Contents/Info.plist)" \
	    --tag "$(RELEASE_TAG)" --time "$(APP_COMMIT_TIME)" > $(APP_APPCAST).tmp || { rm -f $(APP_APPCAST).tmp; exit 1; }; \
	  mv -f $(APP_APPCAST).tmp $(APP_APPCAST)
	@echo "the appcast: $(APP_APPCAST) for release tag $(RELEASE_TAG) (create the release with exactly this tag)"

# The disk image, made from the app already in $(APP_DIR) (stapled, when `app` runs it): Varnick, an arrow and a shortcut to Applications
# on a background drawn from the Fold, laid out by scripts/dmg-settings.json (its paths are relative to the checkout, where make runs).
# Signed with the Developer ID and the secure timestamp, no hardened runtime (that is for code), then notarized, stapled and assessed as
# a disk image. CHECK_BUILD=1 stops before the notary service and writes Varnick-check.dmg, never Varnick.dmg: the first image
# notarization is the first real `make app`. Publishing runs only from `app` (FROM_APP=1, internal) or after app-guard's checks, and
# only on an app with a stapled ticket, so it never notarizes whatever .build/app happens to hold.
app-image: $(if $(filter 1,$(FROM_APP)),,$(if $(filter 1,$(CHECK_BUILD)),,app-guard))
	@test -d $(APP) || { echo "error: app-image: no $(APP); make app-bundle builds it" >&2; exit 1; }
	@if [ "$(CHECK_BUILD)" != 1 ]; then xcrun stapler validate $(APP) >/dev/null 2>&1 || { echo "error: app-image: $(APP) has no stapled notarization ticket; make app makes the published image" >&2; exit 1; }; fi
	rm -rf $(APP_DIR)/dmg-background
	swiftc -O -parse-as-library scripts/make-dmg-background.swift Sources/Varnick/FoldMark.swift -o $(APP_DIR)/make-dmg-background
	$(APP_DIR)/make-dmg-background $(APP_DIR)/dmg-background
	rm -f $(DMG_BUILD) $(DMG_BUILD).sha256
	@if [ "$(CHECK_BUILD)" != 1 ]; then rm -f $(APP_DMG) $(APP_DMG).sha256; fi
	$(DMGBUILD) -s scripts/dmg-settings.json Varnick $(DMG_BUILD)
	@id=$$(scripts/signing-identity.sh --developer-id 2>/dev/null) || { echo "error: app-image: no Developer ID Application identity" >&2; exit 1; }; \
	  codesign -f -s "$$id" --timestamp $(DMG_BUILD) || exit 1
	codesign --verify --verbose=2 $(DMG_BUILD)
	hdiutil verify $(DMG_BUILD)
	@if [ "$(CHECK_BUILD)" = 1 ]; then echo "CHECK_BUILD=1: $(DMG_BUILD) is signed and verified, not sent to the notary service; no Varnick.dmg written"; else \
	  echo "submitting the disk image to the notary service, and waiting for its answer"; \
	  xcrun notarytool submit $(DMG_BUILD) $(NOTARY_AUTH) --wait > $(APP_DIR)/notary-dmg.out 2>&1; \
	  cat $(APP_DIR)/notary-dmg.out; \
	  id=$$(sed -n 's/^ *id: *//p' $(APP_DIR)/notary-dmg.out | head -1); status=$$(sed -n 's/^ *status: *//p' $(APP_DIR)/notary-dmg.out | tail -1); \
	  if [ "$$status" != Accepted ]; then \
	    echo "error: app-image: the notary service didn't accept the disk image (status: $${status:-none}); what notarytool said is above" >&2; \
	    if [ -n "$$id" ]; then xcrun notarytool log "$$id" $(NOTARY_AUTH); fi; exit 1; fi; \
	  xcrun stapler staple $(DMG_BUILD) && xcrun stapler validate $(DMG_BUILD) || exit 1; \
	  spctl -a -vv -t open --context context:primary-signature $(DMG_BUILD) 2>&1 | tee $(APP_DIR)/spctl-dmg.out; \
	  grep -q 'source=Notarized Developer ID' $(APP_DIR)/spctl-dmg.out || { echo "error: app-image: Gatekeeper doesn't accept the disk image as notarized" >&2; exit 1; }; \
	  mv -f $(DMG_BUILD) $(APP_DMG) && (cd $(APP_DIR) && shasum -a 256 Varnick.dmg > Varnick.dmg.sha256 && cat Varnick.dmg.sha256); fi
