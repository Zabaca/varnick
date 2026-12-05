// Voice mode's rules that need no DOM or audio (option 05 of phone-page-is-only-a-browser-tab), tested by `bun test` (voice.test.ts). The mechanism (segments
// and a request that ends at "over") is in docs/agents/where-it-breaks.md, Voice mode on the phone.

/** What the page sends: 16 kHz, 16-bit mono (`VoiceAudio.uploadRate`). */
export const uploadRate = 16000;
/** A chunk is a second of audio; the host takes up to 1.5 s (`VoiceAudio.maxChunkBytes`). */
export const chunkSamples = 16000;
/** The longest request the host takes: 30 s (`VoiceAudio.maxUtteranceBytes`), counting the pre-roll and the closing chunk. */
export const maxUtteranceMs = 30000;

// ---------------------------------------------------------------------------------------------------------------
// The exchange's scroll

/** Within this many pixels of the end counts as at the end: a fractional scrollTop (a zoomed or high-density screen) never reaches the exact sum. */
const bottomSlackPx = 4;

/** Whether a scroll box (`scrollHeight`, `scrollTop`, `clientHeight`) shows its end, so the log keeps its newest line in view when the controls below it change height. */
export const atBottom = ({ scrollHeight, scrollTop, clientHeight }) => scrollHeight - scrollTop - clientHeight <= bottomSlackPx;

/**
 * Whether the log follows its newest line after a scroll event. At the end it does, whoever scrolled (one scroll can return to the end from far up and land
 * where our own last scroll left it); a scroll that left the end is the phone's, unless it is ours, which is the log shrinking under controls that grew.
 */
export const pinAfterScroll = (pinned, atEnd, atOwnTop) => (atEnd ? true : atOwnTop ? pinned : false);

// ---------------------------------------------------------------------------------------------------------------
// Car mode

/** Where the page keeps the Car mode switch (localStorage, per origin): "1" for on, anything else off. */
export const carModeKey = "voice.carMode";

/** Car mode is kept as the phone set it, and is off until the phone turns it on. */
export const parseCarMode = (stored) => stored === "1";

/** What the microphone is asked for; why Car mode drops echo cancellation is in docs/agents/where-it-breaks.md, Voice mode on the phone. */
export const micConstraints = (carMode) => ({ audio: { echoCancellation: !carMode, noiseSuppression: true, autoGainControl: true } });

const stopStream = (stream) => stream.getTracks().forEach((track) => track.stop());

/**
 * Opens the microphone as `state.carMode` asks. The switch can move while the request is out: a stream opened for the old setting is stopped and the
 * microphone asked for again, and a view that closed meanwhile has the new stream stopped (answers null), so none is left open. `open(constraints)` is getUserMedia.
 */
export async function openMic(open, state) {
  for (;;) {
    const asked = state.carMode;
    const stream = await open(micConstraints(asked));
    if (state.closed) {
      stopStream(stream);
      return null;
    }
    if (state.carMode === asked) return { stream, car: asked };
    stopStream(stream);
  }
}

/** One run of `task` at a time: a call while it runs gets the run's own promise, so a second caller never starts a second microphone. */
export function singleFlight(task) {
  let flight = null;
  return () => {
    flight ??= task().finally(() => { flight = null; });
    return flight;
  };
}

// ---------------------------------------------------------------------------------------------------------------
// Where a segment ends

/** Named, so a hand test can tune them. A segment ends after this much quiet once it has begun. It is not the end of the request: that is "over". */
export const silenceMs = 900;
/** Speech must last this long, in all, to be a segment and not a click or a cough. */
export const minSpeechMs = 300;
/** While a request is being collected, a segment may be as short as this: "over" said alone is about this long, and 300 ms would drop it as a blip. */
export const shortSpeechMs = 200;
/** Audio kept from before speech was heard, so the first word isn't clipped. */
export const preRollMs = 300;
/** A segment ends here even in speech, so that with its pre-roll and its last chunk (10 ms) it is under what the host takes; the next begins at once. */
export const requestCapMs = maxUtteranceMs - preRollMs - 100;
/** Sound that stays above the threshold this long without a quiet frame is not speech (a television, a fan that stepped up): the floor rises over it. */
export const noiseRunMs = 10000;
/** Speech is a level above the noise floor times this, and never below the lowest. */
export const floorTimes = 3;
export const lowestThreshold = 0.015;
/** How fast the noise floor follows the level while no one speaks (0 to 1 per frame). */
const floorFollows = 0.05;
/** The first frames only measure the room: the floor starts as the quietest of them, so a steady sound (the keep-alive tone, a fan) is never speech. */
export const calibrationFrames = 5;

