import { CanonicalCompanionIdentity, WORLD_EVENT_KINDS, type WorldEventKind, type PathRelation, type PursuitState }
  from "../core/index";

export interface Store {
  getString(key: string): string;
  putString(key: string, data: string): void;
  remove(key: string): void;
}
export const keys = { profile: "waykin.profile.v1", checkpoint: "waykin.checkpoint.v1",
  receipt: "waykin.receipt.last.v1", corrupt: "waykin.profile.corrupt.v1" };
export type End = "userStop" | "demoComplete" | "timeLimit" | "power" | "locationLost" | "interrupted";
export interface Checkpoint {
  schemaVersion: 1; mode: "walk" | "demo"; startedAt: string; writtenAt: string;
  movementSeconds: number; elapsed?: number; pausedSeconds: number; distanceMeters: number;
  accumulatedBondProgress: number; pathRelation: PathRelation; eventKinds: WorldEventKind[];
  story?: string; pursuit?: PursuitState;
}
interface Memory {
  id: string; endedAt: string; mode: Checkpoint["mode"]; activeTime: number; distanceMeters: number;
  eventKinds: WorldEventKind[]; bondDelta: number; endedReason: End; text: string;
}
interface Profile {
  schemaVersion: 1; companionId: string; bondLevel: number; onboardingDone: boolean; reduceMotion: boolean;
  memories: Memory[]; totals: { walks: number; demos: number }; lastStartedAt?: string;
}
const fresh = (): Profile => ({
  schemaVersion: 1, companionId: CanonicalCompanionIdentity.liraID, bondLevel: 12,
  onboardingDone: false, reduceMotion: false, memories: [], totals: { walks: 0, demos: 0 }
});
const validEvents = (a: unknown) => Array.isArray(a) && a.length <= 32 && a.every(x => WORLD_EVENT_KINDS.includes(x));
const natural = (n: number) => Number.isFinite(n) && n >= 0;
const count = (n: number) => natural(n) && Number.isSafeInteger(n);
const date = (d: string) => typeof d === "string" && Number.isFinite(Date.parse(d));
const mode = (m: string) => m === "walk" || m === "demo";
const validProfile = (p: Profile) => p.schemaVersion === 1 && p.companionId === CanonicalCompanionIdentity.liraID
  && count(p.bondLevel) && count(p.totals.walks) && count(p.totals.demos)
  && typeof p.onboardingDone === "boolean" && typeof p.reduceMotion === "boolean"
  && (!p.lastStartedAt || date(p.lastStartedAt)) && Array.isArray(p.memories) && p.memories.length <= 5
  && p.memories.every(m => typeof m.id === "string" && date(m.endedAt) && mode(m.mode)
    && natural(m.activeTime) && natural(m.distanceMeters) && validEvents(m.eventKinds)
    && count(m.bondDelta) && typeof m.text === "string" && m.text.length <= 280);
const validCheckpoint = (c: Checkpoint) => c.schemaVersion === 1 && mode(c.mode)
  && date(c.startedAt) && date(c.writtenAt) && natural(c.pausedSeconds) && natural(c.movementSeconds)
  && natural(c.elapsed ?? 0) && natural(c.distanceMeters) && c.distanceMeters <= 120000 && natural(c.accumulatedBondProgress)
  && validEvents(c.eventKinds) && (c.story === undefined || (typeof c.story === "string" && c.story.length <= 280))
  && ["establishing", "onPath", "strained", "offPath", "recovered"].includes(c.pathRelation);

export const errors = {
  corrupt: "Saved progress couldn't be read. Starting fresh.",
  newer: "Saved data is from a newer version. Progress won't save.",
  failed: "This walk couldn't be saved.",
  full: "Storage is full. This walk couldn't be saved."
};

function fits(text: string): boolean {
  let bytes = 0;
  for (const c of text) {
    const code = c.codePointAt(0)!;
    bytes += code < 128 ? 1 : code < 2048 ? 2 : code < 65536 ? 3 : 4;
  }
  return bytes <= 8192;
}

