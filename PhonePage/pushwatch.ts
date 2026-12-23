// Watching the host's Claude panes for notices worth a push (option 02 of phone-page-is-only-a-browser-tab). The rules are pushrule.ts's; this is
// what carries them out against a clock, the host's own `tabs` listing, the presence files and the subscriptions. All of it is behind `PushWorld`,
// so `bun test` runs it on a fake clock. Nothing here is logged but a device's name, a kind, a status and a time.

import { isObject, objects } from "./json";
import type { RelayResult } from "./home";
import {
  allows, decide, decideMessage, decideRoute, failureWord, isTurnWord, macView, merge, messageGapMs, payloadOf, presenceOf, seenAfterMs, settleOf, type Controller,
  type Decision, type Notice, type Presence, type PresenceReport, type PushPayload, type Route, type TurnWord, type View, type Why,
} from "./pushrule";
import type { SendOptions, SendResult } from "./pushsend";
import type { Subscription, SubscriptionStore } from "./pushstore";
import { isSessionName } from "./terminal";

/** How often the watcher looks at the turn files' dates, the saved tabs and the standing notices. */
export const tickMs = 2000;
/** The host's `tabs` is asked again this often while a pane is in background or a notice stands, and this often otherwise. */
export const busyAskMs = 15_000;
export const idleAskMs = 60_000;
/** At most this many pushes to one device in an hour; past it pushes are dropped and counted in the log. */
export const perDeviceHourLimit = 60;
const hourMs = 3_600_000;
/** The summary line is written at least this often, and at once when it changes. */
const summaryEveryMs = 60_000;

/**
 * A Stop hook's input saved no longer than this before the turn file's word was saved with it (Swift's `PaneFolder.staleWindow`); one saved
 * after the word is always its own or a later turn's.
 */
export const stopBesideMs = 5000;
/** A "waiting" just written is waited on this long for its Stop input: the hooks run together, and one has been found dated 4 s after its word. */
const stopWaitMs = 10_000;

/**
 * The dates (unix ms, on this host's disk) of a pane's turn file, message file and saved Stop input, 0 for one it lacks. A hook writes the turn
 * file when the pane's word changes, and at each prompt, so its date is when that turn began. Two writes are not a turn's: a session's start (a
 * restart too) writes it again whatever it held, saving no Stop input, and an answered permission dialog puts the word it replaced back with the
 * date it had, which can be older than the last one read (any other dialog's answer writes working anew).
 */
export interface PaneDates {
  turn: number;
  message: number;
  stop: number;
}

export interface PushWorld {
  now(): number;
  /** The host's own id: the controller of a pane that names nobody or the host. */
  ownID: string;
  /** `tabs` asked as the host itself; one ask serves this and the port proxy when both want one. `notBefore` is as `Shared.get` takes it. */
  askTabs(notBefore: number): Promise<RelayResult>;
  turnDates(panes: string[]): Map<string, PaneDates>;
  /** Whether the pane's saved Stop input is of a conversation the pane has left (`stopOfAnotherConversation`, pushserver.ts). */
  stopOfAnotherConversation(pane: string): boolean;
  /** Whether a pane folder has appeared since the last call (a pane started that the listing may not have). */
  newPaneFolder(): boolean;
  /** A string that changes when the saved tabs change; "none" where the host gives no file. */
  tabsStamp(): string;
  /** The devices the host lists, by id, and their names. */
  devices(): ReadonlyMap<string, string>;
  presence(controller: string): PresenceReport | null;
  /**
   * Keeps Claude Code's client-presence marker while the host has a push subscription (option 04): Claude Code skips its own Remote Control mobile
   * pushes while the file exists, so Varnick's routing alone decides. Called at every tick with whether there is a subscription, and idempotent.
   */
  presenceMarker(on: boolean): void;
  /** Whether the device has the pane's terminal or live view open. */
  hasPaneOpen(device: string, pane: string): boolean;
  send(subscription: Subscription, payload: PushPayload, options?: SendOptions): Promise<SendResult>;
  log(line: string): void;
}

/** A notice as the log names it: its kind, the payload's word (`done`, `permission`, `failed`). */
const noticeLabel = (notice: Notice): string => payloadOf(notice, "", "").kind;