/**
 * Decides, a frame at a time, where a segment begins and ends. `feed(rms, ms)` takes a frame's level and length and answers:
 *   "idle"    nothing heard
 *   "pending" a sound that may be speech, not yet long enough
 *   "begin"   it was long enough: the segment has begun (the page starts sending)
 *   "speech"  the segment goes on
 *   "end"     the segment ended after `silenceMs` of quiet, or at `requestCapMs`
 *   "drop"    the sound ended before it was long enough: nothing was sent
 *   "abort"   the sound never let up for `noiseRunMs`, so it was the room and not a person: whatever was sent is abandoned
 * The threshold follows the room: three times the level of the quiet, and never below `lowestThreshold`, so the keep-alive tone a speaker lets the
 * microphone hear doesn't begin a request. The first `calibrationFrames` only measure it, and an "abort" raises it to the sound's lowest level, so a room
 * that got louder is learned in one go.
 */
export class Endpointer {
  constructor() {
    this.floor = 0;
    this.measuring = calibrationFrames;
    this.quietest = Infinity;
    /** How long speech must last to be a segment: the page lowers it to `shortSpeechMs` while a request is being collected. */
    this.minSpeech = minSpeechMs;
    this.reset();
  }

  reset() {
    this.state = "idle";
    this.speechMs = 0;
    this.quietMs = 0;
    this.totalMs = 0;
    this.runMs = 0;
    this.runMin = Infinity;
  }

  get threshold() {
    return Math.max(lowestThreshold, this.floor * floorTimes);
  }

  feed(rms, ms) {
    if (this.measuring > 0) {
      this.quietest = Math.min(this.quietest, rms);
      if (--this.measuring === 0) this.floor = this.quietest;
      return "idle";
    }
    const loud = rms >= this.threshold;
    if (this.state === "idle") {
      if (!loud) {
        this.floor += (rms - this.floor) * floorFollows;
        return "idle";
      }
      this.state = "pending";
      this.speechMs = ms;
      this.quietMs = 0;
      this.totalMs = ms;
      this.runMs = ms;
      this.runMin = rms;
      return this.confirm();
    }
    this.totalMs += ms;
    if (loud) {
      this.speechMs += ms;
      this.quietMs = 0;
      this.runMs += ms;
      this.runMin = Math.min(this.runMin, rms);
    } else {
      this.quietMs += ms;
      this.runMs = 0;
      this.runMin = Infinity;
    }
    if (this.runMs >= noiseRunMs) {
      this.floor = Math.max(this.floor, this.runMin);
      this.reset();
      return "abort";
    }
    if (this.state === "pending") {
      if (this.quietMs >= silenceMs) {
        this.reset();
        return "drop";
      }
      return this.confirm();
    }
    if (this.quietMs >= silenceMs || this.totalMs >= requestCapMs) {
      this.reset();
      return "end";
    }
    return "speech";
  }

  confirm() {
    if (this.speechMs < this.minSpeech) return "pending";
    this.state = "speaking";
    return "begin";
  }
}

// ---------------------------------------------------------------------------------------------------------------
// Chunks

/** The audio cut into pieces of at most `size` samples. */
export function cut(samples, size = chunkSamples) {
  const pieces = [];
  for (let start = 0; start < samples.length; start += size) pieces.push(samples.subarray(start, Math.min(start + size, samples.length)));
  return pieces;
}

/** 16-bit samples as base64 of their little-endian bytes. */
export function toBase64(samples) {
  const bytes = new Uint8Array(samples.length * 2);
  for (let i = 0; i < samples.length; i++) {
    bytes[2 * i] = samples[i] & 0xff;
    bytes[2 * i + 1] = (samples[i] >> 8) & 0xff;
  }
  let text = "";
  for (let i = 0; i < bytes.length; i += 0x2000) text += String.fromCharCode(...bytes.subarray(i, i + 0x2000));
  return btoa(text);
}

/** Base64 into bytes. */
export function fromBase64(text) {
  const raw = atob(text);
  const bytes = new Uint8Array(raw.length);
  for (let i = 0; i < raw.length; i++) bytes[i] = raw.charCodeAt(i);
  return bytes;
}

// ---------------------------------------------------------------------------------------------------------------
// A microphone that reads live and delivers nothing

