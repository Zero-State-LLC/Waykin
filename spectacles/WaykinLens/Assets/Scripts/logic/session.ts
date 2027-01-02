import {
  AudioExperienceLayer, CompanionPresentationMatrix, CompanionRuntime, CompanionWalkExperience,
  SeededRandomNumberGenerator, parseU64, toDecimal,
  DemoSessionController, MovementEngine, MovementIntegrityProcessor, PathAudioCoupling,
  PathProgressEngine, WalkPathCopy, makeExperienceContext, type ARBehaviorString, type AudioCue,
  type LocationSample, type MovementSampleDiagnostic, type WorldEventKind
} from "../core/index";
import { BatteryGuard, type BatteryReading } from "./batteryGuard";
import { Journal, type Store, type Checkpoint, type End } from "./storage";
import { Mixer, PowerGuard, Placement, Pose, type Sound } from "./feedback";

type State = "onboarding" | "home" | "requestingLocation" | "acquiringFix" | "walkActive" |
  "walkPaused" | "demoActive" | "demoPaused" | "ending" | "summary" | "recoveryOffer";
export type Fix = Omit<LocationSample, "reportedSpeedMetersPerSecond">;
export interface Ports {
  store: Store;
  battery?(): BatteryReading | undefined;
  now(): number; // Unix seconds, for location age and recovery only
  locate(ok: (fix: Fix) => void, fail: (denied: boolean) => void): void;
  release(): void;
  play(sound: Sound, done: () => void): void;
  control(action: "pause" | "resume" | "stop"): void;
  log(line: string): void;
}
const iso = (sec: number) => new Date(sec * 1000).toISOString();
const increment = (table: Record<string, number>, key: string) => table[key] = (table[key] ?? 0) + 1;
function counters() {
  return { dispositions: {} as Record<string, number>, accuracy: {} as Record<string, number>,
    events: {} as Record<string, number>, cues: {} as Record<string, number>,
    timeline: [] as [number, string][], accepted: 0, rejected: 0 };
}
export interface Result {
  checkpoint: Checkpoint; reason: End; saved: boolean; error: string;
}
/** SharedWalk.memory in the app owns this projection. The journal never requires a route. */
export function remembered(events: WorldEventKind[]) {
  if (events.includes("pursuitFades")) return "As the presence faded, Lira moved ahead.";
  if (events.includes("bondMoment")) return "For a moment, you and Lira fell into the same rhythm.";
  for (const event of events.slice().reverse()) {
    switch (event) {
      case "companionDrawsNear": return "Lira drew close and matched your stride.";
      case "companionMovesAhead": return "Lira took a few steps ahead of you.";
      case "companionObserves": return "Lira paused to listen as you walked.";
      case "distantPresence":
      case "pursuitBegins":
      case "pursuitIntensifies": return "Lira noticed a distant presence on your walk.";
      case "familiarPlaceStirs": return "For a moment, the path felt familiar to Lira.";
    }
  }
  return "It was a quiet walk. Lira stayed beside you.";
}

export class Session {
  state: State;
  journal: Journal;
  error = "";
  result?: Result;
  elapsed = 0;
  pausedSeconds = 0;
  moving = false;
  distance = 0;
  started = "";
  event?: WorldEventKind;
  runtime = new CompanionRuntime();
  pose = new Pose();
  placement = new Placement();
  power = new PowerGuard();
  private battery = new BatteryGuard();
  get lowBattery() { return this.battery.warning(this.clock); }
  batteryChanged(reading?: BatteryReading) {
    if (reading && (this.active || this.paused) && this.battery.update(reading, this.clock)) this.finish("power");
  }
  path = new PathProgressEngine();
  stats = counters();
  interrupted = false;
  fps = 0;
  lastDisposition = "Waiting";
  recent: string[] = [];
  discoveryAt = -1;
  private earliestFix = 0;
  private clock = 0;
  private nextTick = 0;
  private nextSave = 0;
  private requestAt = 0;
  private nextPoll = 0;
  private lastPosition = 0;
  private lastGood = 0;
  private lastStamp = -Infinity;
  private errors = 0;
  private pending = false;
  private generation = 0;
  private movement!: MovementEngine;
  private demo?: DemoSessionController;
  private probe = new MovementIntegrityProcessor();
  private experience = new CompanionWalkExperience();
  private context = makeExperienceContext({ timeOfDay: "midday", activity: "walk" });
  private story = this.experience.start(this.context);
  private mixer: Mixer;
  private lastPose: ARBehaviorString | null = null;
  private lastAR: number | null = null;
  private lastPath: number | null = null;
  private lastStart = 0;

