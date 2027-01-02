#if targetEnvironment(simulator)
import CoreLocation
import WaykinCore

/// The UI test traverses the app's real processing and SwiftData boundaries.
/// This input exists only in the simulator and never writes a field receipt.
final class WalkTestLocationProvider: RealLocationProviding, ClockProviding {
    private(set) var now = Date()
    var onLocationSample: ((LocationSample) -> Void)?
    var onAuthorizationChange: ((CLAuthorizationStatus) -> Void)?
    var onSignalStateChange: ((LiveLocationSignalState) -> Void)?
    let authorizationStatus: CLAuthorizationStatus
    let locationServicesEnabled = true

    private let moving: Bool

    private init(denied: Bool, moving: Bool = false) {
        self.moving = moving
        authorizationStatus = denied ? .denied : .authorizedWhenInUse
    }

    static func fromLaunchArguments() -> WalkTestLocationProvider? {
        let args = ProcessInfo.processInfo.arguments
        guard args.contains("-WAYKIN_UI_TESTING"),
              let index = args.firstIndex(of: "-WAYKIN_TEST_LOCATION"),
              args.indices.contains(index + 1) else { return nil }
        switch args[index + 1] {
        case "moving": return WalkTestLocationProvider(denied: false, moving: true)
        case "stationary": return WalkTestLocationProvider(denied: false)
        case "denied": return WalkTestLocationProvider(denied: true)
        default: return nil
        }
    }

    func requestAuthorization() {}
    func stopUpdatingLocation() {}

    func startUpdatingLocation() {
        for index in 0...2 {
            now.addTimeInterval(2)
            onLocationSample?(LocationSample(
                timestamp: now,
                latitude: 0, longitude: moving ? Double(index) * 0.00002 : 0,
                horizontalAccuracy: 5, reportedSpeedMetersPerSecond: moving ? 1.1 : 0
            ))
        }
    }
}
#endif
