---
problem: apps-cant-message-their-session
title: Scratch speaks for the user with no switch, and every other app keeps Speaks for me
summary: A text sent from a Scratch page on one of the user's own screens (the pane on the session's Mac, the user's phone or a paired Mac) arrives as the user's own words with nothing to turn on. Scratch has no row and no stored value in Settings › Apps any more. Every other custom app, a project's or the user's own, stays a request until the user turns Speaks for me on for it, and anything that did not come from the user's own screens stays a guest's note. Scratch's route also passes a text on as a guest's when the request doesn't say it is the page's own, and a Scratch page can be framed only by its own origin and the Phone page.
status: in-progress
---

## Solution

Asked for by the user on 2026-12-13: the switch for Scratch goes, and the default allows it. He had answered on a Scratch page for an evening and every answer arrived as a request, so the session asked again in the conversation each time. The switch that would have made them his words is in the Settings of the Mac that runs the session, and he was working from a paired Mac, whose Settings list no app that runs elsewhere, so he could not turn it on from where he sat.

**Scratch from Varnick's catalog speaks for the user.** A text from its page that comes in at the user's door is the user's own word, approvals included. Scratch is named for this in Varnick itself, and it counts only as Varnick's own installed copy, started from that folder. Being in the catalog is not enough for a later app: one is added only by the user's choice.

**The door is unchanged and still decides first.** The pane on the session's Mac and the port proxy (which carries the user's phone and paired Macs, and admits only the devices and Macs the host lists) are the user's door. A share link, a browser outside Varnick, a script and a text with no connection are a guest's note, for Scratch as for any app.

**Every other app is unchanged.** A request until the user turns Speaks for me on for it in Settings › Apps, then the user's word. A project's app or one of the user's own that is also named Scratch is such an app.

**Scratch's route says when a request isn't the page's own.** A browser marks a page's own request as same-origin (an older one names the page's origin instead), and a page's script can change neither. A request that says neither is passed on as a guest's. This stops another site's page in a browser; a program on one of the user's own devices can write the marks itself, and is trusted as the device is. Nothing changes for a page's author: the kit's ReplyForm and the documented post are as they were.

**A Scratch page can't be framed by another site.** A press on the page is now an approval, so only the page's own origin and the Phone page, whose tab view frames it for the phone, may show it in a frame.

**Settings › Apps.** The section's text says Scratch speaks with no switch and what that means; the list holds only the other apps, and says so when it is empty. What an earlier version stored for Scratch is dropped at launch.

**The words a session is given** say that Scratch speaks with no switch and any other app once the user marked it. A session started by an earlier version takes `user` the same way, so nothing restarts.

## Trade-offs

- The opt-in is gone for Scratch: whatever runs in a Scratch page on the user's own screen (a script the session wrote, a package the project brings, outside content shown as HTML) can speak as the user without a press, in every project, with nothing marked. The user accepted that for a marked Scratch on 2026-11-24, with its reasons; it now holds for every Scratch.
- Any program on a listed device or a paired Mac can speak as the user through the proxy, as it could for a marked app.
- There is no way to turn it off for Scratch alone. Messages between sessions is the switch over all of it.
- A secret carried by the page was considered again and not built: the earlier decision's reasons stand (anything running as the user can already write the session's queue), and the door with the browser's own mark already turns away everything a secret would.

## User Stories

1. As the user, I press a button or send a reply on a Scratch page beside my session, and the session takes it as my word, with nothing to set up.
2. As the user at a paired Mac or my phone, the same press on the same page counts the same.
3. As the user, someone I shared a Scratch page with can still write to my session only as a guest.
4. As the user, an app a repository brought still can't speak as me until I turn its switch on.

## Implementation Decisions

- The rule (who speaks by default, and that the saved folder must still be the resolved one) is pure and sits with the other app-message rules, so the check runs it over a table of cases.
- No migration: the stored row and mark of Scratch are ignored by the rule and dropped at launch.
- The route's new guard lowers a message and never refuses it, so a script's note still reaches the session as a guest's, as before.

## Testing Decisions

- The message check: Scratch from the pane and from the proxy is the user's word; Scratch from any other door, or with the route's guest flag, is a guest's note; another app is a request unmarked and the user's word marked; a project's app named Scratch is another app; a restored pane over another folder's server does not speak; a stored mark for Scratch changes nothing; and the words a session is given.
- The route's check: a post with the browser's same-origin mark, or from an older browser with the page's own origin, is passed on plainly; one that says neither, or came through Cloudflare, is passed on as a guest's. Every answer of Scratch's server keeps to frames of its own origin, and the proxy lets the Phone page in.
- By hand after a release, in a Scratch pane opened after it: a reply from the pane and from a paired Mac says it was sent as the user's words and the session takes it so; one through a share link says it was sent as a guest's note; the phone's tab view still shows the page; Settings › Apps lists no Scratch.

## Out of Scope

- A default for any other app, and a per-project choice for Scratch.
- Telling guests apart (`shared-page-cant-tell-guests-apart`).

## Further Notes

The decision is ADR 0059, which amends ADR 0049.