/** A live track that gives exact zeros this long is muted or silenced by the system: a quiet room still gives about 1e-5 (the spike, 2026-10-16). */
export const deadMicMs = 5000;

/** Feed it each block's level while the page is capturing; it says when the microphone has been digitally silent long enough to give up on. */
export class DeadMic {
  constructor() {
    this.zeroMs = 0;
  }

  feed(rms, ms) {
    this.zeroMs = rms === 0 ? this.zeroMs + ms : 0;
    return this.zeroMs >= deadMicMs;
  }

  reset() {
    this.zeroMs = 0;
  }
}

// ---------------------------------------------------------------------------------------------------------------
// One segment on its way to the host

/** Runs tasks one after another, each when the one before has settled, and gives each task's own result. A task that fails is its own failure only. */
export function serial() {
  let tail = Promise.resolve();
  return (task) => {
    const run = tail.then(task);
    tail = run.catch(() => {});
    return run;
  };
}

/**
 * A segment being sent: blocks are added as they are heard, a chunk goes to the host as soon as a second of it has gathered (after `begin`), and
 * `finish` sends the rest and a last chunk. `post(body)` sends one chunk and answers `{ok, error?}`; the chunks go one after another, in order. `line`
 * (a `serial`) is shared by every segment of the page: a chunk takes its place in it when it is sent, so the host gets the segments in the order they were
 * said, each whole. The first chunk the host refuses (or that fails) marks the segment `failed` with the reason, calls `onFail` once, and stops everything
 * after it, so a segment never waits for an answer that a refused one will not give.
 */
export class Utterance {
  constructor(id, post, preRoll = [], onFail = () => {}, line = serial()) {
    this.id = id;
    this.post = post;
    this.onFail = onFail;
    this.line = line;
    this.blocks = [];
    this.count = 0;
    this.seq = 0;
    this.begun = false;
    this.failed = null;
    this.chain = Promise.resolve();
    for (const block of preRoll) this.add(block);
  }

  add(block) {
    this.blocks.push(block);
    this.count += block.length;
    if (this.begun) this.pump();
  }

  /** The segment is long enough to be one: what has gathered starts going. */
  begin() {
    this.begun = true;
    this.pump();
  }

  /** Whether the host is to be asked what became of it: the segment is one and nothing in it failed. */
  get followable() {
    return this.begun && this.failed === null;
  }

  pump() {
    while (this.count >= chunkSamples) this.send(this.take(chunkSamples), false);
  }

  /** The first `count` samples of the queue (all of them for Infinity), as one array. */
  take(count) {
    const parts = [];
    let need = count;
    while (this.blocks.length > 0 && need > 0) {
      const block = this.blocks[0];
      if (block.length <= need) {
        parts.push(block);
        this.blocks.shift();
        need -= block.length;
      } else {
        parts.push(block.subarray(0, need));
        this.blocks[0] = block.subarray(need);
        need = 0;
      }
    }
    const out = new Int16Array(parts.reduce((total, part) => total + part.length, 0));
    let at = 0;
    for (const part of parts) {
      out.set(part, at);
      at += part.length;
    }
    this.count -= out.length;
    return out;
  }

  send(samples, last) {
    const seq = this.seq++;
    // Queued now, in the page's one line of chunks, so a later segment's can never overtake this one's.
    this.chain = this.line(async () => {
      if (this.failed !== null) return;
      const result = await this.post({ id: this.id, seq, last, audio: toBase64(samples) });
      if (result.ok || this.failed !== null) return;
      this.failed = result.error ?? "The host didn't take that.";
      this.onFail(this.failed);
    });
  }

  /** Sends the rest and a last chunk (the host wants audio in it: 10 ms of quiet). Resolves once every chunk is sent: null, or the reason one failed. */
  finish() {
    for (const piece of cut(this.take(Infinity))) this.send(piece, false);
    this.send(new Int16Array(160), true);
    return this.chain.then(() => this.failed);
  }
}

// ---------------------------------------------------------------------------------------------------------------
// The segments being followed

/** Failed polls of one segment in a row before the page says it lost the host. */
export const pollFailures = 6;
/** How often the page asks without a wait, and the least it waits after a failed ask, so six failures in a row still take about six seconds. */
export const pollMs = 1000;

/**
 * How long to wait before the next round of asks (option 01 of voice-mode-answers-come-late-after-a-silent-wait). `replies` are the round's page-server
 * replies (`{ok, waited?}` or `{ok: false}`), `elapsedMs` how long the round took. After a failure, a full `pollMs`, whatever the round took, so a host that
 * is gone is given up on after about as long as before. After a round that asked to wait and was answered as one that waited, none: the host held the ask
 * until there was news, so the next goes at once. Otherwise (a host that ignored the ask, or no ask to wait) the next begins `pollMs` after the last did.
 */
