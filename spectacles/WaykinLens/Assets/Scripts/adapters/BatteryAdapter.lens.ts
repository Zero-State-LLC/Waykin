import type { BatteryAdapter } from "./BatteryAdapter";
import type { BatteryReading } from "../logic/batteryGuard";

export class DeviceBattery implements BatteryAdapter {
  read() {
    const info = global.deviceInfoSystem;
    if (!info.isEditor()) {
      try { return info.getBatteryState(); }
      catch { print("WAYKIN_BATTERY unavailable"); }
    }
    return undefined;
  }
  subscribe(onChange: (state: BatteryReading) => void) {
    const info = global.deviceInfoSystem;
    if (!info.isEditor()) {
      try {
        const handle = info.onBatteryStateChanged.add(onChange);
        return () => { info.onBatteryStateChanged.remove(handle); };
      } catch { print("WAYKIN_BATTERY no events"); }
    }
    return () => {};
  }
}
