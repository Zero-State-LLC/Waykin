import type { BatteryReading } from "../logic/batteryGuard";

export interface BatteryAdapter {
  read(): BatteryReading | undefined;
  subscribe(onChange: (state: BatteryReading) => void): () => void;
}