export function askAgainIn({ asked, replies, elapsedMs }) {
  if (replies.some((reply) => !reply.ok)) return pollMs;
  if (asked && replies.length > 0 && replies.every((reply) => reply.waited === true)) return 0;
  return Math.max(0, pollMs - elapsedMs);
}

/**
 * The segments the host has been sent whole and the page is still waiting to hear of, oldest first. The page polls them all each round, newest first, and
 * hands `settle` the replies. Newest first because the host puts segments on the request in the order they were sent: a newer segment's events then mean the
 * older ones' are already there, so they are read after it and never before. `settle` answers what happened, in segment order, which is the order the view
 * must take it in; a segment is dropped from the list once it is done (the host's `done`) or lost (its polls failed `pollFailures` times).
 */
export class Segments {
  constructor() {
    this.list = [];
  }

  get size() {
    return this.list.length;
  }

  add(id) {
    this.list.push({ id, after: 0, failures: 0 });
  }

  /** Whether the ask is held on the Mac: one segment is followed and it is the one whose request the Mac took (`asking`, the view's). */
  waits(asking) {
    return asking !== null && this.list.length === 1 && this.list[0].id === asking;
  }

  /** The ids to poll, newest first. */
  order() {
    return this.list.map((segment) => segment.id).reverse();
  }

  /** How many events of this segment the page has. */
  after(id) {
    return this.list.find((segment) => segment.id === id)?.after ?? 0;
  }

  /**
   * `replies` maps a polled id to the page server's reply (`{ok, events, next, done}`, or `{ok: false, error}`). Answers `[{id, events, done, lost}]`
   * in segment order, for the segments that have something to tell; `lost` is the error of a segment given up on.
   */
  settle(replies) {
    const news = [];
    for (const segment of [...this.list]) {
      const reply = replies.get(segment.id);
      if (!reply) continue;
      if (!reply.ok) {
        if (++segment.failures < pollFailures) continue;
        this.list = this.list.filter((other) => other !== segment);
        news.push({ id: segment.id, events: [], done: true, lost: reply.error ?? "The host didn't answer." });
        continue;
      }
      segment.failures = 0;
      segment.after = reply.next;
      const done = reply.done === true;
      if (done) this.list = this.list.filter((other) => other !== segment);
      if (reply.events.length > 0 || done) news.push({ id: segment.id, events: reply.events, done, lost: null });
    }
    return news;
  }
}

// ---------------------------------------------------------------------------------------------------------------
// The chime that says Claude is still working

/** Named, so a hand test can tune them. The first chime comes this long after the page learns the Mac took the request, then one every `chimeEveryMs`. */
export const chimeFirstMs = 15000;
export const chimeEveryMs = 15000;
/** At most this many: the three at 15, 30 and 45 s leave the 60 s deadline without a fourth. */
export const chimeMost = 3;
/** Two short rising sine notes, each with a soft start and end; the peak is about ten times the keep-alive tone's and well under the reply's voice. */
export const chimeNotes = [{ hz: 660, ms: 150 }, { hz: 880, ms: 150 }];
export const chimeGain = 0.2;
export const chimeRampMs = 30;

/**
 * Whether to chime now and when to look again. `takenAt` is when the page learned the Mac took the request, `played` how many chimes have sounded, and `over`
 * that an answer, a question for the user, a failure, the deadline, a lost host, End or the view closing has come. The rule is "no answer yet" and not "the
 * request is open", so a reply that keeps the request open after its answer (option 02) never chimes. `wait` is milliseconds to the next look (after this chime if
 * there is one), null for none. The chimes are on a grid (15, 30, 45 s): a look that is late sounds one chime, for the latest time on the grid that has come, and
 * the times it missed are skipped, so two never sound together. `played` is how many have sounded or been skipped after this look; the page keeps it.
 */
export function chimePlan({ takenAt, now, played, over }) {
  if (over || played >= chimeMost) return { chime: false, wait: null, played };
  const due = takenAt + chimeFirstMs + played * chimeEveryMs;
  if (now < due) return { chime: false, wait: due - now, played };
  // The latest time on the grid that has come, which is this one unless the look is late; the next is on the same grid, so a late look pushes none later.
  const latest = Math.floor((now - takenAt - chimeFirstMs) / chimeEveryMs);
  const after = Math.min(chimeMost, latest + 1);
  return { chime: true, wait: after < chimeMost ? takenAt + chimeFirstMs + after * chimeEveryMs - now : null, played: after };
}

