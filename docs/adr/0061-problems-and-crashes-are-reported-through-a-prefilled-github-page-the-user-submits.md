# Problems and crashes are reported through a prefilled GitHub page the user submits, and Varnick sends nothing itself

Builds on [ADR 0052](0052-the-installed-app-updates-itself-with-sparkle-loaded-at-run-time-and-a-release-signs-its-zip-with-a-key-of-its-own.md), which keeps Varnick's own requests to one daily check, and on the privacy page's rule that everything else leaves only when the user turns it on.

Varnick is public and runs programs as the user, so a bug report from a stranger needs the version, the macOS version and the Mac model, and a crash needs the crash. Every way of getting them without the user's hand on it (a crash reporting service, an upload of the report to our own server, an issue opened through the GitHub API with a token) is a new thing that leaves the Mac, a new account or secret to keep, and a place where a user name or a project name could go out unseen.

## Options

1. **A crash reporting service or our own endpoint,** with an automatic or opt-in upload. Rejected: it is a server to run, a policy for what it keeps, and a consent screen, for a project with no users who asked for it.
2. **Varnick opens the issue itself** through the GitHub API. Rejected: it needs a token the user doesn't have for this repository, or one of ours shipped in a public app.
3. **Varnick opens GitHub's new-issue page in the browser with the form prefilled, and the user submits.** Chosen.

## Decision

- **The menu's Report a Problem… opens the bug form** with three fields filled: Varnick's version, macOS's version and the Mac's model. Nothing else is read or filled.
- **A crash is offered once, at the next launch, with the whole text shown first.** The newest unseen `Varnick-*.ips` in `~/Library/Logs/DiagnosticReports` (macOS writes it, not Varnick), not older than 14 days, is summarised (the exception, the crashed thread's top eight frames, the versions of the crashed run), scrubbed, and put in a question that shows the title and every field exactly as the address carries them. The page opens only on Open Issue. The date offered is stored first, so a report is never asked about twice, whatever the answer.
- **The scrub does not trust macOS's.** Macs usually write `/Users/USER` in a report, but the summary replaces every path not inside `Varnick.app`, the account's and the Mac's names, and anything not plain ASCII, and leaves out the library list and the application-specific text, which is where a file name would be. A pure function, with its cases in `make check-report`.
- **Nothing is automatic and the offer has a switch.** Settings › Offer to report a crash, and a check box in the question itself, turn it off, and then the folder is not read. The offer is on by default because all it does is ask.
- **The issue forms are in `.github/ISSUE_TEMPLATE/`,** with the field ids the address fills, a chooser that allows no blank issue, and a link to the private vulnerability report. `make check-report` reads the forms for the ids.

## What this does not do

A user who submits the issue puts what they see, and whatever they add, in a public place. A frame from a third-party library that happens to carry a private name is shown to the user in the question but not known to the scrub as private.
