import type { Fix } from "../logic/session";

/** A service lives only between the user's request and pause, cancellation or end. */
export class LocationAdapter {
  private service?: LocationService;
  release() { this.service = undefined; }
  locate(ok: (fix: Fix) => void, fail: (denied: boolean) => void) {
    try {
      if (!this.service) {
        require("LensStudio:RawLocationModule");
        this.service = GeoLocation.createLocationService();
        this.service.accuracy = GeoLocationAccuracy.Navigation;
      }
      this.service.getCurrentPosition(p => ok({
        timestamp: p.timestamp.getTime() / 1000,
        latitude: p.latitude, longitude: p.longitude, horizontalAccuracy: p.horizontalAccuracy
      }), error => fail(/denied|permission|access|restrict/i.test(error)));
    } catch { fail(true); }
  }
}
