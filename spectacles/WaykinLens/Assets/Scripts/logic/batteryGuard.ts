export interface BatteryReading {
  batteryLevel: number; // Snap OS reports a percentage from 0 to 100.
  isCharging: boolean;
}

export class BatteryGuard {
  private warned = false;
  private ended = false;
  private until = 0;

  update(reading: BatteryReading, now: number) {
    const { batteryLevel: level, isCharging } = reading;
    if (this.ended || !Number.isFinite(level) || level < 0 || level > 100) return false;
    if (isCharging || level > 15) { this.until = 0; return false; }
    if (level <= 8) { this.ended = true; return true; }
    if (!this.warned) { this.warned = true; this.until = now + 4; }
    return false;
  }
  warning(now: number) { return !this.ended && now < this.until; }
}