  constructor(private ports: Ports) {
    this.mixer = new Mixer(ports.play);
    this.journal = new Journal(ports.store);
    const cp = this.journal.recovery;
    this.state = cp ? "recoveryOffer" : this.journal.profile.onboardingDone ? "home" : "onboarding";
    this.lastStart = Date.parse(this.journal.profile.lastStartedAt ?? "") / 1000 || 0;
    if (cp && ports.now() - Date.parse(cp.writtenAt) / 1000 > 86400) this.recover(true, true);
  }
  get active() { return this.state === "walkActive" || this.state === "demoActive"; }
  get paused() { return this.state === "walkPaused" || this.state === "demoPaused"; }
  get waiting() { return this.state === "requestingLocation" || this.state === "acquiringFix"; }
  get weak() { return this.state === "walkActive" && (this.errors >= 3 || this.clock - this.lastGood >= 15); }
  get isDemo() { return !!this.demo; }
  get walk() { return this.story.runtimeState!.value; }

  onboard(done: boolean) {
    if (this.state !== (done ? "onboarding" : "home")) return;
    this.journal.save({ onboardingDone: done });
    this.state = done ? "home" : "onboarding";
  }
  begin(demo: boolean) {
    if (this.state !== "home") return;
    this.runtime = new CompanionRuntime();
    this.pose = new Pose();
    this.placement = new Placement();
    this.power = new PowerGuard();
    this.battery = new BatteryGuard();
    this.stats = counters();
    this.path.reset(demo);
    this.lastAR = this.lastPath = this.lastPose = null;
    this.error = "";
    this.result = this.event = undefined;
    this.elapsed = this.pausedSeconds = this.distance = this.errors = 0;
    this.interrupted = this.moving = false;
    this.nextSave = 30;
    this.lastStamp = -Infinity;
    this.probe = new MovementIntegrityProcessor();
    const now = this.ports.now;
    const id = () => this.started;
    this.movement = new MovementEngine(now, id);
    this.demo = demo ? new DemoSessionController(this.movement, { now, newID: id }) : undefined;
    const hour = new Date(now() * 1000).getHours();
    this.context = makeExperienceContext({ activity: "walk", bondLevel: this.journal.profile.bondLevel,
      timeOfDay: demo ? "midday" : hour < 5 || hour >= 21 ? "night" : hour < 7 ? "dawn" :
        hour < 11 ? "morning" : hour < 17 ? "midday" : hour < 19 ? "goldenHour" : "twilight" });
    this.story = this.experience.start(this.context);
    this.discoveryAt = -1;
    this.recent = [];
    this.lastDisposition = "Waiting";
    this.ports.log("WAYKIN_SEED 42");
    if (this.demo) {
      this.started = iso(now());
      const probe = new SeededRandomNumberGenerator(parseU64("42"));
      this.ports.log("WAYKIN_RNG " + [0, 1, 2, 3].map(() => toDecimal(probe.next())).join(" "));
      this.demo.start("calmDayWalk");
      this.state = "demoActive";
      this.nextTick = 5;
      this.batteryChanged(this.ports.battery?.());
    } else {
      this.state = "requestingLocation";
      this.earliestFix = now();
      this.requestAt = this.nextPoll = this.clock;
      this.poll();
    }
  }

