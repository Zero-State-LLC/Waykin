#if targetEnvironment(simulator)
import CoreLocation
import WaykinCore

/// The UI test traverses the app's real processing and SwiftData boundaries.
/// This input exists only in the simulator and never writes a field receipt.
final class WalkTestLocationProvider: RealLocationProviding {
    var onLocationSample: ((LocationSample) -> Void)?
    var onAuthorizationChange: ((CLAuthorizationStatus) -> Void)?
    var onSignalStateChange: ((LiveLocationSignalState) -> Void)?
    let authorizationStatus: CLAuthorizationStatus
    let locationServicesEnabled = true

    private init(denied: Bool) {
        authorizationStatus = denied ? .denied : .authorizedWhenInUse
    }

    static func fromLaunchArguments() -> WalkTestLocationProvider? {
        let args = ProcessInfo.processInfo.arguments
        guard args.contains("-WAYKIN_UI_TESTING"),
              let index = args.firstIndex(of: "-WAYKIN_TEST_LOCATION"),
              args.indices.contains(index + 1) else { return nil }
        switch args[index + 1] {
        case "moving": return WalkTestLocationProvider(denied: false)
        case "denied": return WalkTestLocationProvider(denied: true)
        default: return nil
        }
    }

    func requestAuthorization() {}
    func stopUpdatingLocation() {}

    func startUpdatingLocation() {
        let now = Date()
        for index in 0...2 {
            onLocationSample?(LocationSample(
                timestamp: now.addingTimeInterval(Double(index - 2) * 2),
                latitude: 0, longitude: Double(index) * 0.00002,
                horizontalAccuracy: 5, reportedSpeedMetersPerSecond: 1.1
            ))
        }
    }
}
#endif
