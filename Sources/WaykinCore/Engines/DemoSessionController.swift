import Foundation

@MainActor
@Observable
public final class DemoSessionController {
    private static let demoEventSequence: [WorldEventKind] = [
        .companionObserves,
        .companionDrawsNear,
        .distantPresence,
        .pursuitBegins,
        .pursuitIntensifies,
        .pursuitFades,
        .bondMoment
    ]

    public let movementEngine: MovementEngine
    public private(set) var currentScenario: DemoScenario?
    public private(set) var isRunning = false
    public private(set) var isPaused = false
    public private(set) var tickIndex = 0
    /// Legacy Core presentation bag for package/demo diagnostics only.
    /// App MapKit uses `WalkPathTrace` / `PlannedWalkRoute` on `WaykinAppModel`
    /// (#121 / #155 / #179) — do not wire this into SwiftUI maps.
    public private(set) var presentationState = MapPresentationState(userCoordinate: nil, route: [], entities: [], statusText: "")
    public private(set) var companionRuntime = CompanionRuntime()
    public private(set) var currentEvent: WorldEvent?
    public private(set) var currentAudioCue: AudioCue?

    public var companionWalkState: CompanionWalkState? {
        guard case .companionWalk(let state) = currentExperienceState?.runtimeState else { return nil }
        return state
    }
    
    private let scenarios: [DemoScenario] = [
        DemoScenario(
            id: .calmDayWalk,
            activity: .walk,
            experienceID: "companion_walk",
            timeContext: .midday,
            ticks: Array(repeating: (delta: 40.0, speed: 1.4), count: demoEventSequence.count),
            expectedOutcome: "COMPLETED"
        )
    ]
    private var currentExperienceState: ExperienceSessionState?
    
    public init(movementEngine: MovementEngine) {
        self.movementEngine = movementEngine
    }
    
    public func availableScenarios() -> [DemoScenario] { scenarios }
    
    public func start(scenarioID: DemoScenarioID) throws {
        guard let scenario = scenarios.first(where: { $0.id == scenarioID }) else { return }
        currentScenario = scenario
        tickIndex = 0
        isRunning = true
        isPaused = false
        companionRuntime = CompanionRuntime()
        currentEvent = nil
        currentAudioCue = nil
        
        try movementEngine.startSession(activity: scenario.activity, experienceID: scenario.experienceID)
        let context = ExperienceContext(timeOfDay: scenario.timeContext.rawValue, activity: scenario.activity)
        currentExperienceState = CompanionWalkExperience().start(context: context)
        updatePresentation()
    }
    
    public func pause() {
        guard isRunning, !isPaused else { return }
        isPaused = true
        try? movementEngine.pauseSession()
    }
    
    public func resume() {
        guard isRunning, isPaused else { return }
        isPaused = false
        try? movementEngine.resumeSession()
    }
    
    public var canAdvance: Bool {
        isRunning && !isPaused && tickIndex < (currentScenario?.ticks.count ?? 0)
    }

    public func advanceOneTick() {
        guard canAdvance, let scenario = currentScenario else { return }
        let (delta, speed) = scenario.ticks[tickIndex]
        movementEngine.simulate(deltaSeconds: delta, speed: speed)
        if let previousState = currentExperienceState {
            let movement = MovementSnapshot(
                timestamp: movementEngine.currentSession?.routePoints.last?.timestamp ?? Date(timeIntervalSince1970: TimeInterval(tickIndex) * delta),
                speed: speed,
                distanceDelta: max(0, speed * delta),
                isMoving: speed > 0.1
            )
            let context = ExperienceContext(timeOfDay: scenario.timeContext.rawValue, activity: scenario.activity)
            let scheduledEventKind = Self.demoEventSequence.indices.contains(tickIndex)
                ? Self.demoEventSequence[tickIndex]
                : nil
            let update = CompanionWalkExperience().updateForDemo(
                previousState: previousState,
                movement: movement,
                context: context,
                scheduledEventKind: scheduledEventKind
            )
            currentExperienceState = update.state
            update.companionCommands.forEach { companionRuntime.apply(command: $0) }
            if case .companionWalk(let state) = update.state.runtimeState {
                currentEvent = update.narrativeEvents.isEmpty ? nil : state.lastEvent
                currentAudioCue = state.activeAudioCues.first
            }
            companionRuntime.apply(event: currentEvent)
        }
        tickIndex += 1
        updatePresentation()
    }
    
    public func runToEnd() {
        guard canAdvance, let scenario = currentScenario else { return }
        while tickIndex < scenario.ticks.count {
            advanceOneTick()
        }
    }
    
    public func end() -> (session: MovementSession?, result: ExperienceResult?, summary: SessionSummary?) {
        isRunning = false
        isPaused = false
        guard let scenario = currentScenario else { return (nil, nil, nil) }
        
        let finalSession: MovementSession?
        do {
            finalSession = try movementEngine.endSession()
        } catch {
            finalSession = movementEngine.currentSession
        }
        
        guard let session = finalSession else { return (nil, nil, nil) }
        
        let exp = CompanionWalkExperience()
        let context = ExperienceContext(timeOfDay: scenario.timeContext.rawValue, activity: scenario.activity)
        let state = currentExperienceState ?? exp.start(context: context)
        let result = exp.finish(state: state, session: session)
        
        let summary = SessionSummary(
            id: UUID(),
            sessionID: session.id,
            activity: session.activityType,
            experience: scenario.experienceID,
            variant: scenario.timeContext.rawValue,
            duration: session.elapsedTime,
            activeTime: session.activeTime,
            distanceMeters: session.distanceMeters,
            averageSpeed: session.averageSpeedMetersPerSecond,
            outcome: result.outcome,
            bondDelta: result.bondDelta,
            memory: SessionMemory(sessionID: session.id, text: result.memoryText)
        )
        
        currentScenario = nil
        currentExperienceState = nil
        tickIndex = 0
        currentEvent = nil
        currentAudioCue = nil
        presentationState = MapPresentationState(userCoordinate: nil, route: [], entities: [], statusText: "Session complete")
        
        return (session, result, summary)
    }
    
    public func restart() throws {
        guard let scenario = currentScenario else { return }
        try start(scenarioID: scenario.id)
    }
    
    private func updatePresentation() {
        guard let session = movementEngine.currentSession else { return }
        
        let userCoord = session.routePoints.last.map { Coordinate(lat: $0.latitude, lon: $0.longitude) }
        let route = session.routePoints.map { Coordinate(lat: $0.latitude, lon: $0.longitude) }
        
        var entities: [MapEntity] = []
        if let last = session.routePoints.last {
            entities.append(MapEntity(id: UUID(), role: "user", coordinate: Coordinate(lat: last.latitude, lon: last.longitude), relativeDistanceMeters: nil))
        }
        
        presentationState = MapPresentationState(
            userCoordinate: userCoord,
            route: route,
            entities: entities,
            statusText: "Dist: \(Int(session.distanceMeters))m - Speed: \(String(format: "%.1f", session.currentSpeedMetersPerSecond)) m/s - Lira: \(companionRuntime.state.rawValue)"
        )
    }
}