interface PaneReading {
  turn: TurnWord;
  /**
   * The turn file's date as of this reading. Never worked out from the reply's `turnAge`: that is counted when the relay runs, which a lookup of
   * unknown length can't place, so a slow one would read as another turn.
   */
  began: number;
}

interface PaneFacts {
  tab: string;
  control: string | null;
  clients: number | null;
}

interface Standing {
  notice: Notice;
  tab: string;
  raisedAt: number;
  /** The controlling Mac listed it in a report, and has shown it to the user since (`macView`): once true, true. */
  held: boolean;
  seen: boolean;
  /** Per device: since when its pane has been open and visible without a break, and those that looked long enough to have seen the notice. */
  viewing: Map<string, number>;
  looked: Set<string>;
  /** The last decision logged for each subscription (by endpoint), so a line is written when it changes and not at every tick. */
  logged: Map<string, string>;
  /** Read again after the settle, before it is pushed (the turn file is written just before the transcript says whether background work or an error goes with a waiting). */
  confirmed: boolean;
  /** The subscriptions (by endpoint) it was pushed to, and those it was dropped for. */
  pushed: Set<string>;
  handled: Set<string>;
  /** A message held back by its minute (`messageGapMs`), said once in the log. */
  heldBack: boolean;
  /**
   * The Done a message folded in (`merge`), kept for the subscriptions that don't allow messages: they get the Done, which the fold would otherwise
   * have swallowed for them. A subscription gets the message or the Done, never both.
   */
  folded?: { notice: Notice; raisedAt: number };
}

export class PushWatcher {
  private readings = new Map<string, PaneReading>();
  private facts = new Map<string, PaneFacts>();
  private standing = new Map<string, Standing>();
  private lastPush = new Map<string, number>();
  /** Each pane's message as last read (its id, the file's date on the host's clock in ms; null for none): a pane in it has been read once. */
  private messages = new Map<string, number | null>();
  /** When a message was last pushed for a pane: a message pushes at most once a minute. */
  private lastMessagePush = new Map<string, number>();
  private sent = new Map<string, number[]>();
  private dates = new Map<string, PaneDates>();
  /** The panes whose turn the last look couldn't tell (`observe`). */
  private unread = new Set<string>();
  private stamp = "";
  private lastAsk = -Infinity;
  private asking: Promise<void> | null = null;
  private busy = false;
  private ticking = false;
  /** Sends under way. They run off the tick: a retry waits for a push service's Retry-After, up to two minutes, and the tick must not. */
  private inFlight = new Set<Promise<void>>();
  private reportedSubscriptions = -1;
  private lastSummary = "";
  private lastSummaryAt = -Infinity;
  private lastFailure = "";

  constructor(private world: PushWorld, private store: SubscriptionStore) {}

  /** What the watcher holds for a pane, for the tests. */
  noticeFor(pane: string): Notice | undefined {
    return this.standing.get(pane)?.notice;
  }

  /** Resolves when the sends under way are over, for the tests. */
  async settled(): Promise<void> {
    while (this.inFlight.size > 0) await Promise.all([...this.inFlight]);
  }

  /** Whether any standing notice still has a subscription it may yet be pushed to: one pushed to every subscription is done. */
  private anyWaiting(): boolean {
    for (const standing of this.standing.values()) {
      if (this.store.all().some((subscription) => !standing.pushed.has(subscription.endpoint) && !standing.handled.has(subscription.endpoint))) return true;
    }
    return false;
  }

  /** One look. Nothing is watched without a subscription, and what was learned goes with the last one. */
  async tick(): Promise<void> {
    if (this.ticking) return;
    this.ticking = true;
    try {
      this.store.dropUnlisted(new Set(this.world.devices().keys()));
      this.reportSubscriptions();
      this.world.presenceMarker(this.store.all().length > 0);
      if (this.store.all().length === 0) return this.reset();
      if (this.shouldAsk()) await this.refresh();
      for (const pane of [...this.standing.keys()]) await this.deliver(pane);
      this.reportTick();
    } finally {
      this.ticking = false;
    }
  }

