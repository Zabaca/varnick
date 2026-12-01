---
problem: transcripts-stay-on-one-mac
title: The Mac that hears pushes new lines to its paired Macs within seconds, with option 01's pull to catch up
summary: Builds on option 01 and keeps all of it: the copies, the folder per Mac, the instructions and the minute's pull. While Listening runs, the Mac that hears sends each few seconds' new lines to each paired Mac with a second new request, which the receiving Mac's running Varnick appends to its copy when the offsets line up. A push that fails or doesn't line up is dropped, and the next pull mends the copy. A call held on one Mac can then be followed from the other almost live. It costs a request that writes on the receiving Mac, and an SSH exchange per Mac every few seconds whenever Listening hears anything. No protocol bump; both Macs need the new build.
status: proposed
---

## Solution

Everything in option 01 stays: the `transcripts` request and its pull once a minute, the copies in a folder per Mac, and the instructions to sessions. The pull is still what makes a copy whole. This option adds a faster way for new lines to arrive.

**Pushing.** When Listening appends a line, the Mac that heard it schedules a push to each paired Mac. It skips a headless host, a Mac on another protocol and a Mac that removed this one. It sends at most once every 5 seconds per Mac. A push is a new request, `transcriptLines`, carrying the day, the byte offset its lines start at, and the lines written since the last push.

**Receiving.** The receiving Mac's relay passes the push to its running Varnick, as it passes `sendMessage`. Varnick appends the lines to the sender's copy only when the offset equals the copy's size. Otherwise it does nothing, and its next pull brings the copy up to date.

**Nothing is retried.** A push that fails, because the Mac is asleep, its Varnick isn't running or the offset didn't line up, is dropped. The Mac that heard keeps no record of what each Mac holds: only, in memory, how much of today's file it last pushed.

## Trade-offs

- **Seconds behind instead of a minute.** A session on the other Mac can follow a call as it happens. So can a file pane of the copy, opened from the Transcript tab's file tree.
- **A request that writes on the receiving Mac.** Every request today reads, or starts and changes sessions through the running app. This one appends to a file because another Mac asked. It is bounded: an append only, to the asker's own copy, at the copy's current size.
- **Traffic all day, not only on calls.** Listening runs for hours and writes a line whenever the mic hears speech. So, while it runs, each paired Mac gets an SSH exchange every 5 seconds or so on the shared connection, with a process started for each. That costs some CPU and battery on both Macs, and wasn't measured.
- **More to build and to check:** the sender's schedule, the receiver's write path, and two new requests instead of one.
- **The same build rule as option 01.** Both Macs need the new build, with no protocol bump. A Mac on an older build answers "Unknown request" to both requests.

## User Stories

Option 01's, and:

1. As the user, I want to follow a call held on my other Mac from this one as it happens, a few seconds behind.
2. As the user, I want a push that fails to cost nothing: the copy catches up by itself at the next pull.
3. As the user, I want no extra traffic between my Macs while Listening is off.

## Implementation Decisions

- **A new `PeerOp.transcriptLines`,** in `PeerProtocol.isMacsOnly`. `MacPeerHost.forward` passes it to the running app, with 5 s. Varnick answers it in `PeerManager.handle`, by `TranscriptCopies`. A headless host refuses it: only a Mac keeps transcripts.
- **The receiving Mac writes only into the folder for the peer id in `by`.** It never writes to a path from the request. The day must be a date, and the text must end in a line break.
- **The sender.** Listening's write queue notes that today's file grew. One pusher on the main actor sends to each Mac at most every 5 s, at most 64 KB a push, and only while Listening runs.
  - It holds one number in memory: the size of today's file at its last push. It is shared by all Macs, and set at launch and at midnight to the file's size then. Lines written before that are left to the pull.
  - A Mac whose push failed falls behind. Its next push doesn't line up and is ignored. The minute's pull mends its copy, and later pushes line up again.
- **Logs:** a push's failure is logged as option 01 logs a pull's, once per Mac until its kind changes. No text is logged.
- **No new saved state.**
- **Docs:** as option 01, adding to `where-it-breaks.md` › Peers that this request writes, and the bounds above.

## Testing Decisions

As option 01, and:
- **Package check:** the receiver appends only at the copy's size, only into the asker's folder, and only date-named days.
- **By hand, both Macs on the new build:**
  - A line said on B is in A's copy within about 10 s.
  - Varnick on A quit while B listens: B's log shows one failure line, not one every 5 s. A catches up at its first pull after starting.
  - Listening off on B: no pushes, as `ps` shows no new ssh from B's Varnick.

## Out of Scope

As option 01, apart from following a call live, which is this option.

## Further Notes

- **Recommended against unless live following matters.** The use the user gave is after the call, which option 01 covers a minute behind, with one read-only request.
- **Considered: a nudge with no lines,** which makes the receiving Mac pull at once. It needs nothing written because another Mac asked, but it makes two exchanges where a push makes one, at the same rate.
- **Considered: the relay appending to the copy itself,** without the running app. Its write could race the app's pull on the same file, so the push goes through the app, which runs one sync at a time.
