import { WalkPathCopy, type WorldEventKind } from "../core/index";
import { Session } from "./session";

export const VERSION = "v0.1.0";
const intro = "A companion bound to your movement.\nListen more than look.\nYou can stop anytime.";
const location = "Calm, non-coercive. Deny anything and Demo Mode still works.\n\nLocation\nDuring a real walk only — distance, pace, and path progress. Not for ads.\nSpectacles will ask before using location.";
const safety = [
  "Stay aware of traffic, terrain, weather, and other people.",
  "Use a safe volume — leave room to hear the world.",
  "Pause or end anytime. Stopping is never a failure.",
  "Hunt pressure is controlled fiction — not real danger.",
  "Do not use while driving or operating machinery."
].join("\n");
const phrases: Record<WorldEventKind, string> = {
  companionDrawsNear: "Lira draws near.", companionMovesAhead: "Lira has moved ahead.",
  companionObserves: "Lira is watching the path.", distantPresence: "Something is keeping pace.",
  pursuitBegins: "The path has changed.", pursuitIntensifies: "The pressure is close.",
  pursuitFades: "The pressure is fading.", familiarPlaceStirs: "The path feels familiar.",
  quietInterval: "The path has gone quiet.", bondMoment: "Lira shares the moment."
};
export const formatTime = (t: number) => Math.floor(t / 60) + ":" + String(Math.floor(t % 60)).padStart(2, "0");

function phrase(s: Session) {
  if (s.event) return phrases[s.event];
  const pursuit = s.walk.pursuitState;
  if (pursuit !== "inactive") return { noticed: phrases.pursuitBegins, approaching: phrases.distantPresence,
    close: phrases.pursuitIntensifies, fading: phrases.pursuitFades }[pursuit];
  if (!s.path.snapshot.acceptedSampleCount) return "Lira is listening.";
  return { strained: "The path feels strained.", offPath: "The path has slipped.",
    recovered: "The path is finding you again.", onPath: (s.walk.worldState?.energy ?? 0) >= .15
      ? "Lira matches your pace." : "Lira walks with you.", establishing: {
        idle: "Lira stays close.", follow: "Lira stays close.", lead: phrases.companionMovesAhead,
        celebrate: phrases.bondMoment, observe: phrases.companionObserves,
        drawNear: phrases.companionDrawsNear, rest: "Lira rests beside you."
      }[s.runtime.state] }[s.path.snapshot.relation];
}
function status(s: Session) {
  if (s.lowBattery) return "Battery low. Your walk will end soon.";
  if (s.interrupted) return "Walk paused while the Lens was away.";
  if (s.weak) return "GPS weak";
  if (!s.placement.visible) return "Looking for the ground";
  if (s.elapsed >= 900 && s.elapsed < 904) return "Fifteen minutes with Lira. End whenever you're ready.";
  if (s.elapsed >= 1200 && s.elapsed < 1204) return "Twenty minutes. Lira is happy to head home.";
  if (s.placement.replants && s.elapsed - s.placement.spawned < 4) return "Looking for Lira again";
  return { establishing: "Path establishing", onPath: "Path held steady", strained: "Path feels strained",
    offPath: "Path slipped", recovered: "Path found again" }[s.path.snapshot.relation];
}