  /** `push watching N subscriptions`, at the start and whenever the number changes: whether the watcher has anything to watch for is the first question. */
  private reportSubscriptions(): void {
    const count = this.store.all().length;
    if (count === this.reportedSubscriptions) return;
    this.reportedSubscriptions = count;
    this.world.log(`push watching ${count} subscription${count === 1 ? "" : "s"}`);
  }

  /**
   * What the watcher sees, at most once a minute unless it changes: how many Claude panes the host lists, how many are working, waiting or
   * (silent until it drains) background, and how many notices stand. Counts only, so a hand test can tell "nothing happened" from "the watcher
   * saw a turn that is still in background".
   */
  private reportTick(): void {
    const words = { working: 0, waiting: 0, background: 0 };
    for (const reading of this.readings.values()) if (reading.turn in words) words[reading.turn as keyof typeof words] += 1;
    const line = `push watch tick panes=${this.readings.size} working=${words.working} waiting=${words.waiting} background=${words.background} notices=${this.standing.size}`;
    const now = this.world.now();
    if (line === this.lastSummary && now - this.lastSummaryAt < summaryEveryMs) return;
    this.lastSummary = line;
    this.lastSummaryAt = now;
    this.world.log(line);
  }

  private reset(): void {
    this.readings.clear();
    this.messages.clear();
    this.lastMessagePush.clear();
    this.facts.clear();
    this.standing.clear();
    this.dates.clear();
    this.unread.clear();
    this.lastAsk = -Infinity;
  }

  /** When `tabs` is asked: a turn's date or the saved tabs changed, a new pane folder appeared, or the interval ran out. */
  private shouldAsk(): boolean {
    const now = this.world.now();
    if (this.lastAsk === -Infinity) return true;
    const stamp = this.world.tabsStamp();
    const dates = this.world.turnDates([...this.facts.keys()]);
    let changed = stamp !== this.stamp || this.world.newPaneFolder();
    for (const [pane, { turn, message }] of dates) {
      const held = this.dates.get(pane);
      if (held?.turn !== turn || held.message !== message) changed = true;
    }
    if (changed) return true;
    return now - this.lastAsk >= (this.busy || this.anyWaiting() ? busyAskMs : idleAskMs);
  }

  /** Asks the host's `tabs` and takes it in. A failure changes nothing: the old readings stand until an ask succeeds. */
  async refresh(): Promise<void> {
    this.asking ??= (async () => {
      try {
        // What the files say is read before the ask, never after: a turn file written while the relay runs is a change the answer may not have,
        // and the next look must see it as one. The answer must also begin after the newest of those writes, or a shared answer from before it
        // would stand for it (the ask the port proxy made a second ago).
        const before = { dates: this.world.turnDates([...this.facts.keys()]), stamp: this.world.tabsStamp() };
        this.unread.clear();
        const result = await this.world.askTabs(Math.max(0, ...[...before.dates.values()].flatMap(({ turn, message }) => [turn, message])));
        this.lastAsk = this.world.now();
        if (result.ok) {
          this.lastFailure = "";
          this.observe(objects(result.reply.tabs), before);
        } else if (result.error !== this.lastFailure) {
          // Once for each kind of failure: a host that can't be asked means no notice can be raised, which the log must say.
          this.lastFailure = result.error;
          this.world.log(`push watch can't read the host's tabs: ${result.error.replace(/[^\x20-\x7e]/g, "?").slice(0, 120)}`);
        }
      } finally {
        this.asking = null;
      }
    })();
    return this.asking;
  }

