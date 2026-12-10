---
problem: only-releases-add-to-the-launcher
title: A public index of reviewed plugins, which authors add to by pull request and Varnick browses when the user opens it, installing from the authors' own repositories at the pinned commit
summary: Later, on top of option 05. A public repository holds one small file per plugin: its repository, folder, commit, the declarations as reviewed, and who reviewed it. Authors open a pull request to add an entry or move its commit. Maintainers read the plugin's code at that commit under acceptance rules like the Catalog's, and merge. Settings › Plugins gains Browse, which fetches the index from GitHub only when the user opens it. It lists each entry with its declarations and installs through option 05's path, from the author's repository at the index's commit, with the same sheet. An installed plugin's row shows when the index has a newer reviewed commit, the next time Browse is opened. This revisits ADR 0027's rejection of fetching at run time. Two of that rejection's reasons don't hold for plugins: the request is made only on Browse, never each time a section shows, and a plugin by definition doesn't wait for a release. The third, an empty list offline, still holds and is accepted. The cost is review work for the maintainers, a second repository with its own checks, and an index that names what people install. Rough effort is three days in Varnick, plus the index repository and its checks.
status: proposed
---

## Solution

A **plugin index** is a public repository of its own under the project's GitHub organisation. It holds one file per plugin:
- the plugin's name and description;
- its repository, folder and full commit;
- the declarations as reviewed: commands, hosts and secrets;
- who reviewed it, and when.

**Authors** add an entry, or move its commit to a newer one, by pull request. A check runs `make check-plugin` against the commit, and compares the declarations in the entry with the plugin's manifest at that commit. **Maintainers** then read the plugin's code at that commit, under written acceptance rules like the Catalog's (CONTRIBUTING, Contributing an app), and merge. The plugin's code stays in its author's repository; the index only points at a commit of it.

**In Varnick,** Settings › Plugins gains **Browse**:
- **Fetched only when opened.** Browse downloads the index from GitHub when the user opens it, and never otherwise.
- **The list** shows each entry with its declarations and its reviewer, and installs through option 05's path, from the author's repository at the entry's commit, with option 05's sheet.
- **Newer reviewed commits.** An installed plugin whose entry has moved to a newer commit shows "Reviewed update" on its row, the next time Browse is opened.
- **Option 05 still works** for any link, reviewed or not. The sheet says which.

## Trade-offs

- **People can find plugins,** and what Browse lists has been read by someone other than its author.
- **Review is work.** Each entry and each new commit is a code review for the maintainers, as a Catalog app is. A queue of pull requests slows authors, though less than a release would.
- **Reviewed is not sandboxed.** A reviewed plugin still runs as the user with Varnick's grants until option 07. The review is the boundary, as it is for the Catalog.
- **A request leaves the Mac when Browse opens.** GitHub sees the Mac's address and that it runs Varnick. Unlike ADR 0027's rejected option, it isn't each time Settings shows.
- **Offline, Browse is empty.** Installed plugins run as before.
- **The index is a target.** A merged bad entry reaches everyone who browses. Pinning the commit means a merge names exactly the files that install, so an author's later push can't change what the index installs.

## Why this revisits ADR 0027

ADR 0027 rejected fetching the catalog at run time for three reasons. For plugins:

- **"A request of its own each time the section shows."** This option fetches only when the user opens Browse, so it no longer holds.
- **"Code merged to main would run as the user before any release carried it."** It no longer holds either. The user's ask is a plugin without a release, and the index holds no code, only a pinned commit that a reviewer read.
- **"The section would be empty offline."** This still holds, and it is accepted: Browse is for finding plugins, which needs the network anyway.

Its option 02 added that checking what was fetched needs a signed index or digests pinned somewhere trusted. Here each entry pins a commit, so what installs is fixed by the reviewed entry, and the index itself is fetched over HTTPS from GitHub. Signing the index is left for later (Further Notes).

The Catalog stays as ADR 0027 says: reviewed custom apps shipped in each release.

## User Stories

1. As a person, I want to browse plugins others have written, with what each declares, from Settings.
2. As a person, I want to see which plugins someone other than their author has read.
3. As a person, I want to hear about a reviewed update to a plugin I have, the next time I browse.
4. As an author, I want to list my plugin by opening a pull request, keeping the code in my own repository.
5. As a maintainer, I want a check that catches a broken entry, or declarations that differ from the manifest, before I read the code.

## Implementation Decisions

- **The index** is one JSON file per entry in the index repository, plus a generated file listing them all, which Varnick fetches as one request from GitHub's raw content at the default branch.
- **Its check,** run on every pull request, needs `make check-plugin` from this repository at a pinned commit. It refuses an entry whose commit isn't in the plugin's repository, or whose declarations differ from the manifest at that commit.
- **Acceptance rules** are written in the index repository, adapted from CONTRIBUTING's rules for an app: what a plugin may fetch and send, no telemetry, nothing fetched and run at run time, no macOS permission used, a licence that allows it.
- **Browse** is a list in Settings › Plugins, read off the main thread, with nothing cached on disk: each opening fetches again.
- **ADRs.** A new ADR records the index. It amends ADR 0027: run-time fetching is allowed for plugins, on Browse only, for the reasons above, and the Catalog is unchanged.
- **Effort** in Varnick: Browse, the reviewed marks and the update line, two days; the docs, a day. Three days. The index repository, its check and its rules are maintainer work beside that.

## Testing Decisions

- `make build`, and a harness for the index reader against made-up index files: a malformed entry skipped, an entry naming a protocol Varnick doesn't speak marked so.
- By hand, after a restart: Browse lists a test index, installs from it, shows a reviewed update, and is empty offline.

## Out of Scope

- An index that takes entries without review. Recommended only after option 07, when the sandbox, not a reviewer, is what holds.
- A signed index (Further Notes).
- Ratings, counts of installs, and accounts.

## Further Notes

**Signing the index.** An Ed25519 signature over the generated file, made with a key kept outside both repositories and checked against a public key shipped in Varnick, would stop a compromised GitHub path from serving a different index. Recommended once the index has many entries. Until then, a pinned commit per entry and HTTPS hold the same line that ADR 0027's release does for the Catalog, minus the notarization.

**Open question, with a recommendation.** Who may merge: recommended, the repository's maintainers only, with the reviewer named in the entry, until option 07 ships.
