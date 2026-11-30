# A session is also searched by a summary of each block of six exchanges, and shows when it is near the best session

Amended 2026-11-30 by [ADR 0051](0051-varnick-writes-a-title-for-a-session-that-has-no-name-of-its-own.md): the same switch, writer and sync also write a title for a session that has no name of its own, from one block's cleaned text, up to 6 a sync before the summaries; no more leaves the Mac than the summaries send.

Amends [ADR 0018](0018-a-session-is-searched-by-meaning-one-exchange-at-a-time.md): its "floor for sessions matched by meaning alone", which it left as a separate decision, is replaced, and a session gets a second kind of vector beside its exchanges'. Builds on [ADR 0012](0012-text-generation-runs-in-varnick-with-mlx.md), [ADR 0014](0014-a-roles-model-can-run-on-a-server-on-the-tailnet.md) and [ADR 0029](0029-text-generation-can-run-as-the-users-own-claude-code-through-varnicks-bundled-bun.md) (who writes text).

## What was measured (2026-11-25)

"Joshua Tree lodging prices" (19 exchanges, a Thanksgiving family trip: Airbnb and hotel prices, an itinerary, a park pass) is the right answer to "thanksgiving vacation", "vacation" and "family trip planning". Its best cosine was 0.39, 0.40 and 0.55 for those, 0.49 for "hotel booking near national park" and 0.45 for "planning thanks giving vacation", while unrelated sessions scored 0.31 to 0.41 on the same queries. It was first or second in the cosine list each time and was dropped for the vague ones by the fixed floor of 0.48. Two causes:

- **Indexing.** An exchange's text (ADR 0018) is the title, the folder, one prompt and the first 1,000 characters of Claude's last reply, which for such a session is mostly tables, prices and addresses. What the session is about, "a family trip to the desert at Thanksgiving", is in no embedded text.
- **Threshold.** The cosine scale moves with the query (0.55 for one query, 0.45 for another, for the same session), so no fixed number separates right from wrong.

## What changes

- **Block summaries.** A session's exchanges (`SessionExchanges.groups`) are cut into consecutive blocks of 6. Each block with enough text gets a summary: one or two sentences naming what it is about, written by Text generation (`TextGeneration.generateNow`, so by Settings › Models: Claude Code, a server, or this Mac's Gemma) from the block's prompts and Claude's replies with fenced code, markdown tables, web addresses, numbers of five characters or more and markdown marks removed, cut to 500 characters a prompt, 400 a reply and 3,500 in all. The summary is embedded, with the session's title and folder's name as an exchange's text has them, under its own key, `session:<id>~<block>` (a key rule apart from the exchange key's, in Swift and in SQL, so no key is both), by the same embedder, and `FavoritesStore` loads it with the session's other vectors: a session is still scored by its best one. There is no variant that embeds the prompts alone.
- **When a block is written.** A block is immutable once the next block has started. A block is written when it is closed (a later one exists), when it is full, or when its session's transcript has not changed for 5 minutes; the open last block is written again only when its text changes and then only on one of those, so nothing is written on every prompt. A block whose text is too short to say anything is left.
- **Kept by block text.** `session_summaries` (key, hash, summary) keeps each summary with the hash of the cleaned text it was written from, so an unchanged block is never written again; a reworded block writes again, only that block. The title is a hint in the prompt and not part of the hash, so a renamed session re-embeds its summaries (the embedded text holds the title) and writes none again. A block that no longer exists loses its row and its vector. Until a block's new summary is written its old one is still searched.
- **In the background sync, a few at a time.** After the exchanges are embedded, a sync writes at most `HistorySync.summariesPerSync` (12) summaries, the most recently used sessions first, one at a time (MLX runs one evaluation per process), each kept as soon as it is written, then embeds them. This Mac's sessions and the paired Macs' alike (`sessionEntries` lists both), each Mac writing its own, as with exchanges. Only the writer Settings chose writes: when Claude Code, the server or the model on this Mac can't answer now, the sync's summaries end silently and the next sync asks again, and the fall back to this Mac's model, which background work would load unasked, is not taken before a call. A session with no summary yet is searched exactly as before. Settings › Search › Session summaries turns it off.
- **Reporting.** A summary's position in the store is its block's first exchange, so `bestExchanges` and `find` name a real exchange when a summary wins, and the summary vector is never read as one of its own.
- **The cutoff is relative.** A session matched by meaning alone shows when its best similarity is within `sessionSimilarityMargin` (0.10) of the best session's for the query and at least `sessionSimilarityMinimum` (0.38). Keyword matches always show, as before. The best is of the sessions not open in a pane on this Mac: those go first whatever they score and are often what the words were typed about, and counted, one that matches its own talk of the query would hide every other. Pages are unchanged.