  /** `files` is what was read before the ask. */
  private observe(tabs: Record<string, unknown>[], files: { dates: Map<string, PaneDates>; stamp: string }): void {
    const now = this.world.now();
    const seen = new Set<string>();
    const facts = new Map<string, PaneFacts>();
    const dates = new Map<string, PaneDates>();
    this.busy = false;
    for (const tab of tabs) {
      if (typeof tab.tab !== "string") continue;
      // A run nobody opened whose Done is quiet (option 01 of automation-runs-crowd-the-menu): its finished turn is no notice, as the Mac's "is done"
      // switch off for that pane is. The mark goes when the run is opened, and so does the quiet. An older host never sends it.
      const quietDone = isObject(tab.run) && tab.run.quietDone === true;
      for (const pane of objects(tab.panes)) {
        if (pane.kind !== "claude" || pane.running !== true || typeof pane.id !== "string") continue;
        const id = pane.id.toLowerCase();
        seen.add(id);
        const after = this.world.turnDates([id]).get(id) ?? { turn: 0, message: 0, stop: 0 };
        // The dates from before the ask are kept, so that a write made since is one the next look sees; a pane the ask found new has none.
        const held = files.dates.get(id);
        facts.set(id, {
          tab: tab.tab.toLowerCase(),
          control: typeof pane.control === "string" && pane.control !== "" ? pane.control.toLowerCase() : null,
          clients: typeof pane.clients === "number" ? pane.clients : null,
        });
        // The message first, whatever the turn says: a Done that comes with it is folded into it (`merge`). A host before protocol 28 says none.
        this.observeMessage(id, tab.tab.toLowerCase(), isObject(pane.message) && typeof pane.message.title === "string" && typeof pane.message.id === "number"
          ? pane.message.id : null, now);
        // A word this watcher doesn't know is a newer host's: the pane stays as it was.
        if (!isTurnWord(pane.turn)) {
          dates.set(id, held ?? after);
          continue;
        }
        if (pane.turn === "background") this.busy = true;
        const before = this.readings.get(id);
        const written = before !== undefined && before.began > 0 && after.turn > before.began;
        const wasRunning = before?.turn === "working" || before?.turn === "background";
        // Background work's end writes nothing, and neither does leaving it with /clear or /resume, where the Stop input that listed it is
        // the conversation left behind: the host reads "waiting" for both.
        const left = pane.turn === "waiting" && before?.turn === "background" && this.world.stopOfAnotherConversation(id);
        // A "waiting" with no Stop input of its own ended no turn: a session's start (a restart), /clear or idle_prompt wrote it, or an Esc made it.
        const stopless = pane.turn === "waiting" && (left || after.stop < after.turn - stopBesideMs);
        // This look can't tell the pane's turn: the file was written while the lookup ran, so the answer's word may be from either side of the
        // write, or a word just written may still be waiting for its Stop input. Left out of `dates`, the pane is asked about at the next tick.
        if ((held !== undefined && held.turn !== after.turn) || (written && stopless && pane.esc !== true && now - after.turn < stopWaitMs)) {
          this.unread.add(id);
          continue;
        }
        dates.set(id, held ?? after);
        // Written by a turn since the last look, and the same word again or one that ends a turn after a word that wasn't running: a turn ran
        // between the two (a short turn, a look that came late, a dialog answered or a retry after an error), so the pane was working. Without
        // this a turn over before the next ask raises nothing.
        const between = written && !stopless && (before.turn === pane.turn || ((pane.turn === "waiting" || pane.turn === "failed") && !wasRunning));
        if (between) this.world.log(`push watch: a turn ran between two looks (${pane.turn}, ${Math.round((after.turn - before.began) / 1000)} s later)`);
        // Where a Done would have been raised but for the Stop input, once: the reading taken below is of this write.
        if (before && stopless && pane.esc !== true && (written || wasRunning)) {
          const why = left ? "the saved Stop input is another conversation's (/clear or /resume)" : "no Stop input was saved with it (a session start, /clear or idle_prompt)";
          this.world.log(`push watch: no Done (${before.turn} to waiting, turn file ${Math.round((now - after.turn) / 1000)} s old): ${why}`);
        }
        // A standing message folds a Done into itself, and an error or Needs you replaces it; otherwise the turn's decision alone.
        const decided = decide({
          old: between ? "working" : before?.turn ?? null,
          next: pane.turn,
          failure: pane.turn === "failed" && typeof pane.failure === "string" ? failureWord(pane.failure) : null,
          interrupted: pane.esc === true || stopless,
          sameTurn: before !== undefined && !written,
        });
        // A quiet Done clears what stood, as the switch-off row of the table does, so a message folds no Done for anyone.
        const turnDecision: Decision = quietDone && decided.action === "raise" && decided.notice.kind === "done" ? { action: "clear" } : decided;
        const decision = merge(turnDecision, this.standing.get(id)?.notice);
        if (turnDecision.action === "raise" && turnDecision.notice.kind === "done" && decision.action === "none") {
          // Folded into the message, for the subscriptions that allow messages; the others still get the Done (`effective`).
          const standing = this.standing.get(id)!;
          if (standing.folded === undefined) {
            standing.folded = { notice: turnDecision.notice, raisedAt: now };
            // A subscription that doesn't allow messages dropped the message at once; the Done is its notice, so it is looked at again.
            for (const subscription of this.store.all()) if (!allows(subscription.switches, standing.notice)) standing.handled.delete(subscription.endpoint);
          }
        } else if (decision.action === "raise") {
          // An error that follows its waiting in the same turn takes over the Done's wait: the settle is for the turn, not for each word.
          const standing = this.standing.get(id);
          const replaces = !between && before!.turn === "waiting" && decision.notice.kind === "failed" && standing?.notice.kind === "done" ? standing : undefined;
          this.raise(id, tab.tab.toLowerCase(), decision.notice, replaces?.raisedAt ?? now);
        } else if (decision.action === "clear") {
          const gone = this.standing.get(id);
          if (gone) this.world.log(`push notice ${noticeLabel(gone.notice)} cleared`);
          this.standing.delete(id);
        }
        this.readings.set(id, { turn: pane.turn, began: after.turn });
      }
    }
    // A pane that is gone from the listing takes what it had with it.
    for (const id of [...this.readings.keys()]) {
      if (!seen.has(id)) { this.readings.delete(id); this.standing.delete(id); this.lastPush.delete(id); this.messages.delete(id); this.lastMessagePush.delete(id); }
    }
    this.facts = facts;
    this.dates = dates;
    this.stamp = files.stamp;
  }