export type PanelName = "Intro" | "Permissions" | "Safety" | "Hud" | "Error" | "Summary" | "Recovery" | "Memories" | "Debug";
export interface Panel {
  name: PanelName; title: string; body: string; footer: string; buttons: [string, () => void][];
}
export class Panels {
  private lastStart = "";
  private lastPhrase = "";
  private changedAt = 0;
  private headline() {
    const s = this.session;
    const next = phrase(s);
    if (s.started !== this.lastStart || s.elapsed < this.changedAt ||
        (this.lastPhrase !== next && s.elapsed - this.changedAt >= 4)) {
      this.lastStart = s.started;
      this.lastPhrase = next;
      this.changedAt = s.elapsed;
    }
    return this.lastPhrase;
  }
  private page = 0;
  private debug = false;
  private memories = false;
  private memory = 0;
  private logPage = 0;
  private taps: number[] = [];
  private demoFirst = false;
  constructor(private session: Session) {}
  versionPinch(now: number) {
    if (this.session.state !== "home" || this.memories || this.debug) return;
    this.taps = this.taps.filter(t => now - t < 3);
    this.taps.push(now);
    if (this.taps.length === 5) { this.debug = true; this.taps = []; }
  }
  current(): Panel {
    const s = this.session, p = s.journal.profile;
    const profile = "Lira · Bond " + p.bondLevel + "     " + VERSION;
    const demo: [string, () => void] = ["Demo Walk", () => s.begin(true)];
    const back: [string, () => void] = ["Back", () => {
      this.debug = this.memories = false; s.error = "";
    }];
    const panel = (name: PanelName, title: string, body: string, footer: string, ...buttons: Panel["buttons"]): Panel =>
      ({ name, title, body, footer, buttons });
    if (s.state === "onboarding") {
      if (this.page === 0) return panel("Intro", "Waykin", intro, profile, ["Continue", () => this.page++]);
      if (this.page === 1) return panel("Permissions", "What we ask for", location, "",
        ["Continue", () => this.page++], ["Not now — use Demo Mode", () => { this.demoFirst = true; this.page++; }]);
      return panel("Safety", "Safety", safety, "", ["I understand", () => { this.page = 0; s.onboard(true); }]);
    }
    if (s.state === "recoveryOffer") return panel("Recovery", "Walk interrupted", "Your last walk ended unexpectedly.",
      "Choose what to keep.", ["Show summary", () => s.recover(true)], ["Discard", () => s.recover(false)]);
    if (s.state === "summary") {
      const { checkpoint: c, reason, saved, error } = s.result!;
      const preview = c.mode === "demo";
      const note = preview ? "Demo Walk — not saved to your walks count." : error || (!saved
        ? "No movement recorded. Nothing saved." : "");
      const end = { demoComplete: "", userStop: "", timeLimit: "Lira walked you home.",
        locationLost: "Location became unavailable. The walk was stopped safely.",
        power: "Lira stopped to save power." + (saved ? " Your walk is saved." : ""),
        interrupted: "Your last walk ended unexpectedly." }[reason];
      const close = c.pursuit === "fading" ? "The presence faded." : c.pursuit === "inactive" && c.eventKinds.length
        ? "The path remembers." : "Lira stayed with you.";
      const story = c.distanceMeters > 0 ? c.story : "We can take a few steps whenever you’re ready.";
      return panel("Summary", "Session Summary",
        [close, story, WalkPathCopy.pathLine(c.pathRelation, c.distanceMeters), end, note].filter(Boolean).join("\n"),
        "Time " + formatTime(c.elapsed ?? c.movementSeconds) + "    Distance " + Math.floor(c.distanceMeters) +
          " m\nMoments " + c.eventKinds.length + "    " + (saved ? "Bond +1" : "Bond held"), ["Done", () => s.done()]);
    }
    if (s.waiting) return panel("Error", "Searching GPS", "Finding a starting point for your walk.", "",
      ["Cancel", () => s.cancel()], ["Demo Walk", () => { s.cancel(); s.begin(true); }]);
    if (s.active || s.paused) return panel("Hud", this.headline(), status(s),
      (s.isDemo ? "Demo · " : "") + formatTime(s.elapsed) + " · " + Math.floor(s.distance) + " m" + (s.paused ? " · Paused" : ""),
      s.paused ? ["Resume", () => s.resume()] : ["Pause", () => s.pause()], ["End", () => s.stop()]);
    if (s.error) return panel("Error", "Location", s.error, "", ["Try again", () => s.begin(false)], demo, back);
    if (this.debug) {
      const size = Math.max(1, Math.ceil(s.recent.length / 5));
      const log = s.recent.slice(this.logPage * 5, this.logPage * 5 + 5).join("\n");
      return panel("Debug", "Walk diagnostics", [
        "Seed 42    " + Math.round(s.fps) + " FPS    " + s.lastDisposition,
        "Accepted " + s.stats.accepted + " · Rejected " + s.stats.rejected,
        "Replants " + s.placement.replants + " · Slowdowns " + s.power.count, log
      ].join("\n"), VERSION + "   " + (this.logPage + 1) + " of " + size,
      ["Next page", () => this.logPage = (this.logPage + 1) % size], ["Back", () => { this.logPage = 0; this.debug = false; }]);
    }
    if (this.memories) {
      const entries = p.memories.filter(m => m.mode === "walk" && m.distanceMeters > 0);
      const item = entries[this.memory];
      const rows: Panel["buttons"] = [];
      if (entries.length > 1) rows.push(["Next memory", () => this.memory = (this.memory + 1) % entries.length]);
      rows.push(["Reduce Motion " + (p.reduceMotion ? "on" : "off"), () => s.journal.save({ reduceMotion: !p.reduceMotion })],
        ["Replay safety & onboarding", () => { this.memories = false; this.demoFirst = false; s.onboard(false); }], back);
      return panel("Memories", "Memories", item?.text || "Walk with Lira to write your first memory.",
        item ? (this.memory + 1) + " of " + entries.length : profile, ...rows);
    }
    const memory = p.memories.find(m => m.mode === "walk" && m.distanceMeters > 0);
    const start: [string, () => void] = ["Begin Walk", () => s.begin(false)];
    return panel("Intro", "Waykin", s.journal.error || (memory ? "Last walk together\n" + memory.text : intro), profile,
      this.demoFirst ? demo : start, this.demoFirst ? start : demo,
      ["Memories", () => { this.memories = true; this.memory = 0; }]);
  }
}