/** The events of the asking segment that mean the answer, a question, a failure or the deadline has come: the chime stops there. */
export const chimeStops = (events) => events.some((event) => ["needsYou", "answered", "noAnswer", "failed", "deadline"].includes(event.kind));

// ---------------------------------------------------------------------------------------------------------------
// The reply's voice in pieces, on the audio context's clock (seconds)

/** The mic is ignored this long after a reply ends, for the room's echo of it. */
export const echoTailMs = 500;

/** How far ahead of the clock a first or late piece is set to start: a start already due takes effect at the next render block, a few ms late, and the next
 * piece, set at the computed end, would overlap it at the join. */
export const pieceLeadS = 0.05;

/**
 * Where a piece of `duration` seconds starts and ends. `now` is the clock, `endsAt` where the piece before ended (0 before the first). It starts exactly there so
 * the pieces play as one, or `pieceLeadS` from now if that time has passed or is nearer (a late piece: the gap is silence over the keep-alive tone).
 */
export function scheduleReplyPiece({ now, endsAt, duration }) {
  const start = Math.max(now + pieceLeadS, endsAt);
  return { start, endsAt: start + duration };
}

/** How long, in milliseconds, the reply has still to play when its last piece ends at `endsAt`. */
export const replyLeftMs = ({ now, endsAt }) => Math.max(0, Math.round((endsAt - now) * 1000));

/** How long until the microphone is let go: when the last piece has ended and `echoTailMs` more. */
export const micFreeInMs = ({ now, endsAt }) => replyLeftMs({ now, endsAt }) + echoTailMs;

/** What the page says once that a reply's voice couldn't play (a piece that couldn't be decoded, or a context that couldn't run). `said` is `{value}`, kept per reply. */
export function couldntPlayNote(said) {
  if (said.value) return null;
  said.value = true;
  return "The reply's voice couldn't play. Its words are above.";
}

/** What the page says when the last piece says the voice stopped short: `cut` at the longest a reply carries, `stopped` by a failure. Null for a voice that ended. */
export function cutShortNote(failure) {
  if (failure === "cut") return "The rest of the reply's voice is in its words above.";
  if (failure === "stopped") return "The rest of the reply's voice didn't come. Its words are above.";
  return null;
}

// ---------------------------------------------------------------------------------------------------------------
// What the host's events make of the view

/** What the state line says, by state. */
export const stateLine = {
  idle: "Tap Start, then end each request with “over”",
  listening: "Listening",
  hearing: "Listening…",
  sending: "Sent",
  collecting: "Say “over” when you're done",
  working: "Working…",
  lookingUp: "Searching the web…",
  speaking: "Speaking",
  needsYou: "Claude needs your OK",
  slow: "That's taking a while. Check the Mac.",
  error: "Something went wrong",
};

export function newView() {
  return { state: "idle", exchange: [], pending: null, asking: null, session: null, play: null, pieces: [], done: false };
}

/** The state of a page that is waiting for the user to say something: listening, or collecting a request if one has been begun. */
export function settled(view) {
  return view.pending ? "collecting" : "listening";
}

/** The states in which the page only waits for the user to speak, which a segment's news may change; the rest (working, speaking, ...) are the ask's. */
const waiting = new Set(["listening", "sending", "collecting"]);

/**
 * The view after the host's events for one segment (`voiceStatus`; `id` is the segment's, `undefined` where only one is followed), in order. The
 * exchange is what is shown: the user's request as the Mac made it of the segments up to "over", and Varnick's answer as text. `pending` is the request
 * so far, still being built; each `collected` replaces it. `asking` is the segment whose request the voice session has: `heard` sets it, and its answer
 * (or any end) clears it. `play` is the answer's audio (base64 WAV) to play, once; the page clears it when it starts. `pieces` are the pieces of the answer's
 * voice that came and have not been played (option 02 of voice-mode-answers-come-late-after-a-silent-wait), each `{audio, last, failure}`: an answer that says
 * its voice follows (`inPieces`) shows its words and goes to speaking with the request still open, and the last piece ends it. `done` says the ask is over; a
 * state that follows (speaking, then listening) is the page's. Never kept past the view.
 */