  private raise(pane: string, tab: string, notice: Notice, raisedAt: number): void {
    // A message that replaces a message keeps the Done folded into the first: that turn did end.
    const previous = this.standing.get(pane);
    const folded = notice.kind === "message" && previous?.notice.kind === "message" ? previous.folded : undefined;
    this.standing.set(pane, {
      notice, tab, raisedAt, held: false, seen: false, viewing: new Map(), looked: new Set(), logged: new Map(), confirmed: false,
      pushed: new Set(), handled: new Set(), heldBack: false, ...(folded ? { folded } : {}),
    });
    this.world.log(`push notice ${noticeLabel(notice)} raised`);
  }

  /**
   * A pane's message as the host's tabs say it (`id`: the message file's date on the host's clock; null for none). A message whose id isn't the last
   * one's raises Message, replacing what stands; one that is gone clears a standing Message and nothing else. The first reading of a pane is a
   * starting point, or a clear when it holds none.
   */
  private observeMessage(pane: string, tab: string, id: number | null, now: number): void {
    const decision: Decision = decideMessage({ old: this.messages.get(pane) ?? null, next: id, first: !this.messages.has(pane) });
    this.messages.set(pane, id);
    if (decision.action === "raise") {
      this.raise(pane, tab, decision.notice, now);
    } else if (decision.action === "clear") {
      const gone = this.standing.get(pane);
      if (gone?.notice.kind !== "message") return;
      this.world.log(`push notice ${noticeLabel(gone.notice)} cleared`);
      this.standing.delete(pane);
    }
  }

  /** What a subscription is owed of the standing notice: the message, or for one that doesn't allow messages the Done the message folded in. */
  private effective(standing: Standing, subscription: Subscription): { notice: Notice; raisedAt: number } {
    if (standing.notice.kind === "message" && standing.folded && !allows(subscription.switches, standing.notice)) return standing.folded;
    return { notice: standing.notice, raisedAt: standing.raisedAt };
  }

  private controllerOf(pane: PaneFacts): Controller {
    if (pane.control === null || pane.control === this.world.ownID.toLowerCase()) return { kind: "host" };
    if (this.world.devices().has(pane.control)) return { kind: "device" };
    return { kind: "mac", detached: pane.clients === null || pane.clients <= 0 };
  }