export class Journal {
  profile = fresh();
  error = "";
  readOnly = false;
  recovery: Checkpoint | null = null;
  constructor(private store: Store) {
    const p = this.read(keys.profile, validProfile);
    if (p) this.profile = p;
    const cp = this.read(keys.checkpoint, validCheckpoint);
    if (cp && !this.readOnly) {
      if (cp.mode === "demo" || this.committed(cp.startedAt)) this.clearCheckpoint();
      else this.recovery = cp;
    }
  }
  private read<T>(key: string, validate: (item: T) => boolean): T | null {
    let raw: string;
    try { raw = this.store.getString(key); }
    catch { this.readOnly = true; this.error = errors.failed; return null; }
    if (!raw) return null;
    try {
      const obj = JSON.parse(raw);
      if (obj.schemaVersion > 1) { this.readOnly = true; this.error = errors.newer; return null; }
      if (validate(obj)) return obj;
    } catch { /* preserve the unreadable document below */ }
    if (!this.readOnly) {
      this.error = errors.corrupt;
      if (!this.put(key === keys.profile ? keys.corrupt : "waykin.checkpoint.corrupt.v1", raw)) this.readOnly = true;
      else this.remove(key);
    }
    return null;
  }
  private put(key: string, raw: string): boolean {
    if (this.readOnly) return false;
    try {
      this.store.putString(key, raw);
      if (this.store.getString(key) === raw) return true;
      this.error = errors.failed;
    } catch { this.error = errors.full; }
    return false;
  }
  private remove(key: string) {
    if (!this.readOnly) try { this.store.remove(key); } catch { this.error = errors.failed; }
  }
  save(change: Partial<Profile>): boolean {
    if (this.readOnly) return false;
    const warning = this.error;
    let next = { ...this.profile, ...change };
    for (let attempt = 0; attempt < 3; ++attempt) {
      const raw = JSON.stringify(next);
      if (fits(raw) && this.put(keys.profile, raw)) {
        this.profile = next;
        this.error = warning === errors.corrupt && !change.memories ? warning : "";
        return true;
      }
      if (attempt === 0) this.remove(keys.receipt);
      if (attempt === 1) {
        // Never lose the new memory, even when capacity is exhausted.
        if (!change.memories || next.memories.length <= 1) break;
        next = { ...next, memories: next.memories.slice(0, -1) };
      }
    }
    if (!this.error) this.error = errors.full;
    return false;
  }
  committed(startedAt: string) {
    return this.profile.lastStartedAt === startedAt || this.profile.memories.some(m => m.id === startedAt);
  }
  checkpoint(c: Checkpoint) {
    if (this.readOnly || c.mode !== "walk" || this.committed(c.startedAt)) return;
    const raw = JSON.stringify(c);
    if (!this.put(keys.checkpoint, raw)) {
      this.remove(keys.receipt);
      this.put(keys.checkpoint, raw);
    }
  }
  clearCheckpoint() {
    this.remove(keys.checkpoint);
    this.recovery = null;
  }
  finalize(c: Checkpoint, reason: End, text: string) {
    if (c.mode !== "walk" || this.committed(c.startedAt) || c.distanceMeters <= 0 || !validCheckpoint(c)) return false;
    const memory: Memory = { id: c.startedAt, endedAt: c.writtenAt, mode: "walk",
      activeTime: c.movementSeconds, distanceMeters: c.distanceMeters, eventKinds: c.eventKinds,
      bondDelta: 1, endedReason: reason, text };
    const p = this.profile;
    return this.save({ lastStartedAt: c.startedAt, bondLevel: p.bondLevel + 1,
      totals: { ...p.totals, walks: p.totals.walks + 1 }, memories: [memory, ...p.memories].slice(0, 5) });
  }
  receipt(json: string) {
    if (!this.readOnly && !this.error) {
      try { this.store.putString(keys.receipt, json); } catch { /* optional diagnostics */ }
    }
  }
}