export function applyEvents(view, events, id) {
  let next = { ...view, exchange: [...view.exchange] };
  const mine = () => next.asking === null || next.asking === (id ?? next.asking);
  const ends = (state) => {
    if (!mine()) return;
    next.asking = null;
    next.state = state;
    next.done = true;
  };
  for (const event of events) {
    switch (event.kind) {
      case "collected":
        next.pending = event.text ? event.text : null;
        // An "over" the host kept for later because it was on another request.
        if (event.failure === "busy") next.exchange.push({ who: "note", text: event.spoken ?? "The Mac is still on the last request." });
        if (waiting.has(next.state)) next.state = settled(next);
        break;
      case "heard":
        next.exchange.push({ who: "you", text: event.text ?? "" });
        next.pending = null;
        next.asking = id ?? "";
        next.session = null;
        next.done = false;
        break;
      // Taking the request and going to the web are state text only; the voice session says nothing then.
      case "taken":
        next.state = "working";
        break;
      case "lookingUp":
        next.state = "lookingUp";
        break;
      case "needsYou":
        next.session = event.session ?? null;
        ends("needsYou");
        break;
      case "answered":
        next.exchange.push({ who: "varnick", text: event.text ?? event.spoken ?? "" });
        if (event.inPieces === true) {
          // The voice follows as pieces, and the last of them ends the request.
          next.play = null;
          if (mine()) next.state = "speaking";
          break;
        }
        next.play = event.audio ?? null;
        ends(event.audio ? "speaking" : settled(next));
        break;
      case "piece":
        if (!mine()) break;
        next.pieces = [...next.pieces, { audio: event.audio ?? null, last: event.last === true, failure: event.failure ?? null }];
        if (event.last === true) ends("speaking");
        break;
      case "noAnswer":
        next.exchange.push({ who: "varnick", text: "I couldn't answer that." });
        ends(settled(next));
        break;
      case "failed":
        next.exchange.push({ who: "note", text: event.text ?? "That didn't work." });
        // A segment that failed (its audio could not be made into words) while another's request is being answered leaves that one's state alone.
        if (next.asking === null) {
          if (waiting.has(next.state)) next.state = settled(next);
        } else {
          ends(settled(next));
        }
        break;
      case "deadline":
        ends("slow");
        break;
    }
  }
  return next;
}

/** The quiet line above the Voice session's earlier exchanges, and what the view says when they couldn't be read. */
export const earlierHeading = "Earlier in this Voice session";
export const earlierFailed = "Voice mode couldn't read the earlier exchanges.";

/**
 * The Voice session's earlier exchanges (`/api/voice/exchanges`) as lines for the log, in the order they were asked: the request, then Varnick's answer when
 * the session wrote one. `omitted` is how many older ones the Mac left out. A reply that isn't a good one is no lines. Held in the view only; never kept.
 */
export function earlierView(reply) {
  if (!reply || reply.ok !== true || !Array.isArray(reply.exchanges)) return { lines: [], omitted: 0 };
  const lines = [];
  for (const row of reply.exchanges) {
    if (!row || typeof row.request !== "string" || row.request === "") continue;
    lines.push({ who: "you", text: row.request });
    if (typeof row.answer === "string" && row.answer !== "") lines.push({ who: "varnick", text: row.answer });
  }
  const omitted = Number.isInteger(reply.omitted) && reply.omitted > 0 ? reply.omitted : 0;
  return { lines, omitted: lines.length === 0 ? 0 : omitted };
}

/** The line that says how many earlier exchanges aren't shown. */
export const omittedLine = (count) => (count === 1 ? "1 earlier exchange isn't shown." : `${count} earlier exchanges aren't shown.`);

/** A pause the page can tell of: no frame from the microphone for this long means it was frozen or throttled. */
export const pauseMs = 5000;

/** What the page says when it comes back from a pause, or null for a gap that isn't one. */
export function pauseNote(gapMs) {
  if (gapMs < pauseMs) return null;
  const seconds = Math.round(gapMs / 1000);
  return `The page was paused for ${seconds >= 120 ? `${Math.round(seconds / 60)} minutes` : `${seconds} seconds`}. Voice mode reconnected.`;
}

/** The request's moment, zone and units, for the voice hint (the host takes its own for a missing one). */
export function hint(now = new Date(), locale = navigator.language, zone = Intl.DateTimeFormat().resolvedOptions().timeZone) {
  const us = /^en-(US|LR|MM)$/i.test(locale ?? "");
  return { moment: Math.floor(now.getTime() / 1000), zone, units: us ? "us" : "metric" };
}
