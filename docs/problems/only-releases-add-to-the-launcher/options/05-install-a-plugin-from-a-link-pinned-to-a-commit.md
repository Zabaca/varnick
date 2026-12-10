---
problem: only-releases-add-to-the-launcher
title: Install a plugin from a link pinned to a commit, after a sheet that shows what it declares, and update it only when the user asks
summary: Recommended as the first way in, with option 01 (or option 04). Settings › Plugins gains Install from a link. Two kinds of link are accepted: a GitHub repository's page at a full commit, optionally a folder of it, or an HTTPS tarball with its SHA-256. A branch or a tag is refused, so the link names exactly what installs. Varnick downloads the commit's archive, unpacks it into a hidden staging folder under strict rules (no links, no paths outside, a size cap), reads the manifest, and shows a sheet: the source and commit, the commands, the declared hosts and secrets, and the plain line that the code runs as the user with Varnick's macOS permissions. Install renames the folder into place and records the source and the consent. Check for update asks GitHub for the newest release, or the default branch, only when pressed. It shows the commit change and any changed declarations, and a changed declaration needs consent again. No git is needed, there is no background request and no index; links travel in READMEs and messages. Amends ADR 0027's "only reviewed code reaches a switch", which now speaks for the Catalog alone. Rough effort is four days.
status: proposed
---

## Solution

**Install from a link** is a field and a button in Settings › Plugins, with the experimental switch on. It accepts two kinds of link:

- **A GitHub repository at a commit:** the address GitHub shows for a commit's files, with the full 40-character commit, and optionally a folder in it for a repository that holds several plugins. Authors copy it from their browser.
- **A tarball anywhere over HTTPS,** with its SHA-256 after `#sha256=`.

A branch name, a tag or a short commit is refused with a line saying to link a commit. A pinned link names one set of files for good: what the author pushes later doesn't change what the link installs.

**The install:**
1. **Download.** Varnick downloads the archive of that commit (or the tarball) into a hidden staging folder in `~/.varnick/plugins/`. It checks the tarball's digest before unpacking.
2. **Unpack under strict rules,** listed under Implementation Decisions, then read the manifest.
3. **The sheet** shows:
   - the plugin's name and description;
   - its source: the repository's owner and name with the commit, or the host and the digest;
   - its size;
   - its commands, its declared hosts and its secrets;
   - the plain line: its code runs as you, with Varnick's macOS permissions, and Varnick checks only what passes through it.
4. **Install** renames the folder into place, writes the source beside the manifest, and records the consent, so the plugin is on.

**Updates come only when the user asks.** Check for update on a plugin's row asks GitHub for the repository's newest release, or the head of its default branch when it has none.
- **What it shows:** the commit change, a link to compare the two on GitHub, and any change in the declarations.
- **Update** installs the newer commit the same way. The old folder goes to the Trash, and the plugin's process is stopped first.
- **A changed declaration** leaves the plugin off until the user turns it on again.
- **A tarball install** has no update check. The user installs a newer link.

## Trade-offs

- **Exactly what was linked.** A commit can't be moved, and a tarball is checked against its digest. The person who sent the link and the person who installs it see the same files.
- **Trust is in whoever gave the link.** Nothing reviews a linked plugin. The sheet shows what it declares, and option 07 is what makes that bind. This is the stance custom apps take today: a cloned repository's apps run when picked.
- **No git on the Mac.** A Mac running the published build may not have git, so Varnick downloads GitHub's archive of the commit. Varnick trusts GitHub to serve that commit's files.
- **Requests only on the user's press.** GitHub, or the tarball's host, sees the Mac's address and which plugin, at Install and at Check for update, and never otherwise. This keeps the line ADR 0027 drew about requests Varnick makes by itself.
- **No discovery.** Without an index, people find plugins through READMEs and messages. Option 06 is the index.
- **GitHub only for commit links.** Other hosts can use the tarball form.

## User Stories

1. As a person, I want to paste a link from a plugin's README and see what it would add and what it declares before anything runs.
2. As a person, I want a link to install the same thing for me as for the person who sent it.
3. As a person, I want to know when a newer version exists only when I ask, and to see what changed before I take it.
4. As a person, I want an update that asks for more to wait for my agreement.
5. As an author, I want to publish by pushing to my own repository, with no account or store.
6. As an author of several plugins, I want one repository with a folder per plugin.

## Implementation Decisions

- **Downloads** go through `URLSession` with no cookies, off the main thread, with a size cap (10 MB) and a time limit. For a commit link, the archive comes from GitHub's archive address for that commit. The repository's newest release and its default branch come from GitHub's public API, without a token. A rate limit is shown as GitHub's own message.
- **Unpacking** uses the system's `tar` into the staging folder. The result is refused if it holds any of:
  - an absolute path, or a `..`;
  - a link, or a device file;
  - more than 2,000 files, or more than 10 MB unpacked.

  Executable bits are cleared, and only the linked folder is kept.
- **The staging folder** is hidden, named `.installing-<uuid>`, which the readers skip, and is renamed into place with `RENAME_EXCL`, as the Catalog does (where-it-breaks, Catalog apps). A leftover staging folder is removed at the next install.
- **A name already installed** from the same source is offered as an update. From another source it is refused, naming both.
- **The source file** is a hidden file beside the manifest. It holds the repository, the folder and the commit, or the URL and the digest, plus the archive's SHA-256 as downloaded. Settings shows it, and Check for update reads it. A folder without one is a hand-copied plugin and has no update check.
- **Consent** is option 01's key: installing records the digest of the declarations the sheet showed.
- **Remove** is option 01's: the Trash, plus the consent and the secrets.
- **Privacy and security** gains the two requests (what is asked, of whom, and when) and the statement that a linked plugin is reviewed by nobody.
- **ADRs.** A new ADR records install from a pinned link. It amends ADR 0027: "only reviewed code reaches a switch" now speaks for the Catalog alone. A plugin installed from a link is the user's own choice, as a custom app they copy in is. It answers ADR 0005's "security waits for a marketplace" with an install path and no marketplace.
- **Effort:** the link parsing, download and unpacking rules, a day and a half; the sheet, the source file and the update check, a day and a half; the docs, a day. Four days.

## Testing Decisions

- `make build`.
- **A harness for the unpacker** against made-up archives: a link inside, a `..` path, an absolute path, too many files, too large, a wrong digest, a branch link refused, a folder of a repository.
- **By hand, by the user, after a restart:** install the example plugin from its repository at a commit; see the sheet; check for an update after pushing a change to a test repository; take an update that adds a host, and see the plugin stay off until agreed.

## Out of Scope

- An index to browse (option 06).
- Checking the files against the commit's own git hashes (Further Notes).
- A `varnick://` link that opens the sheet from a web page.
- Updates checked in the background.

## Further Notes

**Checking against git's own hashes.** Without git, Varnick could still rebuild the commit's tree hash from the unpacked files and compare it with the commit's tree. That would stop GitHub, or anything between it and the Mac, from serving other files under the commit. With HTTPS to GitHub, that path is GitHub itself. Recommended later, if an index makes many installs depend on one pin.

**A `varnick://` link.** A link in a README that opens the sheet would remove the paste. It is safe as long as it only opens the sheet, never installs. It needs a URL scheme registered in Varnick's Info.plist. Recommended as a follow-up.

**Open question, with a recommendation.** Which newer version Check for update offers: recommended, the newest release when the repository has one, so authors decide what is ready, and the default branch's head otherwise.