## Measured after (2026-11-25)

On a copy of the database (351 sessions of this Mac's and its paired Macs' have 655 summaries, the most recently used first; a session without one is as before; Claude Code wrote them, 1.3 to 1.9 s each). `Varnick --search`, which has no open panes, so no session is left out of the best one. The session written "Joshua Tree lodging prices" below is the right one; "Claude session search" is the session these tests were run in, whose own text holds several of the queries.

| Query | Joshua Tree lodging prices, cosine before / after | Sessions shown before | Sessions shown after |
|---|---|---|---|
| thanksgiving vacation | 0.391 / 0.504 | none | Joshua Tree lodging, Claude session search |
| vacation | 0.396 / 0.448 | none | Joshua Tree lodging, Joshua Tree trip, Claude session search |
| planning trip | 0.552 / 0.552 | Claude session search, Joshua Tree lodging, Fredrin cost analysis | the same three |
| planning thanks | outside the top 5 / the top 8 | Claude session search | the same |
| planning thanks giving vacation | 0.448 / 0.494 | Claude session search | Claude session search, a Thanksgiving cooking session, Joshua Tree lodging |
| joshua tree | 0.534 / 0.534 | Joshua Tree trip, Joshua Tree lodging, a lovio login session | the same three |
| family trip planning | 0.552 / 0.552 | Joshua Tree lodging | Joshua Tree lodging, Joshua Tree trip, a lovio login session |

The summaries lifted the right session where the exchanges missed it (0.39 to 0.50, 0.40 to 0.45, 0.45 to 0.49), and the relative cutoff shows it for the vague queries; where an exchange already won ("planning trip", "joshua tree") nothing moved. What got worse is noise on queries with no good answer: with nothing close, the best session's neighbours within 0.10 and above 0.38 show, up to three, where the fixed 0.48 showed none. "dentist appointment" went from none to one (0.42, a trust-test session), "client website seo" from one to three (0.44 to 0.47); "stripe invoice", "korean recipe", "postgres branching" and "how do I name things" showed what they did. Two things stay open: for "planning thanks" in the panel an open session that matches its own words is left out of the best (above), so its neighbours would show beside it, which the command line can't show; and the margin of 0.10 cuts "Joshua Tree trip" (0.384) from "thanksgiving vacation", where 0.15 would keep it and keep more noise. The numbers don't call for a change from 0.10 and 0.38 (seven queries are too few to tune on), so those stand; the cutoff is printed by `--search` to tune them with more.

## Consequences

- **What leaves the Mac changes with the writer.** With Claude Code the prompts and replies of a session's blocks, cleaned, go to Anthropic through the user's own `claude`, on the plan, in the background and not only on a spoken request; with a server they go to it. This is the first time Text generation reads sessions without a request. A Settings switch (on) and `docs/privacy-and-security.md` say so. With this Mac's model nothing leaves.
- **A first backlog of about one call per six exchanges of every session**, drained 12 a sync, most recently used first; each call took 1.3 s on Claude Code (Haiku). It counts toward the plan's limits.
- **Hashes pin the cleaning.** A change to `SessionSummaries.clean`, the block size or the cut lengths changes every hash and writes every summary again.
- **A summary is a model's words.** It can be wrong or generic; it adds a vector and removes none, so the exchanges still find what they found.
- **A cutoff relative to the best session** shows weak matches when every session is weak: the minimum is the only guard then. A query that matches nothing well lists the nearest few, up to `sessionsShown`.

## Considered Options

- **One summary of the whole session** (`sessions-not-searchable` option 02, 03): it needs the whole conversation read again whenever it grows, and a long session's summary is about everything. Blocks of 6 stay fixed once closed, so each is written once.
- **A summary folded into the exchanges' text:** an exchange's vector would then be about two things.
- **Prompts-only text for a session with no summary:** left out; a session without summaries behaves as before.
- **A higher or lower fixed floor:** none works across queries (above).
- **The best session counting an open one:** hid right sessions behind an open one that held the query's own words, in the test above.
