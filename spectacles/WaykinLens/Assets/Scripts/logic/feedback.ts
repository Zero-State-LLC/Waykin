import { type AudioCue, type ARBehaviorString } from "../core/index";

export type Bus = "foreground" | "ambient" | "moment";
export type Sound = { bus: Bus; name: string; gain: number; priority: number; behind: boolean };
const catalog: Record<string, [string, Bus, number, number]> = {
  companionNear: ["companion_near", "foreground", 2, .4],
  companionAhead: ["companion_ahead", "foreground", 2, .4],
  distantFootsteps: ["distant_presence", "foreground", 3, .36],
  pursuitPressure: ["pursuit_pressure", "foreground", 4, .45],
  pursuitRelease: ["pursuit_release", "foreground", 3, .36],
  bondMotif: ["bond_motif", "foreground", 5, .42],
  quietShift: ["quiet_shift", "ambient", 1, .30],
  spawnTheme: ["lira_spawn_theme", "moment", 6, .48],
  bondMilestone: ["lira_bond_milestone", "moment", 6, .46]
};

export class Mixer {
  active: Partial<Record<Bus, Sound>> = {};
  paused = false;
  constructor(private play: (s: Sound, done: () => void) => void) {}
  cue(cue: AudioCue) {
    const rule = catalog[cue.kind];
    if (!rule || this.paused) return false;
    const [name, bus, floor, volume] = rule;
    const priority = Math.max(floor, cue.priority);
    const old = this.active[bus];
    if (old && (old.name === name || old.priority > priority)) return false;
    const sound = { name, bus, priority, gain: volume * Math.max(.25, cue.intensity),
      behind: cue.spatialBias === "behind" };
    this.active[bus] = sound;
    this.play(sound, () => { if (this.active[bus] === sound) delete this.active[bus]; });
    return true;
  }
}

// A rolling frame window. Keep a cursor to avoid shifting a whole second of samples per frame.
export class PowerGuard {
  private times: number[] = [];
  private first = 0;
  private good = 0;
  private slow = 0;
  degraded = false;
  count = 0;
  resetWindow() {
    this.times = [];
    this.first = this.good = this.slow = 0;
    this.degraded = false;
  }
  step(now: number, dt: number) {
    this.times.push(now);
    while (this.first + 1 < this.times.length && now - this.times[this.first + 1]! >= 10) ++this.first;
    if (this.first >= 600) { this.times = this.times.slice(this.first); this.first = 0; }
    const span = now - this.times[this.first]!;
    if (span < 10) return false;
    const mean = span / (this.times.length - this.first - 1);
    if (mean > .020 && !this.degraded) { this.degraded = true; this.count++; }
    if (this.degraded) {
      this.slow += dt;
      this.good = mean < .017 ? this.good + dt : 0;
      if (this.good >= 30) this.resetWindow();
    }
    return this.slow >= 180;
  }
}

export class Pose {
  state: ARBehaviorString = "idle";
  until = 0;
  set(next: ARBehaviorString, now: number) {
    if (next === "celebrate" && now < this.until) return;
    this.until = next === "celebrate" ? now + 1.5 : 0;
    this.state = next;
  }
  at(now: number) {
    if (this.until && now >= this.until) this.set("idle", now);
    return this.state;
  }
}

export interface Head { x: number; y: number; z: number; fx: number; fz: number; valid: boolean }
export class Placement {
  x = 0; y = 0; z = 0; yaw = 0; visible = false;
  replants = 0; spawned = 0; speed = 0;
  private prev?: Head;
  private lost = false;
  private stable = 0;
  private outside = 0;
  private checked = 0;
  private side = 1;

  // Metres and seconds, Y up. The platform boundary handles centimetres and pitch.
  step(head: Head, dt: number, now: number, distance: number, moving: boolean, attached = true) {
    if (!head.valid || ![head.x, head.y, head.z, head.fx, head.fz].every(Number.isFinite)) {
      this.visible = false; this.lost = true; this.stable = 0; this.prev = undefined;
      return;
    }
    if (this.lost && (this.stable += dt) < .5) return;
    if (this.prev && dt > 0) {
      const v = Math.hypot(head.x - this.prev.x, head.z - this.prev.z) / dt;
      if (v < 12) this.speed += .08 * (v - this.speed);
    }
    this.prev = head;
    const hx = this.x - head.x, hz = this.z - head.z;
    const ahead = hx * head.fx + hz * head.fz;
    const range = Math.hypot(hx, hz);
    const behind = ahead < 0 && range > 6;
    this.outside = moving && ahead < Math.cos(25 * Math.PI / 180) * range ? this.outside + dt : 0;
    const check = now - this.checked >= 1;
    if (check) this.checked = now;
    const plant = !this.visible || (check && (!attached || behind)) || this.outside >= 8;
    if (this.visible && !plant) this.side = Math.sign(hz * head.fx - hx * head.fz) || this.side;
    const band = distance < 1 ? 1.3 : distance < 1.5 ? 1.6 : distance < 3 ? 2 : 3;
    const x = head.x + band * head.fx - .6 * this.side * head.fz;
    const z = head.z + band * head.fz + .6 * this.side * head.fx;
    if (plant) {
      if (this.visible || this.lost) this.replants++;
      this.x = x; this.z = z; this.y = head.y - 1.45;
      this.spawned = now; this.outside = 0; this.visible = true; this.lost = false;
      this.yaw = Math.atan2(head.x - x, head.z - z);
      return;
    }
    const dx = x - this.x, dz = z - this.z, gap = Math.hypot(dx, dz);
    if (gap >= 60) return;
    const travel = gap > .45;
    if (travel) {
      const step = Math.min(gap, Math.min(5, 1.35 * Math.max(1, this.speed)) * dt);
      this.x += dx / gap * step;
      this.z += dz / gap * step;
    }
    const turn = (travel ? Math.atan2(dx, dz) : Math.atan2(-hx, -hz)) - this.yaw;
    this.yaw += Math.max(-Math.PI * dt, Math.min(Math.PI * dt, Math.atan2(Math.sin(turn), Math.cos(turn))));
  }
}