  /** Pushes one standing notice to each subscription that should have it now. */
  private async deliver(id: string): Promise<void> {
    const standing = this.standing.get(id);
    const pane = this.facts.get(id);
    if (!standing || !pane) return;
    const now = this.world.now();
    const controller = this.controllerOf(pane);
    const report = controller.kind === "device" ? null : this.world.presence(controller.kind === "host" ? this.world.ownID : pane.control!);
    const presence = presenceOf(report, now / 1000);
    // Whether the controlling Mac has shown the user the notice, which the page server can't see for itself: looked at on every tick, not only when due.
    if (controller.kind !== "device") {
      const view = macView({ report, presence, pane: id, raisedAtSeconds: standing.raisedAt / 1000, held: standing.held });
      standing.held = view.held;
      standing.seen ||= view.seen;
    }
    const due: Array<{ subscription: Subscription; notice: Notice }> = [];
    for (const subscription of this.store.all()) {
      if (standing.pushed.has(subscription.endpoint) || standing.handled.has(subscription.endpoint)) continue;
      const owed = this.effective(standing, subscription);
      const decision = decideRoute({
        controller, presence, notice: owed.notice, elapsedMs: now - owed.raisedAt, seen: standing.seen,
        view: this.viewOf(standing, subscription.device, id, now), allowed: allows(subscription.switches, owed.notice),
      });
      this.logDecision(owed.notice, standing, subscription, decision, controller, presence);
      if (decision.route === "drop") standing.handled.add(subscription.endpoint);
      else if (decision.route === "push") due.push({ subscription, notice: owed.notice });
    }
    // At most one push per pane per settle, and for a message one a minute: the newest words are pushed at the end of it, if the message still stands.
    const groups = new Map<string, { notice: Notice; subscriptions: Subscription[] }>();
    for (const { subscription, notice } of due) {
      const group = groups.get(notice.kind) ?? { notice, subscriptions: [] };
      group.subscriptions.push(subscription);
      groups.set(notice.kind, group);
    }
    for (const [kind, group] of [...groups]) {
      const message = kind === "message";
      if (now - ((message ? this.lastMessagePush : this.lastPush).get(id) ?? -Infinity) < (message ? messageGapMs : settleOf(group.notice))) {
        if (message && !standing.heldBack) {
          standing.heldBack = true;
          this.world.log("push message held back: one a minute for a pane");
        }
        groups.delete(kind);
      }
    }
    if (groups.size === 0) return;
    // The read after the settle, for every kind: a Done that background work or an error was about to replace, or a dialog answered since, isn't pushed.
    if (!standing.confirmed) {
      standing.confirmed = true;
      await this.refresh();
      // A look that couldn't tell the pane's turn confirms nothing: it is read again at the next tick.
      if (this.unread.has(id)) standing.confirmed = false;
      else if (this.standing.get(id) === standing) return this.deliver(id);
      return;
    }
    for (const [kind, group] of groups) {
      (kind === "message" ? this.lastMessagePush : this.lastPush).set(id, now);
      const payload = payloadOf(group.notice, standing.tab, id);
      // Not awaited: a retry inside a send waits for the push service, and nothing else may wait with it.
      for (const subscription of group.subscriptions) {
        const sending = this.push(standing, subscription, payload).finally(() => this.inFlight.delete(sending));
        this.inFlight.add(sending);
      }
    }
  }

  /**
   * What the device has of the pane while the notice stands: looking (open and visible) for under `seenAfterMs`, or long enough to have seen it.
   * A view that ends before it counts starts over, so a pane glanced at and left is a pane to push for.
   */
  private viewOf(standing: Standing, device: string, pane: string, now: number): View {
    if (standing.looked.has(device)) return "seen";
    if (!this.world.hasPaneOpen(device, pane)) {
      standing.viewing.delete(device);
      return "none";
    }
    const since = standing.viewing.get(device) ?? now;
    standing.viewing.set(device, since);
    if (now - since < seenAfterMs) return "viewing";
    standing.looked.add(device);
    return "seen";
  }