  private invalidate() {
    this.generation++;
    this.pending = false;
    this.ports.release();
  }
  cancel(message = "") {
    if (!this.waiting) return;
    this.invalidate();
    this.error = message;
    this.state = "home";
  }
  private poll() {
    if (this.pending || this.clock + 1e-8 < this.nextPoll) return;
    const token = ++this.generation;
    this.pending = true;
    this.nextPoll = this.clock + 1;
    const consume = () => {
      if (token !== this.generation || !this.pending) return false;
      this.pending = false;
      return true;
    };
    this.ports.locate(fix => {
      if (!consume()) return;
      if (this.waiting) this.state = "acquiringFix";
      // Callback generation and sample time are independent. The provider may return a cached fix.
      if (fix.timestamp < this.earliestFix || fix.timestamp === this.lastStamp) return;
      this.lastStamp = fix.timestamp;
      this.lastPosition = this.clock;
      this.errors = 0;
      this.sample({ ...fix, reportedSpeedMetersPerSecond: NaN });
    }, denied => {
      if (!consume()) return;
      this.errors++;
      if (denied && this.waiting) this.cancel("Location access is required for a real walk. Demo Walk is still available.");
    });
  }
  private record(label: string) {
    this.recent.unshift(Math.floor(this.elapsed) + "s  " + label);
    if (this.recent.length > 20) this.recent.pop();
  }
  private count(d: MovementSampleDiagnostic) {
    this.lastDisposition = d.disposition;
    this.record(d.disposition);
    increment(this.stats.dispositions, d.disposition);
    increment(this.stats.accuracy, d.accuracyBucket);
    if (d.disposition === "accepted" || d.disposition === "awaitingFreshAnchor") {
      this.lastGood = this.clock; this.stats.accepted++;
    } else this.stats.rejected++;
  }
  private sample(fix: LocationSample) {
    const now = this.ports.now();
    if (this.waiting) {
      const preview = this.probe.process(fix, now);
      if (preview.diagnostic.disposition !== "awaitingFreshAnchor") return this.count(preview.diagnostic);
      this.lastStart = Math.max(this.lastStart + .002, now);
      this.started = iso(this.lastStart);
      this.movement.startSession("walk", "companion_walk");
      this.movement.resumeSession();
      this.state = "walkActive";
      this.batteryChanged(this.ports.battery?.());
      if (!this.active) return;
      this.cue(AudioExperienceLayer.momentCue("spawn"));
      this.persist();
    }
    const { diagnostic, snapshot } = this.movement.ingestRealLocationSample(fix, now);
    this.count(diagnostic);
    if (diagnostic.disposition === "awaitingFreshAnchor") return;
    const previous = this.path.snapshot;
    this.event = undefined;
    let cue: AudioCue | undefined;
    if (snapshot) {
      this.path.recordAccepted(snapshot);
      this.moving = snapshot.isMoving;
      this.distance += snapshot.distanceDelta;
      const update = this.experience.update(this.story, snapshot, this.context);
      this.story = update.state;
      for (const command of update.companionCommands) this.runtime.applyCommand(command);
      const event = update.narrativeEvents.length ? this.walk.lastEvent : null;
      this.event = event?.kind;
      this.runtime.applyEvent(event);
      cue = update.semanticAudioCues[0];
    } else this.path.recordRejected();
    this.present(previous.relation, cue);
  }
  private advanceDemo() {
    const demo = this.demo!;
    if (demo.tickIndex >= 7) { this.finish("demoComplete"); return; }
    const previous = this.path.snapshot;
    demo.advanceOneTick();
    this.story.runtimeState!.value = demo.companionWalkState!;
    this.event = demo.currentEvent?.kind;
    this.runtime = demo.companionRuntime;
    this.distance = this.movement.currentSession!.distanceMeters;
    this.moving = true;
    this.path.recordAccepted({ isMoving: true, distanceDelta: this.distance - previous.metersAlongPath });
    this.present(previous.relation, demo.currentAudioCue ?? undefined);
    this.nextTick += 5;
  }
  private cue(cue: AudioCue) {
    if (this.mixer.cue(cue)) increment(this.stats.cues, cue.kind);
  }
  private present(previous: Checkpoint["pathRelation"], cue?: AudioCue) {
    const p = this.path.snapshot;
    if (this.event) {
      this.record(this.event);
      if (["distantPresence", "familiarPlaceStirs", "companionObserves"].includes(this.event)) {
        this.discoveryAt = this.elapsed;
      }
      increment(this.stats.events, this.event);
      if (this.stats.timeline.length < 200) this.stats.timeline.push([Math.floor(this.elapsed), this.event]);
    }
    const pose = CompanionPresentationMatrix.arBehaviorString({ state: this.runtime.state, event: this.event,
      pursuitState: this.walk.pursuitState, pathRelation: p.relation, pathIntegrityPressure: p.integrityPressure });
    this.pose.set(pose, this.elapsed);
    if (!cue) {
      cue = AudioExperienceLayer.cueForARPresentationTransition(this.lastPose, pose, this.elapsed, this.lastAR) ?? undefined;
      if (cue) this.lastAR = this.elapsed;
    }
    this.lastPose = pose;
    if (!cue) {
      cue = PathAudioCoupling.cue(previous, p.relation, this.walk.pursuitState, this.elapsed, this.lastPath) ?? undefined;
      if (cue) this.lastPath = this.elapsed;
    }
    if (cue) this.cue(cue);
  }
  frame(dt: number) {
    if (!Number.isFinite(dt) || dt <= 0) return;
    this.clock += dt;
    if (dt < 1) this.fps = this.fps ? .92 * this.fps + .08 / dt : 1 / dt;
    if (this.waiting) {
      if (this.clock - this.requestAt + 1e-8 >= 30) this.cancel("No GPS fix yet. Try outside, or start Demo Walk.");
      else this.poll();
      return;
    }
    if (this.paused) { this.pausedSeconds += dt; return; }
    if (!this.active) return;
    if (dt > 5) { this.pausedSeconds += dt; this.pause(true); return; }
    this.elapsed += dt;
    if (this.elapsed + 1e-8 >= 1800) return this.finish("timeLimit");
    if (this.power.step(this.elapsed, dt)) return this.finish("power");
    if (this.demo) {
      if (this.elapsed + 1e-8 >= this.nextTick) this.advanceDemo();
    } else {
      if (this.clock - this.lastPosition >= 120) return this.finish("locationLost");
      this.poll();
      if (this.elapsed + 1e-8 >= this.nextSave) { this.persist(); this.nextSave += 30; }
    }
  }
  pause(away = false) {
    if (!this.active) return;
    this.interrupted = away;
    if (this.demo) this.demo.pause();
    else { this.invalidate(); this.movement.pauseSession(); }
    this.state = this.demo ? "demoPaused" : "walkPaused";
    this.mixer.paused = true;
    this.ports.control("pause");
    this.persist();
  }
  resume() {
    if (!this.paused) return;
    this.interrupted = false;
    this.power.resetWindow();
    if (this.demo) { this.demo.resume(); this.nextTick = this.elapsed + 5; }
    else {
      this.movement.resumeSession();
      this.errors = 0;
      this.earliestFix = this.ports.now();
      this.lastPosition = this.lastGood = this.nextPoll = this.clock;
    }
    this.state = this.demo ? "demoActive" : "walkActive";
    this.mixer.paused = false;
    this.ports.control("resume");
    this.persist();
    this.batteryChanged(this.ports.battery?.());
  }
  private snapshot(): Checkpoint {
    const path = this.path.snapshot;
    const memory = this.experience.finish(this.story, { distanceMeters: this.distance }).memoryText;
    const text = this.demo ? WalkPathCopy.appendingMemorySuffix(memory, path.relation)
      : remembered(this.walk.eventHistory.map(x => x.kind));
    return { schemaVersion: 1, mode: this.demo ? "demo" : "walk", startedAt: this.started,
      writtenAt: iso(this.ports.now()), pausedSeconds: this.pausedSeconds, elapsed: this.elapsed,
      distanceMeters: this.distance, accumulatedBondProgress: this.walk.accumulatedBondProgress,
      movementSeconds: this.walk.movementSeconds, eventKinds: this.walk.eventHistory.map(x => x.kind),
      pathRelation: path.relation, pursuit: this.walk.pursuitState,
      story: text.length <= 280 ? text : text.slice(0, 279) + "…" };
  }
  private persist() {
    if (!this.demo) this.journal.checkpoint(this.snapshot());
  }
  stop() { if (this.active || this.paused) this.finish("userStop"); }
  private finish(reason: End) {
    this.state = "ending";
    if (this.demo) this.demo.end();
    else { this.invalidate(); this.movement.endSession(); }
    this.ports.control("stop");
    this.mixer = new Mixer(this.ports.play);
    this.publish(this.snapshot(), reason);
  }
  recover(accept: boolean, silent = false) {
    const cp = this.journal.recovery;
    if (this.state !== "recoveryOffer" || !cp) return;
    if (accept) this.publish(cp, "interrupted", silent);
    else { this.journal.clearCheckpoint(); this.state = "home"; }
  }
  private publish(cp: Checkpoint, reason: End, silent = false) {
    const before = this.journal.profile.bondLevel;
    const real = cp.mode === "walk";
    const eligible = real && cp.distanceMeters > 0;
    const text = cp.story || remembered(cp.eventKinds);
    const saved = eligible && this.journal.finalize(cp, reason, text);
    const error = eligible && !saved ? this.journal.error : "";
    if (real && (!eligible || saved)) this.journal.clearCheckpoint();
    if (error && reason !== "interrupted") this.journal.checkpoint(cp);
    this.result = { checkpoint: { ...cp, story: text }, reason, saved, error };
    if (saved && !silent) this.cue(AudioExperienceLayer.momentCue("bondMilestone"));
    this.state = silent && !error ? "home" : "summary";
    const json = JSON.stringify({ schemaVersion: 1, mode: cp.mode, reason, elapsed: cp.elapsed,
      pausedSeconds: cp.pausedSeconds, movementSeconds: cp.movementSeconds, distanceMeters: cp.distanceMeters,
      pathRelation: cp.pathRelation, bondBefore: before, bondAfter: this.journal.profile.bondLevel,
      fpsDegrades: this.power.count, replants: this.placement.replants, ...this.stats });
    this.ports.log("WAYKIN_RECEIPT " + json);
    if (real && !error) this.journal.receipt(json);
  }
  done() {
    if (this.state !== "summary") return;
    this.ports.control("stop");
    this.demo = undefined;
    if (this.result?.error && !this.journal.readOnly) {
      this.journal.recovery = this.result.checkpoint;
      this.state = "recoveryOffer";
    } else this.state = "home";
  }
}
