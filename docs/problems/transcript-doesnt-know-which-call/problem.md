---
title: The transcript doesn't know which call it is hearing
description: Listening writes what it hears, line by line, with no idea of the user's schedule. A scheduled call shows up in the day's file only as a run of `[system]` lines among everything else, with no title, no time slot and no names of the people invited. Varnick doesn't read the user's calendars, so it can't ask "Is your 10:00 call with these people starting?" and mark the transcript, as call-recorder apps do.
impact: A Claude session asked about "the call with X" has to guess where that call starts and ends in the day's file, from the times of `[system]` lines and what was said. Back-to-back calls run together. A call moved at the last minute, or one that ran over, is easy to misread. Speaker names (`transcript-cant-tell-callers-apart`) need to know who was invited before they can name anyone.
severity: mid
evidence: The user's words on 2026-11-24 (below). That day a session found three scheduled calls in one transcript file only by the times they were booked and by reading the text. Code read on 2026-11-24 at 4ded2c6.
status: open
---

## What the user said (2026-11-24)

> i wish the transcript was calendar aware so it knows when i'm about to have a call and it is labeled/annotated with them in the transcript so it's known that it's a scheduled call with x individuals on it. Like the fireflies app, varnick automatically prompts to confirm the scheduled call is happening so it can annoate the transcription

## Today

Read in the code at 4ded2c6 unless marked.

- **No calendar access.** Varnick doesn't use EventKit or any calendar API. The only "calendar" in the code is Foundation's date arithmetic, for spoken times.
- **The transcript format.** `HH:mm:ss [source] text`, sources `mic`, `system`, `varnick`. There's no line kind for a heading, a marker or an event.
- **Listening is off at launch** and is turned on by hand (the menu item, its shortcut or `!listen`). Nothing starts it when a call begins.
- **The user's calendars** are Google calendars in several accounts. Whether they are also added to macOS Calendar on each Mac is unknown (not checked). A tool outside Varnick already reads all of them.

## Open questions

1. Where do the events come from: macOS Calendar through EventKit (asks the user once, sees whatever accounts the Mac has), or Google directly?
2. What does the prompt look like: a notice a minute before the event ("Starting: <title> with <people>?"), and what does a yes do: start Listening, write a marker line with the title and guests, and an end marker when the call stops or the event ends?
3. How are guests named in the file: their names, or their addresses as well? The file is read by Claude sessions, so this is a privacy choice.
4. With `transcripts-stay-on-one-mac`, which Mac prompts when both are awake?
