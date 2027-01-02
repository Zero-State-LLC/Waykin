import Foundation

/// Live operator strip + expanded diagnostics (D3).
/// Enabled in DEBUG builds, or when launched with `-WAYKIN_OPERATOR_DEBUG`
/// / `-WAYKIN_UI_TESTING` so Release field builds can opt in without permanent chrome.
enum OperatorDebugFeature {
    static let processArgument = "-WAYKIN_OPERATOR_DEBUG"

    private static var isProductCapture: Bool {
        let args = ProcessInfo.processInfo.arguments
        return args.contains("-WAYKIN_UI_TESTING") && args.contains("-WAYKIN_PRODUCT_CAPTURE")
    }

    static var showsTestDiagnostics: Bool {
        ProcessInfo.processInfo.arguments.contains("-WAYKIN_UI_TESTING") && !isProductCapture
    }

    static var isEnabled: Bool {
        guard !isProductCapture else { return false }
        #if DEBUG
        return true
        #else
        let args = ProcessInfo.processInfo.arguments
        return args.contains(processArgument)
            || args.contains("-WAYKIN_UI_TESTING")
        #endif
    }
}

/// Gates the in-session AR diagnostics HUD (the capability / Lira / LOD / mesh /
/// motion / continuity text strip drawn over the live camera).
///
/// Uses the same opt-ins as the operator strip. The screenshot matrix
/// explicitly requests the production layout with no diagnostic labels.
enum ARDiagnosticsHUDFeature {
    static var isEnabled: Bool {
        // Follows the operator strip: on in DEBUG / sideloaded dev builds where the AR
        // path is actively being diagnosed, off in Release so field users never see it.
        // (Scheme launch arguments proved unreliable — Xcode caches the scheme.)
        OperatorDebugFeature.isEnabled
    }
}
