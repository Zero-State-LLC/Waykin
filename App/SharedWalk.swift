import Foundation
import WaykinCore

/// The app owns the outcome of an actual save. A simulated experience may
/// report a hypothetical award to the core without earning real Bond.
enum WalkEnding: Equatable {
    case preview, noMovement, saving, saved, unsaved

    var message: String {
        switch self {
        case .preview: "Demo Walk uses simulated movement. Your Bond and journal stay as they were."
        case .noMovement: "No movement was confirmed. Nothing was added to your journal."
        case .saving: "Saving this memory on your phone…"
        case .saved: "Saved in your journal on this phone."
        case .unsaved: "This memory couldn’t be saved. Your Bond is unchanged."
        }
    }
}

extension SessionSummary {
    func withEnding(_ ending: WalkEnding) -> SessionSummary {
        SessionSummary(
            id: id, sessionID: sessionID, activity: activity, experience: experience,
            variant: variant, duration: duration, activeTime: activeTime,
            distanceMeters: distanceMeters, averageSpeed: averageSpeed, outcome: outcome,
            bondDelta: ending == .saved ? 1 : 0, memory: memory, pathRelation: pathRelation,
            pathMetersAlongPath: pathMetersAlongPath, activityCadenceBand: activityCadenceBand
        )
    }
}

enum SharedWalk {
    static let scenarioID = "physical_companion_walk"

    static func recalledMemory(in newestFirst: [SessionMemoryRecord]) -> String? {
        newestFirst.first {
            $0.scenarioID == scenarioID && ($0.distanceMeters ?? 0) > 0 &&
                $0.completedAt != nil && !$0.text.isEmpty
        }?.text
    }

    /// Prefer a resolved encounter, then an explicit connection, then the
    /// last observed behavior. The sentence never needs the route or a clock.
    static func memory(for events: [WorldEventKind]) -> String {
        if events.contains(.pursuitFades) {
            return "The footsteps faded. Lira kept pace beside you."
        }
        if events.contains(.bondMoment) {
            return "For a moment, you and Lira fell into the same rhythm."
        }
        for event in events.reversed() {
            switch event {
            case .companionDrawsNear: return "Lira drew close and matched your stride."
            case .companionMovesAhead: return "Lira took a few steps ahead of you."
            case .companionObserves: return "Lira paused to listen as you walked."
            case .distantPresence, .pursuitBegins, .pursuitIntensifies:
                return "Lira noticed a distant presence on your walk."
            case .familiarPlaceStirs: return "For a moment, the path felt familiar to Lira."
            case .quietInterval, .pursuitFades, .bondMoment: continue
            }
        }
        return "It was a quiet walk. Lira stayed beside you."
    }
}