  /**
   * One line when a subscription's decision for a standing notice changes, so a hand test can tell why a push did or didn't come. The kind,
   * the device's name, the controller's kind and what the report said, never a pane's or tab's id, a title or the report's numbers.
   */
  private logDecision(notice: Notice, standing: Standing, subscription: Subscription, decision: { route: Route; why: Why }, controller: Controller, presence: Presence): void {
    const outcome = {
      drop: `suppressed(${decision.why})`,
      wait: `waiting(${decision.why})`,
      push: "pushing",
    }[decision.route];
    const by = controller.kind === "mac" ? (controller.detached ? "mac-detached" : "mac") : controller.kind;
    const line = `push decide ${noticeLabel(notice)} ${this.world.devices().get(subscription.device) ?? "device"} -> ${outcome} controller=${by}${controller.kind === "device" ? "" : ` presence=${presence}`}`;
    if (standing.logged.get(subscription.endpoint) === line) return;
    standing.logged.set(subscription.endpoint, line);
    this.world.log(line);
  }

  private async push(standing: Standing, subscription: Subscription, payload: PushPayload): Promise<void> {
    const name = this.world.devices().get(subscription.device) ?? "device";
    const now = this.world.now();
    const recent = (this.sent.get(subscription.device) ?? []).filter((at) => now - at < hourMs);
    if (recent.length >= perDeviceHourLimit) {
      this.sent.set(subscription.device, recent);
      standing.handled.add(subscription.endpoint);
      this.world.log(`push ${name} ${payload.kind} dropped: ${perDeviceHourLimit} an hour`);
      return;
    }
    recent.push(now);
    this.sent.set(subscription.device, recent);
    standing.pushed.add(subscription.endpoint);
    const result = await this.world.send(subscription, payload);
    this.world.log(`push ${name} ${payload.kind} ${result.outcome} ${result.status ?? "-"}`);
    if (result.outcome === "sent") this.store.record(subscription, "success", this.world.now());
    else if (result.outcome === "gone") this.store.drop(subscription);
    else this.store.record(subscription, "failure", this.world.now());
  }
}

/**
 * One terminal or live-screen socket of a device, for a pane. The pane is open on the device while the page says it is visible: Android keeps a
 * hidden app's socket for over a minute, and a pane nobody is looking at is not one a notice can have been seen on. The terminal's page sends
 * `visibility` when it hides or shows (`terminal.ts`); the live screen's socket is closed when the page hides, so it is visible while it exists.
 */
export class OpenPane {
  visible = true;

  constructor(private panes: OpenPanes, readonly device: string, readonly pane: string) {}

  setVisible(visible: boolean): void {
    this.visible = visible;
  }

  close(): void {
    this.panes.release(this);
  }
}

/** The panes each device has open and visible, from the terminal and live-screen sockets. */
export class OpenPanes {
  private entries = new Set<OpenPane>();

  /** A session name `varnick-<pane id>` as a socket opens it. */
  static paneOf(session: string): string | null {
    return isSessionName(session) ? session.slice("varnick-".length) : null;
  }

  /** Counts a socket as open, visible, until it is closed. Null for a name that isn't a pane's session. */
  open(device: string, session: string): OpenPane | null {
    const pane = OpenPanes.paneOf(session);
    if (!pane) return null;
    const entry = new OpenPane(this, device, pane);
    this.entries.add(entry);
    return entry;
  }

  release(entry: OpenPane): void {
    this.entries.delete(entry);
  }

  /** Whether the device has the pane open and visible: any of its sockets for it. */
  has(device: string, pane: string): boolean {
    const wanted = pane.toLowerCase();
    for (const entry of this.entries) if (entry.device === device && entry.pane === wanted && entry.visible) return true;
    return false;
  }
}

/** A value shared by every caller for a moment: one ask serves the port proxy and the watcher when both want it. */
export class Shared<T> {
  private at = -Infinity;
  private value: Promise<T> | null = null;

  constructor(private load: () => Promise<T>, private now: () => number, private maxAgeMs: number) {}

  /**
   * `notBefore` is the time of a change the answer must know of: a shared answer whose ask began earlier (a moment old, the port proxy's) is not
   * used, and the ask is made again.
   */
  get(notBefore = -Infinity): Promise<T> {
    if (this.value && this.now() - this.at < this.maxAgeMs && this.at >= notBefore) return this.value;
    this.at = this.now();
    const value = this.load();
    this.value = value;
    // A failure isn't kept: the next caller asks again.
    value.catch(() => { if (this.value === value) this.value = null; });
    return value;
  }
}
