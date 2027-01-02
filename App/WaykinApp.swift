import SwiftUI
import WaykinCore
import MapKit
import SwiftData
import AVFoundation

enum AppRoute: Hashable {
    case sessionSelect
    case prepare(WalkMode)
    case activeSession(DemoScenarioID)
    case sanctuary
    case summary(UUID)
    case bondUpdate(UUID)
    case memoryHistory
}

enum PersistenceLoadState: String, Equatable {
    case idle, loading, loaded, failed
}

enum RealWalkSessionState: Equatable {
    case idle
    case requestingPermission
    case active
    case paused
    case ending
    case completed
    case failed
}

@main
struct WaykinApp: App {
    @Environment(\.scenePhase) private var scenePhase
    let container: ModelContainer
    @State private var appModel: WaykinAppModel

    init() {
        var shouldReset = false
        let args = ProcessInfo.processInfo.arguments
        if let idx = args.firstIndex(of: "-WAYKIN_RESET_STATE"), idx + 1 < args.count {
            let val = args[idx + 1].trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            shouldReset = (val == "YES" || val == "TRUE" || val == "1")
        }

        // WP-DB1: single factory path; never claim file-backed durability on fallback.
        do {
            let (container, storeURL) = try WaykinPersistenceContainerFactory.makeFileBacked(reset: shouldReset)
            self.container = container
            let store = PersistenceStore(
                modelContainer: container,
                storeURL: storeURL,
                availability: .availableFileBacked
            )
            self._appModel = State(initialValue: WaykinAppModel(persistenceStore: store))
        } catch {
            // Explicit degraded mode: in-memory substitute (no try!).
            if let ephemeral = try? WaykinPersistenceContainerFactory.makeInMemory() {
                self.container = ephemeral
                let store = PersistenceStore(
                    modelContainer: ephemeral,
                    storeURL: nil,
                    availability: .degraded
                )
                let model = WaykinAppModel(persistenceStore: store)
                model.notePersistenceRecoveryAction("degraded_fallback")
                self._appModel = State(initialValue: model)
            } else {
                // Absolute last resort: pure domain memory without SwiftData @Query backing.
                // ModelContainer still required by .modelContainer — create empty in-memory via Schema.
                let schema = WaykinPersistenceContainerFactory.schema()
                let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
                // If this throws the process cannot present the app shell.
                let emergency = try! ModelContainer(for: schema, configurations: [config])
                self.container = emergency
                let store = PersistenceStore(
                    modelContainer: emergency,
                    storeURL: nil,
                    availability: .failed
                )
                let model = WaykinAppModel(persistenceStore: store)
                model.notePersistenceRecoveryAction("emergency_failed")
                self._appModel = State(initialValue: model)
            }
        }
    }

    var body: some Scene {
        WindowGroup {
            NavigationStack(path: $appModel.path) {
                HomeView()
                    .navigationDestination(for: AppRoute.self) { route in
                        switch route {
                        case .sessionSelect:
                            SessionSelectionView()
                        case .prepare(let mode):
                            PreparationView(mode: mode)
                        case .activeSession(let scenario):
                            ActiveSessionView(scenario: scenario)
                        case .sanctuary:
                            SanctuaryView()
                        case .summary(let id):
                            if let summary = appModel.lastSummary, summary.id == id {
                                SessionSummaryView(summary: summary)
                            } else {
                                Text("Summary not found")
                            }
                        case .bondUpdate(let id):
                            if let summary = appModel.lastSummary, summary.id == id {
                                BondUpdateView(summary: summary)
                            } else {
                                Text("Bond update not found")
                            }
                        case .memoryHistory:
                            MemoryHistoryView()
                        }
                    }
            }
            .environment(appModel)
            .wkThemed()
            .liraSkin(appModel.selectedLiraSkin)
            .preferredColorScheme(appModel.appearancePreference.preferredColorScheme)
            .fullScreenCover(isPresented: Binding(
                get: { !appModel.hasCompletedOnboarding },
                set: { if $0 == false { appModel.completeOnboarding() } }
            )) {
                OnboardingFlowView()
                    .environment(appModel)
                    .wkThemed()
                    .interactiveDismissDisabled()
            }
            .onAppear {
                appModel.playLaunchThemeIfNeeded()
            }
            .onChange(of: scenePhase) { _, phase in
                appModel.handleScenePhase(phase)
            }
            .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { notification in
                appModel.handleAudioSessionInterruption(notification)
            }
        }
        .modelContainer(container)
    }
}

@MainActor
@Observable
final class WaykinAppModel: CanonicalARCommandSource {
    let movementEngine: MovementEngine
    /// Sync diagnostics / bootstrap (WP-DB1). Prefer `persistence` for durable writes.
    let persistenceStore: PersistenceStore
    /// Serialized repository surface (WP-DB3 ModelActor / in-memory doubles).
    let persistence: any WaykinPersistenceServing
    let recommendationEngine = RecommendationEngine()
    let demoController: DemoSessionController
    let audioPlayer: any AudioCuePlaying
    let fieldTestReceiptStore: (any FieldTestReceiptStoring)?
    let fieldTestNow: @MainActor () -> Date

    let realLocationProvider: any RealLocationProviding
    let pathProgressEngine = PathProgressEngine()
    let healthMetricsProvider: any HealthMetricsProviding
    /// Glasses glance presentation surface (#115). Default-off Null adapter.
    let glassesGlanceAdapter: any GlassesGlanceAdapter

    var companion: Companion
    var activeRecommendation: ExperienceRecommendation?
    private(set) var lastSummary: SessionSummary?
    private(set) var walkEnding: WalkEnding?
    var canStartWalk: Bool {
        !demoController.isRunning && !isLiveSessionActive && realWalkState != .requestingPermission
            && realWalkState != .ending && walkEnding != .saving
    }
    var lastClosingPhrase = ""
    var demoMessage = ""
    var selectedTimeContext: String = "day"
    /// Cosmetic Lira skin (Dawn default). Materials only — no unlock economy.
    var selectedLiraSkin: LiraSkin = .dawn {
        didSet { UserDefaults.standard.set(selectedLiraSkin.rawValue, forKey: LiraSkin.storageKey) }
    }
    /// Appearance force for Echo day/night (system default).
    var appearancePreference: AppearancePreference = .system {
        didSet { UserDefaults.standard.set(appearancePreference.rawValue, forKey: AppearancePreference.storageKey) }
    }
    /// Presentation mode for the next / active walk (Trail default). Not a new gameplay engine.
    var selectedWalkMode: WalkMode = .trail
    /// Whether Lira walks ahead of the walker or keeps pace with them (chosen per walk).
    var liraEscortMode: LiraEscortMode = .follow
    var path = NavigationPath()
    var showsSettings = false
    /// First-run onboarding (intro → permissions honesty → safety).
    var hasCompletedOnboarding: Bool = false {
        didSet { UserDefaults.standard.set(hasCompletedOnboarding, forKey: Self.onboardingStorageKey) }
    }
    static let onboardingStorageKey = "waykin.onboarding.completed.v1"

    func completeOnboarding() {
        hasCompletedOnboarding = true
        // First reveal of Lira at the end of onboarding — a hushed statement of
        // her theme (LIRA_AUDIO_CUE_FAMILY.md §2). Only on a genuine transition.
        audioPlayer.handle([AudioExperienceLayer.momentCue(.companionReveal)])
    }

    /// Lifecycle "moment" audio (launch / spawn / bond milestone). Fired once per
    /// moment by the caller; the player degrades to silence if the asset is a
    /// placeholder or missing, so these are safe to ship before the sound pass.
    private var hasPlayedLaunchTheme = false

    func playLaunchThemeIfNeeded() {
        guard !hasPlayedLaunchTheme else { return }
        // UI tests drive launch-time assertions; audio is not under test there and
        // must never gate first frame.
        guard !ProcessInfo.processInfo.arguments.contains("-WAYKIN_UI_TESTING") else { return }
        hasPlayedLaunchTheme = true
        // Off the launch critical path. `handle` synchronously configures and
        // activates the AVAudioSession and decodes the theme; doing that inside
        // the root view's `onAppear` blocked first frame long enough to trip the
        // launch watchdog ("Timed out while launching application via Xcode").
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard let self else { return }
            self.audioPlayer.handle([AudioExperienceLayer.momentCue(.appLaunch)])
        }
    }

    /// The companion materializing — the full Lira theme. Fired on the *real*
    /// walk spawn only; sonically this is also session-start. Demo deliberately
    /// stays silent (see `startDemo`) so its receipts remain deterministic.
    private func playCompanionSpawnTheme() {
        audioPlayer.handle([AudioExperienceLayer.momentCue(.spawn)])
    }

    /// Bond milestone at the summary — fired from `SessionSummaryView` on a
    /// clean audio session (post teardown), guarded to once per summary.
    private var lastBondMilestoneSummaryID: UUID?

    func playBondMilestone(for summary: SessionSummary) {
        guard summary.bondDelta > 0, lastBondMilestoneSummaryID != summary.id else { return }
        lastBondMilestoneSummaryID = summary.id
        audioPlayer.handle([AudioExperienceLayer.momentCue(.bondMilestone)])
    }

    func resetOnboardingForTesting() {
        hasCompletedOnboarding = false
        UserDefaults.standard.removeObject(forKey: Self.onboardingStorageKey)
    }

    // Diagnostics (UI-test only)
    var persistenceMode: String = "FILE_BACKED"
    /// Operator recovery label for D6: `none` | `degraded_fallback` | `emergency_failed`.
    private(set) var persistenceRecoveryAction: String = "none"
    var persistenceLoadState: PersistenceLoadState = .loaded
    var persistenceMemoryCount: Int = 0
    var lastSavedMemoryID: String = ""
    var persistenceStorePathHash: String = ""
    private(set) var latestFieldTestReceiptURL: URL?
    private(set) var fieldTestReceiptError: FieldTestReceiptStoreError?
    /// Last loaded/saved field-test receipt for Settings operator export (D2).
    private(set) var latestFieldTestReceipt: FieldTestReceipt?
    /// Privacy-safe AR presentation snapshot accumulated this session (D1).
    private(set) var sessionARPresentationSummary = FieldTestARPresentationSummary.empty
    /// Last semantic audio cue kind (operator strip; D3).
    private(set) var lastOperatorAudioCueKind: String = "—"
    /// Last movement disposition code (operator strip; D3).
    private(set) var lastOperatorMovementDisposition: String = "—"
    /// Map presentation snapshot taken before session clear (D5).
    private(set) var sessionMapPresentationSummary = FieldTestMapPresentationSummary.empty

    // Live real-session state (physical device)
    private(set) var realWalkState: RealWalkSessionState = .idle
    var isLiveSessionActive: Bool { realWalkState == .active || realWalkState == .paused }
    var liveSignalState: LiveLocationSignalState = .waitingForAuthorization
    /// Presentation-only breadcrumb of the current session (#121 / #179):
    /// real accepted GPS fixes and demo synthetic route points, capped,
    /// reset on session start/end/fail, never persisted.
    private(set) var walkPathTrace = WalkPathTrace()
    /// Session planned walking route (presentation guide only; #155).
    /// Cleared on session start/end/fail with the breadcrumb (#179).
    var plannedWalkRoute: PlannedWalkRoute = .empty
    @ObservationIgnored let walkRoutePlanner = WalkRoutePlanner()
    var liveAcceptedCount: Int = 0
    var liveRejectedCount: Int = 0
    /// Semantic path progress (demo + real). No coordinates.
    private(set) var pathProgress: PathProgressSnapshot = .empty
    /// Optional HealthKit enrichment; empty in Demo Mode / deny / unavailable.
    private(set) var activityEnrichment: ActivityEnrichment = .empty
    private var realExperienceState: ExperienceSessionState?
    private var realExperienceContext: ExperienceContext?
    /// Test seam for HealthKit ordering / energy apply (#104).
    var test_realExperienceContext: ExperienceContext? { realExperienceContext }
    private(set) var realCompanionRuntime = CompanionRuntime()
    @ObservationIgnored private var arWorldCommandHandler: (([ARWorldCommand]) -> Void)?
    @ObservationIgnored private var arWorldCommandHandlerOwner: UUID?
    private var lifecycleSuspendedRealWalk = false
    private var sceneIsActive = true
    private var audioInterrupted = false
    private var acceptsFixesFrom: Date?
    /// Cancels in-flight / periodic HealthKit refresh when walk pauses or ends (#104).
    @ObservationIgnored private var healthRefreshGeneration: UInt64 = 0
    @ObservationIgnored private var healthRefreshTask: Task<Void, Never>?
    /// Bounded periodic re-query interval while a real walk is active.
    static let healthRefreshIntervalNanoseconds: UInt64 = 120_000_000_000
    private var activeFieldTestReceipt: FieldTestReceiptBuilder?
    private var lastObservedMovementState: MovementState = .idle
    /// Wall-clock pause accounting for **presentation** elapsed (#128). Core `session.elapsedTime` stays sample-driven.
    @ObservationIgnored private var accumulatedRealPausedDuration: TimeInterval = 0
    @ObservationIgnored private var currentRealPauseStartedAt: Date?
    /// Presentation start (fieldTestNow), not MovementEngine.startedAt, so HUD clock is continuous even when GPS samples are sparse.
    @ObservationIgnored private var presentationSessionStartedAt: Date?
    /// Path soft-audio coupling (#140): last relation and session elapsed when path cue accepted.
    @ObservationIgnored private var lastPathRelationForAudio: PathRelation = .establishing
    @ObservationIgnored private var lastPathAudioElapsed: TimeInterval?
    /// AR presentation → existing cue map: last AR vocabulary string + elapsed when AR cue accepted.
    @ObservationIgnored private var lastARPresentationForAudio: String?
    @ObservationIgnored private var lastARPresentationAudioElapsed: TimeInterval?

    var activePresencePresentation: CompanionPresencePresentation {
        let usesPhysicalRuntime = isLiveSessionActive
        let walkState: CompanionWalkState? = if usesPhysicalRuntime {
            if case .companionWalk(let state) = realExperienceState?.runtimeState { state } else { nil }
        } else {
            demoController.companionWalkState
        }
        let session = movementEngine.currentSession
        let coordinate = session?.routePoints.last

        return CompanionPresencePresentation(
            companionName: companion.name,
            bondLevel: companion.bondLevel,
            behavior: usesPhysicalRuntime ? realCompanionRuntime.state : demoController.companionRuntime.state,
            pursuitState: walkState?.pursuitState ?? .inactive,
            eventKind: walkState?.lastEvent?.kind,
            audioCueKind: walkState?.activeAudioCues.first?.kind,
            elapsedSeconds: presentationElapsedSeconds(session: session, usesPhysicalRuntime: usesPhysicalRuntime),
            distanceMeters: session?.distanceMeters ?? 0,
            isPaused: usesPhysicalRuntime ? realWalkState == .paused : demoController.isPaused,
            isOpening: usesPhysicalRuntime ? liveAcceptedCount == 0 : demoController.tickIndex == 0,
            latitude: coordinate?.latitude,
            longitude: coordinate?.longitude,
            pathRelation: pathProgress.relation,
            pathIntegrityPressure: pathProgress.integrityPressure,
            energyHint: activityEnrichment.energyHint
        )
    }

    /// Smooth HUD clock for real walks (wall time − pauses). Demo keeps sample/tick elapsed.
    func presentationElapsedSeconds(
        session: MovementSession? = nil,
        usesPhysicalRuntime: Bool? = nil,
        now: Date? = nil
    ) -> TimeInterval {
        let session = session ?? movementEngine.currentSession
        let physical = usesPhysicalRuntime ?? isLiveSessionActive
        let now = now ?? fieldTestNow()
        guard physical, session != nil, let started = presentationSessionStartedAt else {
            return session?.elapsedTime ?? 0
        }
        var paused = accumulatedRealPausedDuration
        if realWalkState == .paused, let pauseStart = currentRealPauseStartedAt {
            paused += max(0, now.timeIntervalSince(pauseStart))
        }
        return max(0, now.timeIntervalSince(started) - paused)
    }

    private func resetPresentationElapsedClock() {
        accumulatedRealPausedDuration = 0
        currentRealPauseStartedAt = nil
        presentationSessionStartedAt = nil
    }

    private func beginPresentationPause(at now: Date) {
        currentRealPauseStartedAt = now
    }

    private func endPresentationPause(at now: Date) {
        if let pauseStart = currentRealPauseStartedAt {
            accumulatedRealPausedDuration += max(0, now.timeIntervalSince(pauseStart))
        }
        currentRealPauseStartedAt = nil
    }

    /// Only one physical completion can be in flight. End remains idempotent.
    @ObservationIgnored private var pendingSave: Task<Void, Never>?

    init(
        persistenceStore: PersistenceStore,
        persistence: (any WaykinPersistenceServing)? = nil,
        audioPlayer: (any AudioCuePlaying)? = nil,
        movementEngine: MovementEngine = MovementEngine(),
        realLocationProvider: any RealLocationProviding = RealLocationProvider(),
        healthMetricsProvider: (any HealthMetricsProviding)? = nil,
        glassesGlanceAdapter: (any GlassesGlanceAdapter)? = nil,
        fieldTestReceiptStore: (any FieldTestReceiptStoring)? = FileFieldTestReceiptStore.applicationSupport(),
        fieldTestNow: @escaping @MainActor () -> Date = Date.init
    ) {
        self.persistenceStore = persistenceStore
        // Prefer explicit inject; else gateway on the store's container; else in-memory double.
        if let persistence {
            self.persistence = persistence
        } else if let gateway = persistenceStore.makeGateway() {
            self.persistence = gateway
        } else {
            self.persistence = InMemoryPersistenceRepository(
                availability: persistenceStore.availability
            )
        }
        self.audioPlayer = audioPlayer ?? AppAudioCuePlayer()
        #if targetEnvironment(simulator)
        let simulation = WalkTestLocationProvider.fromLaunchArguments()
        let engine = simulation.map { MovementEngine(clock: $0) } ?? movementEngine
        self.fieldTestNow = { simulation?.now ?? fieldTestNow() }
        self.realLocationProvider = simulation ?? realLocationProvider
        self.fieldTestReceiptStore = simulation == nil ? fieldTestReceiptStore : nil
        #else
        let engine = movementEngine
        self.fieldTestNow = fieldTestNow
        self.realLocationProvider = realLocationProvider
        self.fieldTestReceiptStore = fieldTestReceiptStore
        #endif
        // UI tests / default: null provider so Demo Mode never depends on HealthKit.
        if let healthMetricsProvider {
            self.healthMetricsProvider = healthMetricsProvider
        } else if ProcessInfo.processInfo.arguments.contains("-WAYKIN_UI_TESTING") {
            self.healthMetricsProvider = NullHealthMetricsProvider()
        } else {
            self.healthMetricsProvider = HealthKitMetricsProvider()
        }
        // Glasses glance: default-off; prefer mock when UI testing so no Meta claims.
        if let glassesGlanceAdapter {
            self.glassesGlanceAdapter = glassesGlanceAdapter
        } else if ProcessInfo.processInfo.arguments.contains("-WAYKIN_UI_TESTING") {
            self.glassesGlanceAdapter = GlassesGlanceAdapterFactory.make(
                enabled: GlassesGlanceFeature.isEnabled,
                preferMockTransport: true
            )
        } else {
            self.glassesGlanceAdapter = GlassesGlanceAdapterFactory.make()
        }
        self.movementEngine = engine
        self.demoController = DemoSessionController(movementEngine: engine)

        var shouldReset = false
        let args = ProcessInfo.processInfo.arguments
        if let idx = args.firstIndex(of: "-WAYKIN_RESET_STATE"), idx + 1 < args.count {
            let val = args[idx + 1].trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            shouldReset = (val == "YES" || val == "TRUE" || val == "1")
        }

        if shouldReset {
            _ = try? persistenceStore.resetDemoData()
            UserDefaults.standard.removeObject(forKey: LiraSkin.storageKey)
            UserDefaults.standard.removeObject(forKey: AppearancePreference.storageKey)
            UserDefaults.standard.removeObject(forKey: Self.onboardingStorageKey)
        }

        // WP-DB1/DB2: map store availability + load canonical Lira (not random UUID).
        // Bootstrap remains sync via PersistenceStore so @MainActor init stays deterministic.
        switch persistenceStore.availability {
        case .availableFileBacked:
            self.persistenceMode = "FILE_BACKED"
            self.persistenceLoadState = .loaded
        case .availableInMemory:
            self.persistenceMode = "IN_MEMORY"
            self.persistenceLoadState = .loaded
        case .degraded:
            self.persistenceMode = "DEGRADED_IN_MEMORY"
            self.persistenceLoadState = .failed
        case .failed:
            self.persistenceMode = "FAILED"
            self.persistenceLoadState = .failed
        }

        do {
            if let loaded = try persistenceStore.loadCompanion() {
                self.companion = loaded
            } else {
                self.companion = CanonicalCompanionIdentity.defaultCompanion()
                try persistenceStore.saveCompanion(self.companion)
            }
        } catch {
            self.companion = CanonicalCompanionIdentity.defaultCompanion()
            if persistenceStore.availability == .availableFileBacked
                || persistenceStore.availability == .availableInMemory {
                self.persistenceLoadState = .failed
            }
        }
        if shouldReset {
            self.selectedLiraSkin = .dawn
            self.appearancePreference = .system
            self.hasCompletedOnboarding = false
        } else {
            self.hasCompletedOnboarding = UserDefaults.standard.bool(forKey: Self.onboardingStorageKey)
        }
        // UI tests skip onboarding unless explicitly testing it.
        if ProcessInfo.processInfo.arguments.contains("-WAYKIN_UI_TESTING"),
           !ProcessInfo.processInfo.arguments.contains("-WAYKIN_TEST_ONBOARDING") {
            self.hasCompletedOnboarding = true
        }
        if !shouldReset, let raw = UserDefaults.standard.string(forKey: LiraSkin.storageKey),
           let skin = LiraSkin(rawValue: raw) {
            self.selectedLiraSkin = skin
        } else if !shouldReset {
            self.selectedLiraSkin = .dawn
        }
        if !shouldReset,
           let raw = UserDefaults.standard.string(forKey: AppearancePreference.storageKey),
           let appearance = AppearancePreference(rawValue: raw) {
            self.appearancePreference = appearance
        } else if !shouldReset {
            self.appearancePreference = .system
        }
        // Capture / UI test force: -WAYKIN_APPEARANCE day|night|system
        if let idx = args.firstIndex(of: "-WAYKIN_APPEARANCE"), idx + 1 < args.count,
           let forced = AppearancePreference(rawValue: args[idx + 1].lowercased()) {
            self.appearancePreference = forced
        }
        persistenceMemoryCount = (try? persistenceStore.memoryCount()) ?? 0
        persistenceStorePathHash = String((try? PersistenceConfiguration.persistentStoreURL().path.hashValue) ?? 0)
        if let appAudioPlayer = self.audioPlayer as? AppAudioCuePlayer {
            appAudioPlayer.setDiagnosticHandler { [weak self] diagnostic in
                self?.activeFieldTestReceipt?.recordAudioDiagnostic(diagnostic)
                if let cue = diagnostic.cueKind {
                    self?.lastOperatorAudioCueKind = cue.rawValue
                }
                WaykinLog.audio.debug("\(diagnostic.kind.rawValue, privacy: .public)")
            }
        }
        configureRealLocationCallbacks()
        refreshRecommendation()
        refreshLatestFieldTestReceiptFromStore()
        if persistenceStore.availability != .availableFileBacked {
            let mode = persistenceMode
            let availability = persistenceStore.availability.rawValue
            WaykinLog.persistence.info(
                "availability=\(availability, privacy: .public) mode=\(mode, privacy: .public)"
            )
        }
    }

    /// Load latest on-disk receipt for Settings export (D2).
    func refreshLatestFieldTestReceiptFromStore() {
        guard let fieldTestReceiptStore else {
            latestFieldTestReceipt = nil
            return
        }
        do {
            if let stored = try fieldTestReceiptStore.loadLatestStored() {
                latestFieldTestReceiptURL = stored.url
                latestFieldTestReceipt = stored.receipt
                fieldTestReceiptError = nil
            }
        } catch let error as FieldTestReceiptStoreError {
            fieldTestReceiptError = error
        } catch {
            fieldTestReceiptError = .readFailed
        }
    }

    /// Privacy-safe AR snapshot from product AR runtime (D1).
    func ingestARPresentationDiagnostics(_ summary: FieldTestARPresentationSummary) {
        sessionARPresentationSummary.merge(from: summary)
        WaykinLog.ar.debug(
            "ingest opened=\(summary.arSessionOpened) lod=\(summary.finalLODDescription ?? "nil", privacy: .public)"
        )
    }

    /// D6: record how the store was opened (set from app shell on degraded paths).
    func notePersistenceRecoveryAction(_ action: String) {
        switch action {
        case "none", "degraded_fallback", "emergency_failed":
            persistenceRecoveryAction = action
        default:
            persistenceRecoveryAction = "none"
        }
        WaykinLog.persistence.info("recovery=\(self.persistenceRecoveryAction, privacy: .public)")
    }

    /// D5: privacy-safe map counts/status only.
    func captureMapPresentationForReceipt() {
        sessionMapPresentationSummary = FieldTestMapPresentationSummary(
            tracePointCount: walkPathTrace.count,
            plannedRouteStatus: plannedRouteStatusCode(plannedWalkRoute.status),
            plannedPolylinePointCount: plannedWalkRoute.polyline.count
        )
        WaykinLog.path.debug(
            "map snapshot pts=\(self.sessionMapPresentationSummary.tracePointCount) planned=\(self.sessionMapPresentationSummary.plannedRouteStatus ?? "nil", privacy: .public)"
        )
    }

    /// Test seam for map receipt capture without a live location provider.
    func appendWalkPathTraceForTesting(latitude: Double, longitude: Double) {
        walkPathTrace.append(latitude: latitude, longitude: longitude)
    }

    private func plannedRouteStatusCode(_ status: PlannedWalkRouteStatus) -> String {
        switch status {
        case .none: "none"
        case .searching: "searching"
        case .ready: "ready"
        case .failed: "failed"
        }
    }

    var persistenceOperatorSummary: FieldTestPersistenceOperatorSummary {
        FieldTestPersistenceOperatorSummary(
            availability: persistenceStore.availability.rawValue,
            recoveryAction: persistenceRecoveryAction
        )
    }

    /// Home-stage presentation: Lira in guide pose for presence (not a live session).
    var homePresencePresentation: CompanionPresencePresentation {
        CompanionPresencePresentation(
            companionName: companion.name,
            bondLevel: companion.bondLevel,
            behavior: .follow,
            pursuitState: .inactive,
            eventKind: nil,
            audioCueKind: nil,
            elapsedSeconds: 0,
            distanceMeters: 0,
            isPaused: false,
            isOpening: false,
            latitude: nil,
            longitude: nil
        )
    }

    func refreshRecommendation() {
        activeRecommendation = recommendationEngine.recommend(
            for: selectedTimeContext,
            lastExperience: companion.lastSessionID?.uuidString,
            activity: .walk
        ).first
    }

    func setTimeContext(_ context: String) {
        selectedTimeContext = context
        refreshRecommendation()
    }

    func startDemo(_ scenario: DemoScenarioID) {
        guard canStartWalk else { return }
        realWalkState = .idle
        walkEnding = nil
        do {
            lastClosingPhrase = ""
            audioPlayer.stopAll(fadeOut: false)
            pathProgressEngine.reset(isDemo: true)
            pathProgress = pathProgressEngine.snapshot
            lastPathRelationForAudio = pathProgress.relation
            lastPathAudioElapsed = nil
            lastARPresentationForAudio = nil
            lastARPresentationAudioElapsed = nil
            clearSessionMapPresentation()
            resetOperatorDiagnosticsForNewSession()
            activityEnrichment = .empty
            try demoController.start(scenarioID: scenario)
            emitARWorldCommands(arCommandMapper.spawn(
                companionRuntime: demoController.companionRuntime
            ))
            // No spawn theme in Demo: the scripted demo is a diagnostic harness
            // whose field-test receipts pin the walk audio timeline. Moment
            // themes are live-experience polish (see beginAuthorizedRealWalk).
            if let session = movementEngine.currentSession, fieldTestReceiptStore != nil {
                let builder = FieldTestReceiptBuilder(
                    sessionID: session.id,
                    mode: .demo,
                    startedAt: session.startedAt,
                    startingBond: companion.bondLevel
                )
                builder.recordSessionTransition(from: .idle, to: .active, at: session.startedAt)
                activeFieldTestReceipt = builder
                lastObservedMovementState = session.movementState
            }
            demoMessage = "Walking with Lira..."
            path.append(AppRoute.activeSession(scenario))
            Task { await self.startGlassesGlanceSession() }
        } catch {
            demoMessage = "Failed to start demo"
        }
    }

    func pauseDemo() {
        guard demoController.isRunning, !demoController.isPaused else { return }
        demoController.pause()
        audioPlayer.pauseAll()
        let now = fieldTestNow()
        activeFieldTestReceipt?.recordSessionTransition(from: .active, to: .paused, at: now)
        activeFieldTestReceipt?.recordAudioLifecycle("pause", at: now)
        publishGlassesGlance()
    }

    func resumeDemo() {
        guard demoController.isRunning, demoController.isPaused else { return }
        demoController.resume()
        audioPlayer.resumeAll()
        let now = fieldTestNow()
        activeFieldTestReceipt?.recordSessionTransition(from: .paused, to: .active, at: now)
        activeFieldTestReceipt?.recordAudioLifecycle("resume", at: now)
        publishGlassesGlance()
    }

    func advanceDemo() {
        let scenario = demoController.currentScenario
        let tickIndex = demoController.tickIndex
        demoController.advanceOneTick()
        guard demoController.tickIndex > tickIndex else { return }
        if let scenario, tickIndex < scenario.ticks.count {
            let tick = scenario.ticks[tickIndex]
            let timestamp = movementEngine.currentSession?.routePoints.last?.timestamp ?? fieldTestNow()
            let snapshot = MovementSnapshot(
                timestamp: timestamp,
                speed: tick.speed,
                distanceDelta: max(0, tick.speed * tick.delta),
                isMoving: tick.speed > 0.1
            )
            pathProgressEngine.recordAccepted(snapshot)
            pathProgress = pathProgressEngine.snapshot
            lastOperatorMovementDisposition = "accepted"
            WaykinLog.path.debug(
                "demo accept relation=\(self.pathProgress.relation.rawValue, privacy: .public) pressure=\(self.pathProgress.integrityPressure)"
            )
            // Synthetic demo breadcrumb for the session map (#179). Same
            // spacing/cap as real walks; presentation-only, not measurement.
            if let point = movementEngine.currentSession?.routePoints.last {
                walkPathTrace.append(latitude: point.latitude, longitude: point.longitude)
            }
            activeFieldTestReceipt?.recordMovementSnapshot(snapshot)
            recordObservedMovementState(snapshot.isMoving ? .moving : .paused, at: timestamp)
        }
        if let event = demoController.currentEvent {
            activeFieldTestReceipt?.recordWorldEvent(event)
        }
        let demoTimestamp = movementEngine.currentSession?.routePoints.last?.timestamp ?? fieldTestNow()
        let demoSessionElapsed = movementEngine.currentSession?.elapsedTime ?? Double(demoController.tickIndex)
        let demoPursuit = demoController.companionWalkState?.pursuitState ?? .inactive
        let demoEvent = demoController.currentEvent
        var playedEventOrBehaviorCue = false
        if let cue = demoController.currentAudioCue {
            activeFieldTestReceipt?.recordAudioCue(cue, at: demoTimestamp)
            lastOperatorAudioCueKind = cue.kind.rawValue
            audioPlayer.handle([cue])
            playedEventOrBehaviorCue = true
        }
        if playedEventOrBehaviorCue {
            // Seed AR presentation tracker so the next silent transition is not a false first-seed.
            seedARPresentationAudioState(
                companionRuntime: demoController.companionRuntime,
                event: demoEvent,
                pursuitState: demoPursuit
            )
            lastPathRelationForAudio = pathProgress.relation
        } else {
            let playedAR = playARPresentationAudioIfNeeded(
                companionRuntime: demoController.companionRuntime,
                event: demoEvent,
                pursuitState: demoPursuit,
                sessionElapsed: demoSessionElapsed,
                at: demoTimestamp
            )
            if playedAR {
                lastPathRelationForAudio = pathProgress.relation
            } else {
                playPathSoftAudioIfNeeded(
                    pursuitState: demoPursuit,
                    sessionElapsed: demoSessionElapsed,
                    at: demoTimestamp
                )
            }
        }
        if let scenario, tickIndex < scenario.ticks.count {
            emitARWorldCommands(arCommandMapper.update(
                companionRuntime: demoController.companionRuntime,
                event: demoController.currentEvent,
                pursuitState: demoController.companionWalkState?.pursuitState ?? .inactive,
                pathRelation: pathProgress.relation,
                pathIntegrityPressure: pathProgress.integrityPressure
            ))
        }
        publishGlassesGlance()
    }

    func runDemoToEnd() {
        guard demoController.canAdvance, let scenario = demoController.currentScenario else { return }
        for _ in demoController.tickIndex..<scenario.ticks.count { advanceDemo() }
    }

    func endDemo() {
        guard demoController.isRunning else { return }
        captureMapPresentationForReceipt()
        clearSessionMapPresentation()
        emitARWorldCommands(arCommandMapper.clear())
        endGlassesGlanceSession()
        lastClosingPhrase = activePresencePresentation.closingPhrase
        let endedAt = fieldTestNow()
        let didCompleteScenario = demoController.currentScenario.map {
            demoController.tickIndex >= $0.ticks.count
        } ?? false
        audioPlayer.stopAll(fadeOut: true)
        activeFieldTestReceipt?.recordAudioLifecycle("stop", at: endedAt)
        let (session, result, summary) = demoController.end()
        let receiptBuilder = takeActiveFieldTestReceipt()
        let receiptInputs = captureFieldTestReceiptInputs()
        guard let result = result, let summary = summary else {
            if let receiptBuilder {
                finishFieldTestReceipt(
                    receiptBuilder,
                    session: session,
                    outcome: .invalidState,
                    endingBond: companion.bondLevel,
                    memoryWritten: false,
                    persistence: .notAttempted,
                    errorCategory: .invalidState,
                    endedAt: endedAt,
                    inputs: receiptInputs
                )
            }
            return
        }

        let story = WalkPathCopy.appendingMemorySuffix(to: result.memoryText, relation: pathProgress.relation)
        let preview = summary.withWalkSurfacing(path: pathProgress, enrichment: activityEnrichment, memoryText: story)
        showEnding(.preview, summary: preview)
        if let receiptBuilder {
            finishFieldTestReceipt(
                receiptBuilder, session: session, outcome: didCompleteScenario ? .completed : .userEnded,
                endingBond: companion.bondLevel, memoryWritten: false, persistence: .notAttempted,
                endedAt: endedAt, inputs: receiptInputs
            )
        }
    }

    private func showEnding(_ ending: WalkEnding, summary: SessionSummary) {
        walkEnding = ending
        lastSummary = summary.withEnding(ending)
        demoMessage = ""
        // Back from a summary must never return to a stopped session.
        path = NavigationPath([AppRoute.summary(summary.id)])
    }

    func waitForPendingPersistence() async {
        await pendingSave?.value
    }

    func returnHome() { path = NavigationPath() }

    // MARK: - Real physical walk support (COMPANION_WALK)
    func startRealCompanionWalk() {
        guard canStartWalk else {
            demoMessage = "A walk is already in progress."
            return
        }
        walkEnding = nil
        clearSessionMapPresentation()
        resetOperatorDiagnosticsForNewSession()
        activityEnrichment = .empty
        pathProgressEngine.reset(isDemo: false)
        pathProgress = pathProgressEngine.snapshot
        liveAcceptedCount = 0
        liveRejectedCount = 0
        if fieldTestReceiptStore != nil {
            activeFieldTestReceipt = FieldTestReceiptBuilder(
                sessionID: UUID(),
                mode: .physical,
                startedAt: fieldTestNow(),
                startingBond: companion.bondLevel
            )
        }
        guard realLocationProvider.locationServicesEnabled else {
            failRealWalk(
                message: "Location Services are unavailable. Demo Walk is still available.",
                outcome: .providerFailed,
                errorCategory: .locationServicesDisabled
            )
            return
        }

        switch realLocationProvider.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            beginAuthorizedRealWalk()
        case .notDetermined:
            realWalkState = .requestingPermission
            demoMessage = "Waiting for location permission…"
            activeFieldTestReceipt?.recordSessionTransition(from: .idle, to: .requestingPermission, at: fieldTestNow())
            activeFieldTestReceipt?.recordPermission("notDetermined", at: fieldTestNow())
            liveSignalState = .waitingForAuthorization
            realLocationProvider.requestAuthorization()
        case .denied, .restricted:
            activeFieldTestReceipt?.recordPermission(
                realLocationProvider.authorizationStatus == .denied ? "denied" : "restricted",
                at: fieldTestNow()
            )
            failRealWalk(
                message: "Location access is required for a real walk. Demo Walk is still available.",
                outcome: .permissionDenied,
                errorCategory: .permissionDenied
            )
        @unknown default:
            failRealWalk(
                message: "Location authorization is unavailable. Demo Walk is still available.",
                outcome: .invalidState,
                errorCategory: .invalidState
            )
        }
    }

    private func beginAuthorizedRealWalk() {
        guard realWalkState != .active && realWalkState != .paused else { return }
        do {
            audioPlayer.stopAll(fadeOut: false)
            lastPathRelationForAudio = pathProgress.relation
            lastPathAudioElapsed = nil
            lastARPresentationForAudio = nil
            lastARPresentationAudioElapsed = nil
            try movementEngine.startSession(activity: .walk, experienceID: "companion_walk")
            try movementEngine.resumeSession()
            if let session = movementEngine.currentSession {
                activeFieldTestReceipt?.attachSessionID(session.id)
                activeFieldTestReceipt?.recordSessionTransition(
                    from: realWalkState == .requestingPermission ? .requestingPermission : .idle,
                    to: .active,
                    at: session.startedAt
                )
                lastObservedMovementState = .idle
            }
            realWalkState = .active
            lifecycleSuspendedRealWalk = false
            liveSignalState = .waitingForFirstFix
            resetPresentationElapsedClock()
            presentationSessionStartedAt = fieldTestNow()
            acceptsFixesFrom = presentationSessionStartedAt
            // Context must exist before async Health enrichment can apply energy (#104 race).
            let context = ExperienceContext(
                timeOfDay: selectedTimeContext,
                activity: .walk,
                bondLevel: companion.bondLevel
            )
            realExperienceContext = context
            realExperienceState = CompanionWalkExperience().start(context: context)
            realCompanionRuntime = CompanionRuntime()
            emitARWorldCommands(arCommandMapper.spawn(companionRuntime: realCompanionRuntime))
            playCompanionSpawnTheme()
            lastClosingPhrase = ""
            demoMessage = "Waiting for a reliable location fix..."
            path.append(AppRoute.activeSession(.calmDayWalk))
            guard sceneIsActive && !audioInterrupted else {
                pauseRealSession(automatic: true)
                return
            }
            realLocationProvider.startUpdatingLocation()
            guard realWalkState == .active else { return }
            scheduleHealthRefreshForRealWalk(periodic: true)
            Task { await self.startGlassesGlanceSession() }
        } catch {
            failRealWalk(
                message: "The real walk could not start. Demo Walk is still available.",
                outcome: .invalidState,
                errorCategory: .invalidState
            )
        }
    }

    func cancelPermissionRequest() {
        guard realWalkState == .requestingPermission else { return }
        realWalkState = .idle
        demoMessage = ""
        if let builder = takeActiveFieldTestReceipt() {
            finishFieldTestReceipt(builder, session: nil, outcome: .userEnded,
                endingBond: companion.bondLevel, memoryWritten: false, persistence: .notAttempted,
                endedAt: fieldTestNow(), inputs: captureFieldTestReceiptInputs())
        }
    }

    func pauseRealSession(automatic: Bool = false) {
        guard realWalkState == .active else { return }
        do {
            try movementEngine.pauseSession()
            acceptsFixesFrom = nil
            realWalkState = .paused
            lifecycleSuspendedRealWalk = automatic
            realLocationProvider.stopUpdatingLocation()
            audioPlayer.pauseAll()
            let now = fieldTestNow()
            activeFieldTestReceipt?.recordSessionTransition(from: .active, to: .paused, at: now)
            activeFieldTestReceipt?.recordAudioLifecycle("pause", at: now)
            beginPresentationPause(at: now)
            cancelHealthRefresh()
            publishGlassesGlance()
        } catch {
            failRealWalk(message: "The real walk could not be paused safely.", outcome: .invalidState, errorCategory: .invalidState)
        }
    }

    func resumeRealSession() {
        guard realWalkState == .paused, sceneIsActive, !audioInterrupted else { return }
        do {
            try movementEngine.resumeSession()
            liveSignalState = .waitingForFirstFix
            audioPlayer.resumeAll()
            let now = fieldTestNow()
            activeFieldTestReceipt?.recordSessionTransition(from: .paused, to: .active, at: now)
            activeFieldTestReceipt?.recordAudioLifecycle("resume", at: now)
            endPresentationPause(at: now)
            acceptsFixesFrom = now
            realWalkState = .active
            lifecycleSuspendedRealWalk = false
            realLocationProvider.startUpdatingLocation()
            guard realWalkState == .active else { return }
            scheduleHealthRefreshForRealWalk(periodic: true)
            publishGlassesGlance()
        } catch {
            failRealWalk(message: "The real walk could not resume safely.", outcome: .invalidState, errorCategory: .invalidState)
        }
    }

    func endRealSession() {
        guard isLiveSessionActive else { return }
        cancelHealthRefresh()
        endGlassesGlanceSession()
        captureMapPresentationForReceipt()
        clearSessionMapPresentation()
        emitARWorldCommands(arCommandMapper.clear())
        lastClosingPhrase = activePresencePresentation.closingPhrase
        let endedAt = fieldTestNow()
        if realWalkState == .paused {
            endPresentationPause(at: endedAt)
        }
        activeFieldTestReceipt?.recordSessionTransition(from: fieldTestState(for: realWalkState), to: .ending, at: endedAt)
        realWalkState = .ending
        resetPresentationElapsedClock()
        realLocationProvider.stopUpdatingLocation()
        audioPlayer.stopAll(fadeOut: true)
        activeFieldTestReceipt?.recordAudioLifecycle("stop", at: endedAt)
        let ended: MovementSession
        do {
            ended = try movementEngine.endSession()
        } catch {
            failRealWalk(
                message: "The real walk could not end cleanly.",
                outcome: .invalidState,
                errorCategory: .invalidState
            )
            return
        }

        // Only accepted, moving, above-noise segments contribute distance.
        let qualifies = ended.distanceMeters > 0
        let events: [WorldEventKind]
        if case .companionWalk(let walk) = realExperienceState?.runtimeState {
            events = walk.eventHistory.map(\.kind)
        } else {
            events = []
        }
        let memoryText = qualifies ? SharedWalk.memory(for: events) : "Lira will be here when you’re ready."
        let memory = SessionMemory(sessionID: ended.id, text: memoryText)
        let receiptBuilder = takeActiveFieldTestReceipt()
        let receiptInputs = captureFieldTestReceiptInputs()
        realWalkState = .completed
        lifecycleSuspendedRealWalk = false
        realExperienceState = nil
        realExperienceContext = nil

        let summary = SessionSummary(
            id: UUID(),
            sessionID: ended.id,
            activity: ended.activityType,
            experience: ended.experienceID,
            variant: "physical_device_unverified",
            duration: ended.elapsedTime,
            activeTime: ended.activeTime,
            distanceMeters: ended.distanceMeters,
            averageSpeed: ended.averageSpeedMetersPerSecond,
            outcome: qualifies ? "COMPLETED" : "NO_MOVEMENT",
            bondDelta: 0,
            memory: memory,
            pathRelation: pathProgress.relation.rawValue,
            pathMetersAlongPath: pathProgress.metersAlongPath,
            activityCadenceBand: activityEnrichment.stepCadenceBand == .unknown
                ? nil
                : activityEnrichment.stepCadenceBand.rawValue
        )
        guard qualifies else {
            lastClosingPhrase = ""
            showEnding(.noMovement, summary: summary)
            if let receiptBuilder {
                finishFieldTestReceipt(receiptBuilder, session: ended, outcome: .userEnded,
                    endingBond: companion.bondLevel, memoryWritten: false, persistence: .notAttempted,
                    endedAt: endedAt, inputs: receiptInputs)
            }
            return
        }

        showEnding(.saving, summary: summary)
        var updatedCompanion = companion
        updatedCompanion.bondLevel += 1
        updatedCompanion.lastSessionID = ended.id
        let aggregate = CompletedSession(
            id: memory.id, sessionID: ended.id, scenarioID: SharedWalk.scenarioID,
            walkMode: selectedWalkMode.rawValue, activityType: ended.activityType.rawValue,
            experienceID: ended.experienceID, startedAt: ended.startedAt, completedAt: endedAt,
            activeDurationSeconds: ended.activeTime, distanceMeters: ended.distanceMeters,
            completionReason: "userEnded", bondBefore: companion.bondLevel,
            bondAfter: updatedCompanion.bondLevel, memoryText: memoryText,
            pathRelation: pathProgress.relation.rawValue
        )
        pendingSave = Task { @MainActor [updatedCompanion] in
            let status: WalkEnding
            do {
                guard self.persistenceStore.availability != .degraded,
                      self.persistenceStore.availability != .failed,
                      self.persistenceLoadState == .loaded else { throw PersistenceError.unavailable }
                let receipt = try await self.persistence.saveCompletedSession(aggregate, companion: updatedCompanion)
                self.companion = updatedCompanion
                self.lastSavedMemoryID = receipt.recordID.uuidString
                // A post-commit diagnostic cannot invalidate or duplicate a save.
                self.persistenceMemoryCount = (try? await self.persistence.memoryCount())
                    ?? (self.persistenceMemoryCount + 1)
                self.refreshRecommendation()
                status = .saved
            } catch {
                status = .unsaved
                self.demoMessage = status.message
            }
            self.walkEnding = status
            self.lastSummary = summary.withEnding(status)
            if let receiptBuilder {
                self.finishFieldTestReceipt(
                    receiptBuilder, session: ended,
                    outcome: status == .saved ? .userEnded : .persistenceFailed,
                    endingBond: self.companion.bondLevel, memoryWritten: status == .saved,
                    persistence: status == .saved ? .succeeded : .failed,
                    errorCategory: status == .saved ? nil : .persistence,
                    endedAt: endedAt, inputs: receiptInputs
                )
            }
            self.pendingSave = nil
        }
    }

    func handleScenePhase(_ phase: ScenePhase) {
        activeFieldTestReceipt?.recordLifecycle(String(describing: phase), at: fieldTestNow())
        sceneIsActive = phase == .active
        if sceneIsActive {
            resumeAfterInterruptionIfPossible()
        } else {
            suspendForInterruption()
        }
    }

    private func suspendForInterruption() {
        if realWalkState == .active {
            pauseRealSession(automatic: true)
        } else if realWalkState != .paused {
            audioPlayer.pauseAll()
        }
    }

    private func resumeAfterInterruptionIfPossible() {
        guard sceneIsActive, !audioInterrupted else { return }
        if lifecycleSuspendedRealWalk && realWalkState == .paused {
            resumeRealSession()
        } else if shouldResumeAudio {
            audioPlayer.resumeAll()
        }
    }

    func handleAudioSessionInterruption(_ notification: Notification) {
        guard
            let rawType = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
            let type = AVAudioSession.InterruptionType(rawValue: rawType)
        else { return }

        switch type {
        case .began:
            activeFieldTestReceipt?.recordInterruption("audioInterruptionBegan", at: fieldTestNow())
            audioInterrupted = true
            if !isLiveSessionActive {
                activeFieldTestReceipt?.recordAudioLifecycle("pause", at: fieldTestNow())
            }
            suspendForInterruption()
        case .ended:
            audioInterrupted = false
            activeFieldTestReceipt?.recordInterruption("audioInterruptionEnded", at: fieldTestNow())
            let rawOptions = notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            let options = AVAudioSession.InterruptionOptions(rawValue: rawOptions)
            guard options.contains(.shouldResume) else {
                lifecycleSuspendedRealWalk = false
                return
            }
            if sceneIsActive && shouldResumeAudio {
                activeFieldTestReceipt?.recordAudioLifecycle("resume", at: fieldTestNow())
            }
            resumeAfterInterruptionIfPossible()
        @unknown default:
            audioPlayer.pauseAll()
        }
    }

    private var shouldResumeAudio: Bool {
        let demoIsMoving = demoController.isRunning && !demoController.isPaused
        let realIsMoving = realWalkState == .active && movementEngine.currentSession?.movementState == .moving
        return demoIsMoving || realIsMoving
    }

    private func configureRealLocationCallbacks() {
        realLocationProvider.onLocationSample = { [weak self] sample in
            // Core Location can deliver a cached batch just after start or resume.
            guard let self, self.realWalkState == .active,
                  let boundary = self.acceptsFixesFrom, sample.timestamp >= boundary else { return }
            let result = self.movementEngine.ingestRealLocationSample(sample)
            self.activeFieldTestReceipt?.recordMovement(result.diagnostic)
            self.liveAcceptedCount = self.movementEngine.acceptedSampleCount
            self.liveRejectedCount = self.movementEngine.rejectedSampleCount

            self.lastOperatorMovementDisposition = result.diagnostic.disposition.rawValue
            WaykinLog.movement.debug(
                "ingest \(result.diagnostic.disposition.rawValue, privacy: .public) accepted=\(self.liveAcceptedCount) rejected=\(self.liveRejectedCount)"
            )
            if let snapshot = result.snapshot {
                self.pathProgressEngine.recordAccepted(snapshot)
                if let point = self.movementEngine.currentSession?.routePoints.last {
                    self.walkPathTrace.append(latitude: point.latitude, longitude: point.longitude)
                }
            } else if result.diagnostic.disposition != .awaitingFreshAnchor {
                self.pathProgressEngine.recordRejected()
            }
            let previousRelation = self.pathProgress.relation
            self.pathProgress = self.pathProgressEngine.snapshot
            if self.pathProgress.relation != previousRelation {
                WaykinLog.path.info(
                    "relation \(previousRelation.rawValue, privacy: .public)->\(self.pathProgress.relation.rawValue, privacy: .public)"
                )
            }
            self.publishGlassesGlance()

            // Soft audio can fire on reject-only ticks (GPS strain) without a world update (#140).
            let pursuitForPath: PursuitState = {
                if case .companionWalk(let walk) = self.realExperienceState?.runtimeState {
                    return walk.pursuitState
                }
                return .inactive
            }()
            let pathSessionElapsed: TimeInterval = {
                if case .companionWalk(let walk) = self.realExperienceState?.runtimeState {
                    return walk.movementSeconds
                }
                return self.movementEngine.currentSession?.elapsedTime ?? 0
            }()
            guard let snapshot = result.snapshot,
                  let state = self.realExperienceState,
                  let context = self.realExperienceContext else {
                // No ExperienceUpdate runs on a rejected sample, so there is no fresh world event.
                // Passing the stale `walk.lastEvent` would short-circuit the event overlay in
                // `arBehaviorString` and mask the path-driven state — an earlier
                // `companionMovesAhead` computes `follow` (silent) even while `offPath`, which is
                // exactly the GPS-strain case this branch exists for. Pass nil so reject-only path
                // transitions can drive the AR presentation cue.
                let playedAR = self.playARPresentationAudioIfNeeded(
                    companionRuntime: self.realCompanionRuntime,
                    event: nil,
                    pursuitState: pursuitForPath,
                    sessionElapsed: pathSessionElapsed,
                    at: self.fieldTestNow()
                )
                if !playedAR {
                    self.playPathSoftAudioIfNeeded(
                        pursuitState: pursuitForPath,
                        sessionElapsed: pathSessionElapsed,
                        at: self.fieldTestNow()
                    )
                } else {
                    self.lastPathRelationForAudio = self.pathProgress.relation
                }
                return
            }

            self.liveSignalState = .active
            self.demoMessage = "Walking with Lira..."
            let update = CompanionWalkExperience().update(
                previousState: state,
                movement: snapshot,
                context: context
            )
            self.realExperienceState = update.state
            update.companionCommands.forEach { self.realCompanionRuntime.apply(command: $0) }
            self.recordObservedMovementState(snapshot.isMoving ? .moving : .paused, at: snapshot.timestamp)
            if case .companionWalk(let walkState) = update.state.runtimeState {
                let event = update.narrativeEvents.isEmpty ? nil : walkState.lastEvent
                self.realCompanionRuntime.apply(event: event)
                if let event {
                    self.activeFieldTestReceipt?.recordWorldEvent(event)
                }
                self.emitARWorldCommands(self.arCommandMapper.update(
                    companionRuntime: self.realCompanionRuntime,
                    event: event,
                    pursuitState: walkState.pursuitState,
                    pathRelation: self.pathProgress.relation,
                    pathIntegrityPressure: self.pathProgress.integrityPressure
                ))
                if update.semanticAudioCues.isEmpty {
                    let playedAR = self.playARPresentationAudioIfNeeded(
                        companionRuntime: self.realCompanionRuntime,
                        event: event,
                        pursuitState: walkState.pursuitState,
                        sessionElapsed: walkState.movementSeconds,
                        at: snapshot.timestamp
                    )
                    if playedAR {
                        self.lastPathRelationForAudio = self.pathProgress.relation
                    } else {
                        self.playPathSoftAudioIfNeeded(
                            pursuitState: walkState.pursuitState,
                            sessionElapsed: walkState.movementSeconds,
                            at: snapshot.timestamp
                        )
                    }
                } else {
                    self.seedARPresentationAudioState(
                        companionRuntime: self.realCompanionRuntime,
                        event: event,
                        pursuitState: walkState.pursuitState
                    )
                    self.lastPathRelationForAudio = self.pathProgress.relation
                }
            }
            update.semanticAudioCues.forEach {
                self.activeFieldTestReceipt?.recordAudioCue($0, at: snapshot.timestamp)
                self.lastOperatorAudioCueKind = $0.kind.rawValue
            }
            self.audioPlayer.handle(update.semanticAudioCues)
        }

        realLocationProvider.onAuthorizationChange = { [weak self] status in
            guard let self, self.realWalkState == .requestingPermission || self.isLiveSessionActive else { return }
            self.activeFieldTestReceipt?.recordPermission(String(describing: status), at: self.fieldTestNow())
            switch status {
            case .authorizedWhenInUse, .authorizedAlways:
                if self.realWalkState == .requestingPermission {
                    self.beginAuthorizedRealWalk()
                }
            case .denied, .restricted:
                if self.realWalkState == .requestingPermission || self.isLiveSessionActive {
                    self.failRealWalk(
                        message: "Location access is required for a real walk. Demo Walk is still available.",
                        outcome: .permissionDenied,
                        errorCategory: .permissionDenied
                    )
                }
            case .notDetermined:
                break
            @unknown default:
                self.failRealWalk(
                    message: "Location authorization is unavailable. Demo Walk is still available.",
                    outcome: .invalidState,
                    errorCategory: .invalidState
                )
            }
        }

        realLocationProvider.onSignalStateChange = { [weak self] state in
            guard let self, self.realWalkState == .requestingPermission || self.isLiveSessionActive else { return }
            self.liveSignalState = state
            switch state {
            case .failed:
                self.activeFieldTestReceipt?.recordProviderFailure(.providerUnavailable, at: self.fieldTestNow())
                self.failRealWalk(
                    message: "Location became unavailable. The walk was stopped safely.",
                    outcome: .providerFailed,
                    errorCategory: .providerUnavailable
                )
            case .unavailable:
                if self.isLiveSessionActive {
                    self.activeFieldTestReceipt?.recordProviderFailure(.providerUnavailable, at: self.fieldTestNow())
                    self.failRealWalk(
                        message: "Location access is unavailable. The walk was stopped safely.",
                        outcome: .providerFailed,
                        errorCategory: .providerUnavailable
                    )
                }
            case .degraded:
                self.demoMessage = "Location signal is temporarily weak."
            case .waitingForAuthorization, .waitingForFirstFix, .active:
                break
            }
        }
    }

    /// Clears ephemeral session map surfaces (breadcrumb + planned route).
    /// Called on start (fresh slate) and on end/fail so chrome never shows a
    /// prior walk after the session is over (#179).
    private func clearSessionMapPresentation() {
        walkPathTrace.reset()
        plannedWalkRoute = .empty
    }

    private func failRealWalk(
        message: String,
        outcome: FieldTestOutcome,
        errorCategory: FieldTestErrorCategory
    ) {
        captureMapPresentationForReceipt()
        clearSessionMapPresentation()
        emitARWorldCommands(arCommandMapper.clear())
        let endedAt = fieldTestNow()
        let priorState = realWalkState
        realWalkState = .failed
        endGlassesGlanceSession()
        cancelHealthRefresh()
        realLocationProvider.stopUpdatingLocation()
        audioPlayer.stopAll(fadeOut: false)
        activeFieldTestReceipt?.recordAudioLifecycle("stop", at: endedAt)
        activeFieldTestReceipt?.recordSessionTransition(from: fieldTestState(for: priorState), to: .failed, at: endedAt)
        let endedSession: MovementSession?
        if movementEngine.currentSession != nil {
            endedSession = try? movementEngine.endSession()
        } else {
            endedSession = nil
        }
        realExperienceState = nil
        realExperienceContext = nil
        lifecycleSuspendedRealWalk = false
        if priorState == .paused {
            endPresentationPause(at: endedAt)
        }
        resetPresentationElapsedClock()
        demoMessage = message
        if priorState == .active || priorState == .paused || priorState == .ending {
            returnHome()
        }
        if let receiptBuilder = takeActiveFieldTestReceipt() {
            finishFieldTestReceipt(
                receiptBuilder,
                session: endedSession,
                outcome: outcome,
                endingBond: companion.bondLevel,
                memoryWritten: false,
                persistence: .notAttempted,
                errorCategory: errorCategory,
                endedAt: endedAt,
                inputs: captureFieldTestReceiptInputs()
            )
        }
    }

    /// Optional HealthKit enrichment for real walks only. Never blocks Demo Mode.
    private func cancelHealthRefresh() {
        healthRefreshGeneration &+= 1
        healthRefreshTask?.cancel()
        healthRefreshTask = nil
    }

    private func scheduleHealthRefreshForRealWalk(periodic: Bool) {
        cancelHealthRefresh()
        let generation = healthRefreshGeneration
        healthRefreshTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.performHealthEnrichmentIfCurrent(generation: generation)
            guard periodic else { return }
            while !Task.isCancelled,
                  generation == self.healthRefreshGeneration,
                  self.realWalkState == .active {
                try? await Task.sleep(nanoseconds: Self.healthRefreshIntervalNanoseconds)
                guard !Task.isCancelled,
                      generation == self.healthRefreshGeneration,
                      self.realWalkState == .active else { return }
                await self.performHealthEnrichmentIfCurrent(generation: generation)
            }
        }
    }

    private func performHealthEnrichmentIfCurrent(generation: UInt64) async {
        guard generation == healthRefreshGeneration else { return }
        guard realWalkState == .active else { return }
        // Context must already exist (set before schedule on start).
        await healthMetricsProvider.requestAuthorizationIfNeeded()
        guard generation == healthRefreshGeneration, realWalkState == .active else { return }
        let enrichment = await healthMetricsProvider.refreshEnrichment()
        guard generation == healthRefreshGeneration, realWalkState == .active else { return }
        activityEnrichment = enrichment
        applyActivityEnergyHintToExperienceContext()
    }

    private func applyActivityEnergyHintToExperienceContext() {
        guard let context = realExperienceContext else { return }
        realExperienceContext = ExperienceContext(
            timeOfDay: context.timeOfDay,
            activity: context.activity,
            bondLevel: context.bondLevel,
            eventSeed: context.eventSeed,
            activityEnergyHint: activityEnrichment.energyHint
        )
    }

    private var arCommandMapper: CanonicalARWorldCommandMapper {
        CanonicalARWorldCommandMapper(
            companionID: companion.id,
            companionName: companion.name
        )
    }

    @discardableResult
    func attachARWorldCommandHandler(_ handler: @escaping ([ARWorldCommand]) -> Void) -> UUID {
        let owner = UUID()
        arWorldCommandHandlerOwner = owner
        arWorldCommandHandler = handler
        if isLiveSessionActive {
            let walkState: CompanionWalkState? = if case .companionWalk(let state) = realExperienceState?.runtimeState {
                state
            } else {
                nil
            }
            handler(arCommandMapper.snapshot(
                companionRuntime: realCompanionRuntime,
                pursuitState: walkState?.pursuitState ?? .inactive,
                lastEvent: walkState?.lastEvent,
                pathRelation: pathProgress.relation,
                pathIntegrityPressure: pathProgress.integrityPressure
            ))
        } else if demoController.isRunning {
            handler(arCommandMapper.snapshot(
                companionRuntime: demoController.companionRuntime,
                pursuitState: demoController.companionWalkState?.pursuitState ?? .inactive,
                lastEvent: demoController.currentEvent,
                pathRelation: pathProgress.relation,
                pathIntegrityPressure: pathProgress.integrityPressure
            ))
        }
        return owner
    }

    /// Soft path cues when experience/event and AR presentation audio are silent (#140).
    @discardableResult
    private func playPathSoftAudioIfNeeded(
        pursuitState: PursuitState,
        sessionElapsed: TimeInterval,
        at timestamp: Date
    ) -> Bool {
        let previous = lastPathRelationForAudio
        let next = pathProgress.relation
        defer { lastPathRelationForAudio = next }
        guard let cue = PathAudioCoupling.cue(
            from: previous,
            to: next,
            pursuitState: pursuitState,
            sessionElapsed: sessionElapsed,
            lastPathAudioElapsed: lastPathAudioElapsed
        ) else { return false }
        lastPathAudioElapsed = sessionElapsed
        activeFieldTestReceipt?.recordAudioCue(cue, at: timestamp)
        lastOperatorAudioCueKind = cue.kind.rawValue
        audioPlayer.handle([cue])
        return true
    }

    /// When event/behavior audio is silent, couple AR presentation vocabulary
    /// (idle/follow/investigate/alert/celebrate) onto the existing WAV catalog.
    /// Does not double-fire: caller must skip this when experience already emitted cues.
    @discardableResult
    private func playARPresentationAudioIfNeeded(
        companionRuntime: CompanionRuntime,
        event: WorldEvent?,
        pursuitState: PursuitState,
        sessionElapsed: TimeInterval,
        at timestamp: Date
    ) -> Bool {
        let next = CompanionPresentationMatrix.arBehaviorString(
            state: companionRuntime.state,
            event: event?.kind,
            pursuitState: pursuitState,
            pathRelation: pathProgress.relation,
            pathIntegrityPressure: pathProgress.integrityPressure
        )
        let previous = lastARPresentationForAudio
        defer { lastARPresentationForAudio = next }
        guard let cue = AudioExperienceLayer.cueForARPresentationTransition(
            from: previous,
            to: next,
            sessionElapsed: sessionElapsed,
            lastARPresentationAudioElapsed: lastARPresentationAudioElapsed
        ) else { return false }
        lastARPresentationAudioElapsed = sessionElapsed
        activeFieldTestReceipt?.recordAudioCue(cue, at: timestamp)
        lastOperatorAudioCueKind = cue.kind.rawValue
        audioPlayer.handle([cue])
        return true
    }

    /// Keep AR presentation audio state aligned when a higher-priority cue already played.
    private func seedARPresentationAudioState(
        companionRuntime: CompanionRuntime,
        event: WorldEvent?,
        pursuitState: PursuitState
    ) {
        lastARPresentationForAudio = CompanionPresentationMatrix.arBehaviorString(
            state: companionRuntime.state,
            event: event?.kind,
            pursuitState: pursuitState,
            pathRelation: pathProgress.relation,
            pathIntegrityPressure: pathProgress.integrityPressure
        )
    }

    func detachARWorldCommandHandler(owner: UUID) {
        guard arWorldCommandHandlerOwner == owner else { return }
        arWorldCommandHandlerOwner = nil
        arWorldCommandHandler = nil
    }

    // MARK: - Glasses glance (#115)

    private func startGlassesGlanceSession() async {
        guard glassesGlanceAdapter.isEnabled, demoController.isRunning || isLiveSessionActive else { return }
        await glassesGlanceAdapter.startSession()
        publishGlassesGlance()
    }

    private func publishGlassesGlance() {
        guard glassesGlanceAdapter.isEnabled else { return }
        // Only publish during an active walk surface (demo or live).
        let sessionLive = demoController.isRunning || isLiveSessionActive
        guard sessionLive else { return }
        glassesGlanceAdapter.publish(GlassesGlanceSnapshot.from(activePresencePresentation))
    }

    private func endGlassesGlanceSession() {
        glassesGlanceAdapter.endSession()
    }

    private func emitARWorldCommands(_ commands: [ARWorldCommand]) {
        guard !commands.isEmpty else { return }
        arWorldCommandHandler?(commands)
    }

    private func recordObservedMovementState(_ state: MovementState, at timestamp: Date) {
        activeFieldTestReceipt?.recordMovementStateTransition(
            from: lastObservedMovementState,
            to: state,
            at: timestamp
        )
        lastObservedMovementState = state
    }

    private func resetOperatorDiagnosticsForNewSession() {
        sessionARPresentationSummary = .empty
        sessionMapPresentationSummary = .empty
        lastOperatorAudioCueKind = "—"
        lastOperatorMovementDisposition = "—"
    }

    /// Session-scoped receipt inputs, captured at End.
    ///
    /// `finishFieldTestReceipt` runs inside the persistence chain, which can
    /// complete *after* `startDemo` / `startRealCompanionWalk` has already reset
    /// these globals for the next session. Reading them late attributes the next
    /// session's (or an empty) path trace, enrichment and AR/map diagnostics to
    /// the receipt of the walk that just finished. Snapshot at End, never read
    /// `self` from the deferred closure.
    private struct FieldTestReceiptInputs {
        let pathProgress: PathProgressSnapshot
        let activityEnrichment: ActivityEnrichment
        let arPresentation: FieldTestARPresentationSummary
        let mapPresentation: FieldTestMapPresentationSummary
        let persistenceOperator: FieldTestPersistenceOperatorSummary
    }

    /// Must be called at End, on the same turn the builder is detached.
    private func captureFieldTestReceiptInputs() -> FieldTestReceiptInputs {
        var arSummary = sessionARPresentationSummary
        if arSummary.sessionStillDiagnosticLabel == nil {
            // Resolved here rather than at finish: it reads the live presence
            // presentation and skin, which the next session also replaces.
            let stillLabel = LiraStillCatalog.graphicsPath(
                pose: LiraSessionPose.resolve(from: activePresencePresentation),
                skin: selectedLiraSkin
            ).diagnosticLabel
            arSummary.sessionStillDiagnosticLabel = stillLabel
        }
        return FieldTestReceiptInputs(
            pathProgress: pathProgress,
            activityEnrichment: activityEnrichment,
            arPresentation: arSummary,
            mapPresentation: sessionMapPresentationSummary,
            persistenceOperator: persistenceOperatorSummary
        )
    }

    private func takeActiveFieldTestReceipt() -> FieldTestReceiptBuilder? {
        let builder = activeFieldTestReceipt
        activeFieldTestReceipt = nil
        return builder
    }

    private func finishFieldTestReceipt(
        _ builder: FieldTestReceiptBuilder,
        session: MovementSession?,
        outcome: FieldTestOutcome,
        endingBond: Int,
        memoryWritten: Bool,
        persistence: FieldTestPersistenceResult,
        errorCategory: FieldTestErrorCategory? = nil,
        endedAt: Date,
        inputs: FieldTestReceiptInputs
    ) {
        let arSummary = inputs.arPresentation
        let receipt = builder.finish(
            session: session,
            outcome: outcome,
            endingBond: endingBond,
            memoryWritten: memoryWritten,
            persistence: persistence,
            errorCategory: errorCategory,
            endedAt: endedAt,
            pathProgress: inputs.pathProgress,
            activityEnrichment: inputs.activityEnrichment,
            arPresentation: arSummary,
            mapPresentation: inputs.mapPresentation,
            persistenceOperator: inputs.persistenceOperator
        )
        guard let fieldTestReceiptStore else { return }
        do {
            latestFieldTestReceiptURL = try fieldTestReceiptStore.save(receipt)
            latestFieldTestReceipt = receipt
            fieldTestReceiptError = nil
            WaykinLog.receipt.info(
                "saved outcome=\(outcome.rawValue, privacy: .public) arOpened=\(arSummary.arSessionOpened)"
            )
        } catch let error as FieldTestReceiptStoreError {
            fieldTestReceiptError = error
            WaykinLog.receipt.error("save failed \(String(describing: error), privacy: .public)")
        } catch {
            fieldTestReceiptError = .writeFailed
            WaykinLog.receipt.error("save failed writeFailed")
        }
    }

    private func fieldTestState(for state: RealWalkSessionState) -> FieldTestSessionState {
        switch state {
        case .idle: .idle
        case .requestingPermission: .requestingPermission
        case .active: .active
        case .paused: .paused
        case .ending: .ending
        case .completed: .completed
        case .failed: .failed
        }
    }
}


// MARK: - Views

struct HomeView: View {
    @Environment(WaykinAppModel.self) private var appModel
    @Environment(\.wkTheme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Query(sort: \SessionMemoryRecord.createdAt, order: .reverse)
    private var memoryRecords: [SessionMemoryRecord]

    var body: some View {
        ZStack {
            theme.background.ignoresSafeArea()

            ScrollView {
                VStack(spacing: WKTokens.Space.lg) {
                    HStack {
                        WKBondFilamentMark(size: 40)
                            .accessibilityHidden(true)
                        Spacer()
                        Text("Waykin")
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(theme.textPrimary)
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("waykin.home")
                        Spacer()
                        Button {
                            appModel.showsSettings = true
                        } label: {
                            WKIconView(icon: .settings, size: 22)
                                .foregroundStyle(theme.textSecondary)
                                .frame(minWidth: WKTokens.Space.minTouch, minHeight: WKTokens.Space.minTouch)
                        }
                        .accessibilityLabel("Settings")
                        .accessibilityIdentifier("waykin.home.settings")
                    }
                    .padding(.top, WKTokens.Space.xs)

                    VStack(spacing: WKTokens.Space.sm) {
                        LiraSessionFigure(presentation: appModel.homePresencePresentation)
                            .background(
                                RadialGradient(
                                    colors: [theme.guide.opacity(0.2), theme.guide.opacity(0)],
                                    center: .center, startRadius: 32, endRadius: 132
                                )
                                .frame(width: 264, height: 264)
                            )
                            .accessibilityIdentifier("waykin.home.lira")

                        companionIdentity
                    }

                    lastWalk

                    if !appModel.demoMessage.isEmpty {
                        Text(appModel.demoMessage)
                            .font(.callout)
                            .foregroundStyle(theme.textSecondary)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityIdentifier("waykin.status")
                    }

                    // #126: product priority — real walk is primary CTA; demo is secondary.
                    // Primary CTA → Session Selection (Stage 6); still product-primary for real walk.
                    Button {
                        if realWalkButtonDisabled {
                            return
                        }
                        appModel.path.append(AppRoute.sessionSelect)
                    } label: {
                        WKIconLabel(title: realWalkButtonTitle, icon: .beginSession)
                            .frame(maxWidth: .infinity, minHeight: 56)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(theme.guideText)
                    .foregroundStyle(theme.isNight ? theme.background : theme.surface)
                    .disabled(realWalkButtonDisabled)
                    .opacity(realWalkButtonDisabled ? theme.disabledOpacity : 1)
                    .accessibilityLabel(realWalkButtonTitle)
                    .accessibilityIdentifier("waykin.home.beginWalk.real")

                    Button {
                        appModel.selectedWalkMode = .trail
                        appModel.startDemo(.calmDayWalk)
                    } label: {
                        WKIconLabel(title: "Demo Walk", icon: .beginSession)
                            .frame(maxWidth: .infinity, minHeight: WKTokens.Space.minTouch)
                    }
                    .buttonStyle(.bordered)
                    .tint(theme.guideText)
                    .accessibilityLabel("Demo Walk")
                    .disabled(!appModel.canStartWalk)
                    .accessibilityHint("Try a simulated walk without changing Bond or memories.")
                    .accessibilityIdentifier("waykin.beginWalk")


                    // Keep the invitation and the last shared moment ahead of form choices.
                    VStack(spacing: WKTokens.Space.sm) {
                        AnyLayout(dynamicTypeSize.isAccessibilitySize
                            ? AnyLayout(VStackLayout(spacing: WKTokens.Space.sm))
                            : AnyLayout(HStackLayout(spacing: WKTokens.Space.sm))) {
                            ForEach(LiraSkin.allCases) { skin in
                                Button {
                                    appModel.selectedLiraSkin = skin
                                } label: {
                                    VStack(spacing: WKTokens.Space.sm) {
                                        LiraGlyphView(size: 44, skin: skin)
                                            .clipShape(Circle())
                                            .padding(3)
                                            .overlay(
                                                Circle()
                                                    .stroke(
                                                        appModel.selectedLiraSkin == skin
                                                            ? theme.focus
                                                            : theme.textTertiary.opacity(0.35),
                                                        lineWidth: appModel.selectedLiraSkin == skin ? 2 : 1
                                                    )
                                            )
                                        Text(skin.displayName)
                                            .font(.caption.weight(appModel.selectedLiraSkin == skin ? .semibold : .regular))
                                            .foregroundStyle(
                                                appModel.selectedLiraSkin == skin
                                                    ? theme.textPrimary
                                                    : theme.textSecondary
                                            )
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 48)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("\(skin.displayName) form")
                                .accessibilityAddTraits(appModel.selectedLiraSkin == skin ? .isSelected : [])
                                .accessibilityIdentifier("waykin.home.skin.\(skin.rawValue)")
                            }
                        }
                        Text(appModel.selectedLiraSkin.unlockLine)
                            .multilineTextAlignment(.center)
                            .font(.caption)
                            .foregroundStyle(theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("waykin.home.skin.line")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    if OperatorDebugFeature.showsTestDiagnostics {
                        Text("Demo Mode")
                            .font(.caption)
                            .foregroundStyle(theme.textTertiary)
                            .accessibilityIdentifier("waykin.demo.mode")
                    }

                    Button {
                        appModel.path.append(AppRoute.memoryHistory)
                    } label: {
                        WKIconLabel(title: "Memory History", icon: .history)
                            .frame(minHeight: WKTokens.Space.minTouch)
                    }
                    .foregroundStyle(theme.guideText)
                    .accessibilityIdentifier("waykin.memory.open")

                    if OperatorDebugFeature.showsTestDiagnostics {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Location: \(String(describing: appModel.realLocationProvider.authorizationStatus))")
                                .accessibilityIdentifier("waykin.location.authorization")
                            Text("Signal: \(String(describing: appModel.liveSignalState))")
                                .accessibilityIdentifier("waykin.location.status")
                            Text("Live: \(appModel.isLiveSessionActive)")
                                .accessibilityIdentifier("waykin.session.live")
                                .accessibilityIdentifier("waykin.location.signalState")
                            Text("Accepted: \(appModel.liveAcceptedCount) Rejected: \(appModel.liveRejectedCount)")
                                .accessibilityIdentifier("waykin.location.acceptedCount")
                        }
                        .font(.caption2)
                        .foregroundStyle(theme.textTertiary)
                    }

                    if OperatorDebugFeature.showsTestDiagnostics {
                        VStack {
                            Text("Persistence: \(appModel.persistenceMode)")
                                .accessibilityIdentifier("waykin.persistence.mode")
                            Text("State: \(appModel.persistenceLoadState.rawValue)")
                                .accessibilityIdentifier("waykin.persistence.state")
                            Text("MemCount: \(appModel.persistenceMemoryCount)")
                                .accessibilityIdentifier("waykin.persistence.queryMemoryCount")
                            Text("PathHash: \(appModel.persistenceStorePathHash)")
                                .accessibilityIdentifier("waykin.persistence.storePathHash")
                            Text(appModel.selectedLiraSkin.rawValue)
                                .accessibilityIdentifier("waykin.home.skin.selected")
                            Text(appModel.appearancePreference.rawValue)
                                .accessibilityIdentifier("waykin.home.appearance.selected")
                            Text("contrast=\(UIAccessibility.isDarkerSystemColorsEnabled) reduceMotion=\(UIAccessibility.isReduceMotionEnabled)")
                                .accessibilityIdentifier("waykin.system.comfort")
                            Text(appModel.pathProgress.relation.rawValue)
                                .accessibilityIdentifier("waykin.path.relation")
                            Text(String(format: "%.2f", appModel.pathProgress.integrityPressure))
                                .accessibilityIdentifier("waykin.path.pressure")
                            Text(appModel.activityEnrichment.stepCadenceBand.rawValue)
                                .accessibilityIdentifier("waykin.health.cadence")
                        }
                        .font(.caption2)
                        .foregroundStyle(theme.textTertiary)
                    }
                }
                .padding(.horizontal, WKTokens.Space.screenMarginX)
                .padding(.vertical, WKTokens.Space.lg)
            }
        }
        .sheet(isPresented: Binding(
            get: { appModel.showsSettings },
            set: { appModel.showsSettings = $0 }
        )) {
            SettingsView()
                .environment(appModel)
                .wkThemed()
                .liraSkin(appModel.selectedLiraSkin)
                .preferredColorScheme(appModel.appearancePreference.preferredColorScheme)
        }
    }

    private var companionIdentity: some View {
        AnyLayout(dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: WKTokens.Space.xs))
            : AnyLayout(HStackLayout(spacing: WKTokens.Space.sm))) {
            Text(appModel.companion.name)
                .font(.title2.bold())
                .foregroundStyle(theme.textPrimary)
            HStack(spacing: WKTokens.Space.xs) {
                WKIconView(icon: .bond, size: 18)
                Text("Bond \(appModel.companion.bondLevel)")
                    .font(.subheadline.weight(.semibold))
            }
            .foregroundStyle(theme.bondText)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Companion \(appModel.companion.name), Bond \(appModel.companion.bondLevel)")
        .accessibilityIdentifier("waykin.home.bondRow")
    }

    @ViewBuilder private var lastWalk: some View {
        if let memory = SharedWalk.recalledMemory(in: memoryRecords) {
            VStack(alignment: .leading, spacing: WKTokens.Space.xs) {
                Label("Last walk together", systemImage: "leaf")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(theme.guideText)
                Text(memory)
                    .font(.body)
                    .foregroundStyle(theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("waykin.memory.latest")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(WKTokens.Space.md)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 18))
        } else {
            Text("A few steps together can become a memory.")
                .font(.body)
                .multilineTextAlignment(.center)
                .foregroundStyle(theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("waykin.memory.emptyInvite")
        }
    }

    /// Inline real-walk CTA feedback (#126) — state lives on the button, not a missed status line.
    private var realWalkButtonTitle: String {
        switch appModel.realWalkState {
        case .requestingPermission:
            return "Allow Location…"
        case .active, .paused:
            return "Walk in Progress"
        case .ending:
            return "Ending Walk…"
        case .failed:
            return "Try Walk Again"
        case .idle, .completed:
            return "Begin Walk"
        }
    }

    private var realWalkButtonDisabled: Bool { !appModel.canStartWalk }
}

struct SettingsView: View {
    @Environment(WaykinAppModel.self) private var appModel
    @Environment(\.wkTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Appearance") {
                    ForEach(AppearancePreference.allCases) { preference in
                        Button {
                            appModel.appearancePreference = preference
                        } label: {
                            HStack {
                                Text(preference.displayName)
                                    .foregroundStyle(theme.textPrimary)
                                Spacer()
                                if appModel.appearancePreference == preference {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(theme.guide)
                                }
                            }
                            .frame(minHeight: WKTokens.Space.minTouch)
                        }
                        .accessibilityIdentifier("waykin.settings.appearance.\(preference.rawValue)")
                    }
                }

                Section("Form") {
                    Text(appModel.selectedLiraSkin.displayName)
                        .foregroundStyle(theme.textSecondary)
                    Text("Change Lira’s form on Home. Cosmetics only.")
                        .font(.caption)
                        .foregroundStyle(theme.textTertiary)
                }

                // Minimal settings surface from CANDIDATE_v0.2 checklist G
                Section("Comfort") {
                    HStack(spacing: WKTokens.Space.sm) {
                        WKIconView(icon: .motion, size: 18)
                            .foregroundStyle(theme.textSecondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Reduce Motion")
                                .foregroundStyle(theme.textPrimary)
                            Text(reduceMotion
                                 ? "On — system preference. Ambient loops pause."
                                 : "Off — follows system Settings → Accessibility.")
                                .font(.caption)
                                .foregroundStyle(theme.textTertiary)
                        }
                    }
                    .frame(minHeight: WKTokens.Space.minTouch)
                    .accessibilityIdentifier("waykin.settings.reduceMotion")

                    HStack(spacing: WKTokens.Space.sm) {
                        WKIconView(icon: .audio, size: 18)
                            .foregroundStyle(theme.textSecondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Audio")
                                .foregroundStyle(theme.textPrimary)
                            Text("Cues follow the walk. Mute via device volume or silent switch.")
                                .font(.caption)
                                .foregroundStyle(theme.textTertiary)
                        }
                    }
                    .frame(minHeight: WKTokens.Space.minTouch)
                    .accessibilityIdentifier("waykin.settings.audio")

                    HStack(spacing: WKTokens.Space.sm) {
                        WKIconView(icon: .haptics, size: 18)
                            .foregroundStyle(theme.textSecondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Haptics")
                                .foregroundStyle(theme.textPrimary)
                            Text("Uses system haptics when available. No extra intensity control yet.")
                                .font(.caption)
                                .foregroundStyle(theme.textTertiary)
                        }
                    }
                    .frame(minHeight: WKTokens.Space.minTouch)
                    .accessibilityIdentifier("waykin.settings.haptics")
                }

                Section("Legal") {
                    NavigationLink {
                        LegalListView()
                    } label: {
                        HStack {
                            WKIconView(icon: .permissionRequired, size: 18)
                                .foregroundStyle(theme.textSecondary)
                            Text("Privacy, Terms, Safety, Notices")
                                .foregroundStyle(theme.textPrimary)
                        }
                        .frame(minHeight: WKTokens.Space.minTouch)
                    }
                    .accessibilityIdentifier("waykin.settings.legal")

                    Button {
                        appModel.resetOnboardingForTesting()
                        // Allow re-show: clear flag so fullScreenCover presents again after dismiss settings.
                        dismiss()
                    } label: {
                        Text("Replay safety & onboarding")
                            .foregroundStyle(theme.guideText)
                            .frame(minHeight: WKTokens.Space.minTouch)
                    }
                    .accessibilityIdentifier("waykin.settings.replayOnboarding")
                }

                // D2: local field-test receipt status + optional share (privacy-filtered JSON).
                Section("Field-test receipts") {
                    HStack {
                        Text("Latest receipt")
                            .foregroundStyle(theme.textPrimary)
                        Spacer()
                        Text(latestReceiptStatusLabel)
                            .foregroundStyle(theme.textSecondary)
                            .accessibilityIdentifier("waykin.settings.receipt.status")
                    }
                    .frame(minHeight: WKTokens.Space.minTouch)

                    if let receipt = appModel.latestFieldTestReceipt {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Mode: \(receipt.mode.rawValue) · \(receipt.outcome.rawValue)")
                                .font(.caption)
                                .foregroundStyle(theme.textTertiary)
                            Text("AR opened: \(receipt.summary.arPresentation.arSessionOpened ? "yes" : "no")")
                                .font(.caption)
                                .foregroundStyle(theme.textTertiary)
                            if let lod = receipt.summary.arPresentation.finalLODDescription {
                                Text("LOD: \(lod)")
                                    .font(.caption2)
                                    .foregroundStyle(theme.textTertiary)
                                    .lineLimit(2)
                            }
                            Text(
                                "Map pts: \(receipt.summary.mapPresentation.tracePointCount) · planned \(receipt.summary.mapPresentation.plannedRouteStatus ?? "—")"
                            )
                            .font(.caption2)
                            .foregroundStyle(theme.textTertiary)
                            Text(
                                "Persist: \(receipt.summary.persistenceOperator.availability ?? "—") · \(receipt.summary.persistenceOperator.recoveryAction ?? "—")"
                            )
                            .font(.caption2)
                            .foregroundStyle(theme.textTertiary)
                        }
                        .accessibilityIdentifier("waykin.settings.receipt.detail")
                    }

                    Text("Store: \(appModel.persistenceMode) · recovery \(appModel.persistenceRecoveryAction)")
                        .font(.caption2)
                        .foregroundStyle(theme.textTertiary)
                        .accessibilityIdentifier("waykin.settings.persistence.operator")

                    Button {
                        appModel.refreshLatestFieldTestReceiptFromStore()
                    } label: {
                        Text("Refresh from disk")
                            .foregroundStyle(theme.guideText)
                            .frame(minHeight: WKTokens.Space.minTouch)
                    }
                    .accessibilityIdentifier("waykin.settings.receipt.refresh")

                    if let url = appModel.latestFieldTestReceiptURL,
                       FileManager.default.fileExists(atPath: url.path) {
                        ShareLink(item: url) {
                            Text("Share latest receipt JSON")
                                .frame(minHeight: WKTokens.Space.minTouch)
                        }
                        .accessibilityIdentifier("waykin.settings.receipt.share")
                    }

                    Text("Receipts stay on this device (max 20). They omit GPS coordinates. Timestamps can reveal when you walked.")
                        .font(.caption)
                        .foregroundStyle(theme.textTertiary)
                }

                Section {
                    Text("Day and night use Echo WK_TOKENS_v0.2 (not a simple invert). Outdoor glare still needs a device walk (#41).")
                        .font(.caption)
                        .foregroundStyle(theme.textTertiary)
                    if OperatorDebugFeature.isEnabled {
                        Text("Operator strip is on (DEBUG build or -WAYKIN_OPERATOR_DEBUG).")
                            .font(.caption2)
                            .foregroundStyle(theme.textTertiary)
                            .accessibilityIdentifier("waykin.settings.operatorDebug")
                    }
                }
            }
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("waykin.settings.done")
                }
            }
            .onAppear {
                appModel.refreshLatestFieldTestReceiptFromStore()
            }
        }
    }

    private var latestReceiptStatusLabel: String {
        if appModel.fieldTestReceiptError != nil {
            return "Error"
        }
        if let url = appModel.latestFieldTestReceiptURL,
           FileManager.default.fileExists(atPath: url.path) {
            return "Written"
        }
        if appModel.latestFieldTestReceipt != nil {
            return "In memory"
        }
        return "Missing"
    }
}

struct ActiveSessionView: View {
    @Environment(WaykinAppModel.self) private var appModel
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.wkTheme) private var theme
    @State private var showsARCompanion = false
    @State private var showsFullMap = false
    let scenario: DemoScenarioID

    var body: some View {
        // Live real walks: refresh HUD ~1 Hz so elapsed advances smoothly (#128).
        // Demo ticks still drive demo elapsed via model mutations.
        Group {
            if appModel.isLiveSessionActive && appModel.realWalkState == .active {
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    sessionContent
                }
            } else {
                sessionContent
            }
        }
    }

    /// D3: compact operator strip — not product chrome; DEBUG / launch flag only.
    @ViewBuilder
    private func operatorDebugStrip(presentation: CompanionPresencePresentation) -> some View {
        let planned: String = {
            switch appModel.plannedWalkRoute.status {
            case .none: return "none"
            case .searching: return "searching"
            case .ready: return "ready"
            case .failed: return "failed"
            }
        }()
        VStack(alignment: .leading, spacing: 4) {
            Text("Operator")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(theme.textTertiary)
            Text("Path: \(presentation.pathRelation.rawValue) · pressure \(String(format: "%.2f", presentation.pathIntegrityPressure))")
            Text("GPS: \(appModel.liveAcceptedCount) ok / \(appModel.liveRejectedCount) rej · last \(appModel.lastOperatorMovementDisposition)")
            Text("Audio: \(appModel.lastOperatorAudioCueKind)")
            Text("Map: \(appModel.walkPathTrace.count) pts · planned=\(planned)")
            Text("Persist: \(appModel.persistenceMode) · \(appModel.persistenceRecoveryAction)")
            if appModel.sessionARPresentationSummary.arSessionOpened {
                Text("AR LOD: \(appModel.sessionARPresentationSummary.finalLODDescription ?? "—")")
                Text("AR cont: \(appModel.sessionARPresentationSummary.finalContinuityNote ?? "—")")
            } else {
                Text("AR: not opened this session")
            }
        }
        .font(.caption2.monospaced())
        .foregroundStyle(theme.textTertiary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(theme.surface.opacity(0.6))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityIdentifier("waykin.session.operatorStrip")
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Operator diagnostics")
    }

    private var sessionContent: some View {
        let presentation = appModel.activePresencePresentation

        let chrome = WKSessionChromeState.resolve(
            behavior: presentation.behavior,
            pursuit: presentation.pursuitState,
            isPaused: presentation.isPaused,
            isOpening: presentation.isOpening,
            pathRelation: presentation.pathRelation,
            gpsProblem: appModel.isLiveSessionActive
                && GPSSignalPresentation(state: appModel.liveSignalState).isProblem
        )

        return ZStack {
            CompanionPresenceStyle.background(for: presentation.pressureIntensity, theme: theme)
                .ignoresSafeArea()

            ScrollView {
                VStack(spacing: CompanionPresenceStyle.sectionSpacing) {
                    if appModel.demoController.isRunning {
                        Text("Demo Walk · Simulated movement")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(theme.guideText)
                            .accessibilityIdentifier("waykin.session.source")
                    }
                    // Single state channel: chip only (no duplicate giant label)
                    HStack {
                        WKStateChip(state: chrome)
                            .accessibilityIdentifier("waykin.session.stateDisplay")
                        Spacer()
                        relationChip(for: presentation)
                    }
                    .accessibilityIdentifier("waykin.session.chromeRow")

                    CompanionPresenceView(presentation: presentation)
                        .liraSkin(appModel.selectedLiraSkin)

                    // #126: Pause/End in thumb zone; End calm/neutral never alarm red.
                    AnyLayout(dynamicTypeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(spacing: WKTokens.Space.md))
                        : AnyLayout(HStackLayout(spacing: WKTokens.Space.md))) {
                        if presentation.isPaused {
                            Button {
                                appModel.isLiveSessionActive ? appModel.resumeRealSession() : appModel.resumeDemo()
                            } label: {
                                WKIconLabel(title: "Resume", icon: .resume)
                                    .frame(minWidth: WKTokens.Space.minTouch, minHeight: WKTokens.Space.minTouch)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(theme.guide)
                            .accessibilityLabel("Resume walk")
                            .accessibilitySortPriority(2)
                            .accessibilityIdentifier("waykin.session.resume")
                        } else {
                            Button {
                                appModel.isLiveSessionActive ? appModel.pauseRealSession() : appModel.pauseDemo()
                            } label: {
                                WKIconLabel(title: "Pause", icon: .pause)
                                    .frame(minWidth: WKTokens.Space.minTouch, minHeight: WKTokens.Space.minTouch)
                            }
                            .buttonStyle(.bordered)
                            .tint(chrome == .safetyPause ? theme.safetyPause : theme.pause)
                            .accessibilityLabel("Pause walk")
                            .accessibilitySortPriority(2)
                            .accessibilityIdentifier("waykin.session.pause")
                        }

                        Button {
                            appModel.isLiveSessionActive ? appModel.endRealSession() : appModel.endDemo()
                        } label: {
                            WKIconLabel(title: "End", icon: .stop)
                                .frame(minWidth: WKTokens.Space.minTouch, minHeight: WKTokens.Space.minTouch)
                        }
                        .buttonStyle(.bordered)
                        .tint(theme.textSecondary)
                        .accessibilityLabel("End walk")
                        .accessibilitySortPriority(1.9)
                        .accessibilityIdentifier("waykin.session.end")

                        Button {
                            showsARCompanion = true
                        } label: {
                            WKIconLabel(title: "AR", icon: .companion)
                                .frame(minWidth: WKTokens.Space.minTouch, minHeight: WKTokens.Space.minTouch)
                        }
                        .buttonStyle(.bordered)
                        .tint(theme.guideText)
                        .accessibilityLabel("Open AR companion")
                        .accessibilitySortPriority(1.8)
                        .accessibilityIdentifier("waykin.session.openARCompanion")
                    }
                    .frame(maxWidth: .infinity)

                    if appModel.demoController.isRunning {
                        AnyLayout(dynamicTypeSize.isAccessibilitySize
                            ? AnyLayout(VStackLayout(spacing: WKTokens.Space.md))
                            : AnyLayout(HStackLayout(spacing: WKTokens.Space.md))) {
                            Button("Next moment") { appModel.advanceDemo() }
                                .accessibilityIdentifier("waykin.session.nextMoment")
                            Button("Run to End") { appModel.runDemoToEnd() }
                                .accessibilityIdentifier("waykin.session.runToEnd")
                        }
                        .buttonStyle(.bordered)
                        .tint(theme.guideText)
                        .controlSize(.large)
                        .disabled(!appModel.demoController.canAdvance)
                        .accessibilitySortPriority(1)
                    } else {
                        let signal = GPSSignalPresentation(state: appModel.liveSignalState)
                        SessionStatusChip(
                            title: signal.label,
                            wkIcon: signal.isProblem ? .trackingLoss : .location,
                            tone: signal.isProblem ? .caution : .calm,
                            accessibilityLabelText: "GPS status",
                            accessibilityValueText: signal.accessibilityValue,
                            accessibilityIdentifier: "waykin.session.liveSignal"
                        )
                        .accessibilitySortPriority(1)
                    }

                    CompactSessionMap(
                        latitude: presentation.latitude,
                        longitude: presentation.longitude,
                        trace: appModel.walkPathTrace,
                        plannedRoute: appModel.plannedWalkRoute,
                        onOpenFullMap: { showsFullMap = true }
                    )

                    if OperatorDebugFeature.isEnabled {
                        operatorDebugStrip(presentation: presentation)
                    }
                }
                .padding(.horizontal, CompanionPresenceStyle.horizontalPadding)
                .padding(.vertical, 12)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(appModel.demoController.isRunning || appModel.isLiveSessionActive)
        .toolbar(.hidden, for: .navigationBar)
        .onChange(of: appModel.realWalkState) { _, state in
            if state == .failed {
                showsARCompanion = false
                showsFullMap = false
            }
        }
        // #126: full-screen cover, not swipe-dismissible sheet over Pause/End.
        .fullScreenCover(isPresented: $showsARCompanion) {
            CanonicalARSessionView(
                appModel: appModel,
                liraSkin: appModel.selectedLiraSkin,
                escortMode: appModel.liraEscortMode,
                isPreview: appModel.demoController.isRunning,
                isPaused: appModel.activePresencePresentation.isPaused,
                onPause: {
                    appModel.isLiveSessionActive ? appModel.pauseRealSession() : appModel.pauseDemo()
                },
                onResume: {
                    appModel.isLiveSessionActive ? appModel.resumeRealSession() : appModel.resumeDemo()
                },
                onEnd: {
                    showsARCompanion = false
                    appModel.isLiveSessionActive ? appModel.endRealSession() : appModel.endDemo()
                }
            )
            .interactiveDismissDisabled()
        }
        // #155: full interactive map + create walking route.
        .fullScreenCover(isPresented: $showsFullMap) {
            SessionMapFullView(
                latitude: appModel.activePresencePresentation.latitude,
                longitude: appModel.activePresencePresentation.longitude,
                trace: appModel.walkPathTrace,
                plannedRoute: Binding(
                    get: { appModel.plannedWalkRoute },
                    set: { appModel.plannedWalkRoute = $0 }
                ),
                planner: appModel.walkRoutePlanner,
                onDismiss: { showsFullMap = false }
            )
            .wkThemed()
            .preferredColorScheme(appModel.appearancePreference.preferredColorScheme)
        }
    }

    @ViewBuilder
    private func relationChip(for presentation: CompanionPresencePresentation) -> some View {
        let (title, icon): (String, WKIcon) = {
            if presentation.pursuitState == .close || presentation.pursuitState == .approaching {
                return ("PRESSURE", .companionBehind)
            }
            switch presentation.pathRelation {
            case .onPath, .recovered: return ("NEAR", .companion)
            case .strained, .offPath: return ("BEHIND", .companionBehind)
            case .establishing:
                switch presentation.behavior {
                case .lead: return ("AHEAD", .companionAhead)
                default: return ("NEAR", .companion)
                }
            }
        }()
        SessionStatusChip(
            title: title,
            wkIcon: icon,
            tone: title == "PRESSURE" ? .emphasis : .calm,
            accessibilityLabelText: "Companion relation",
            accessibilityValueText: title,
            accessibilityIdentifier: "waykin.session.relationChip"
        )
    }
}

// MARK: - Session selection + prep (Stage 6)

struct SessionSelectionView: View {
    @Environment(WaykinAppModel.self) private var appModel
    @Environment(\.wkTheme) private var theme

    var body: some View {
        ZStack {
            theme.background.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: WKTokens.Space.lg) {
                    Text("Choose a path")
                        .font(WKTokens.TypeScale.title)
                        .foregroundStyle(theme.textPrimary)
                        .accessibilityIdentifier("waykin.sessionSelect.screen")

                    Text("Choose how you’d like Lira to walk with you. Every path builds the same Bond.")
                        .font(.callout)
                        .foregroundStyle(theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)

                    // Featured: Trail (asymmetric — not three equal tiles)
                    modeButton(mode: .trail, prominence: .featured)

                    Text("More ways to walk")
                        .font(WKTokens.TypeScale.caption)
                        .foregroundStyle(theme.textTertiary)
                        .padding(.top, WKTokens.Space.xs)
                        .accessibilityAddTraits(.isHeader)

                    VStack(spacing: WKTokens.Space.sm) {
                        ForEach(WalkMode.secondaryModes) { mode in
                            modeButton(mode: mode, prominence: .secondary)
                        }
                    }
                }
                .padding(.horizontal, WKTokens.Space.screenMarginX)
                .padding(.vertical, WKTokens.Space.lg)
            }
        }
        .navigationTitle("Session")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func modeButton(mode: WalkMode, prominence: WalkModeCard.Prominence) -> some View {
        Button {
            appModel.selectedWalkMode = mode
            appModel.path.append(AppRoute.prepare(mode))
        } label: {
            WalkModeCard(
                mode: mode,
                selected: appModel.selectedWalkMode == mode,
                prominence: prominence
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("waykin.sessionSelect.mode.\(mode.rawValue)")
    }
}

struct WalkModeCard: View {
    enum Prominence {
        case featured
        case secondary
    }

    let mode: WalkMode
    var selected: Bool
    var prominence: Prominence = .featured
    @Environment(\.wkTheme) private var theme

    var body: some View {
        Group {
            switch prominence {
            case .featured:
                featuredBody
            case .secondary:
                secondaryBody
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: WKTokens.Radius.medium, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: WKTokens.Radius.medium, style: .continuous)
                .stroke(
                    selected ? mode.accent(in: theme) : theme.textTertiary.opacity(prominence == .featured ? 0.25 : 0.15),
                    lineWidth: selected ? 1.5 : 1
                )
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(mode.title). \(mode.emotionalLine)")
    }

    private var featuredBody: some View {
        VStack(alignment: .leading, spacing: WKTokens.Space.sm) {
            HStack(alignment: .firstTextBaseline, spacing: WKTokens.Space.sm) {
                WKIconView(icon: mode.icon, size: 22)
                    .foregroundStyle(mode.accent(in: theme))
                Text(mode.title)
                    .font(WKTokens.TypeScale.title)
                    .foregroundStyle(theme.textPrimary)
                Spacer(minLength: 0)
                Text("Primary")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(theme.guideText)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(theme.guide.opacity(0.12))
                    .clipShape(Capsule(style: .continuous))
            }
            Text(mode.emotionalLine)
                .font(.subheadline)
                .foregroundStyle(theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(WKTokens.Space.lg)
    }

    private var secondaryBody: some View {
        VStack(alignment: .leading, spacing: WKTokens.Space.xs) {
            HStack(spacing: WKTokens.Space.sm) {
                WKIconView(icon: mode.icon, size: 18)
                    .foregroundStyle(mode.accent(in: theme))
                Text(mode.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.textPrimary)
                Spacer(minLength: 0)
            }
            Text(mode.emotionalLine)
                .font(.caption)
                .foregroundStyle(theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if let note = mode.protectiveFootnote {
                Text(note)
                    .font(.caption2)
                    .foregroundStyle(theme.hunter)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("waykin.sessionSelect.huntFootnote")
            }
        }
        .padding(.horizontal, WKTokens.Space.md)
        .padding(.vertical, WKTokens.Space.sm + 2)
    }
}

struct PreparationView: View {
    let mode: WalkMode
    @Environment(WaykinAppModel.self) private var appModel
    @Environment(\.wkTheme) private var theme

    /// Lead / follow switch for this walk.
    private var escortToggle: some View {
        @Bindable var model = appModel
        return Toggle(isOn: Binding(
            get: { model.liraEscortMode == .lead },
            set: { model.liraEscortMode = $0 ? .lead : .follow }
        )) {
            HStack(spacing: WKTokens.Space.sm) {
                WKIconView(icon: model.liraEscortMode.icon, size: 18)
                    .foregroundStyle(mode.accent(in: theme))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.liraEscortMode.title)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(theme.textPrimary)
                    Text(model.liraEscortMode.detail)
                        .font(.caption)
                        .foregroundStyle(theme.textSecondary)
                }
            }
        }
        .tint(mode.accent(in: theme))
        .frame(minHeight: WKTokens.Space.minTouch)
        .accessibilityIdentifier("waykin.prepare.escortMode")
        .accessibilityValue(model.liraEscortMode.rawValue)
    }

    var body: some View {
        ZStack {
            theme.background.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: WKTokens.Space.lg) {
                    HStack(spacing: WKTokens.Space.sm) {
                        WKIconView(icon: mode.icon, size: 28)
                            .foregroundStyle(mode.accent(in: theme))
                            .accessibilityHidden(true)
                        Text(mode.prepHeadline)
                            .font(WKTokens.TypeScale.title)
                            .foregroundStyle(theme.textPrimary)
                            .multilineTextAlignment(.leading)
                            .accessibilityIdentifier("waykin.prepare.screen")
                    }
                    Text(mode.prepBody)
                        .font(.callout)
                        .foregroundStyle(theme.textSecondary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    if let note = mode.protectiveFootnote {
                        Text(note)
                            .font(.caption)
                            .foregroundStyle(theme.hunter)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: WKTokens.Space.md)

                    // Lead vs follow is a genuine taste call — leading feels like being
                    // guided, following feels like company — so it is chosen per walk.
                    escortToggle

                    Text("Location measures your walk. Open AR when you choose, or stay with Lira on screen and in sound.")
                        .font(.callout)
                        .foregroundStyle(theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if appModel.realWalkState == .failed || appModel.realWalkState == .requestingPermission {
                        Label(appModel.demoMessage, systemImage: "location.circle")
                            .foregroundStyle(theme.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("waykin.prepare.locationStatus")
                    }

                    Button {
                        appModel.selectedWalkMode = mode
                        appModel.startRealCompanionWalk()
                    } label: {
                        WKIconLabel(title: "Begin \(mode.title)", icon: .beginSession)
                            .frame(maxWidth: .infinity, minHeight: 56)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(mode.accent(in: theme))
                    .disabled(!appModel.canStartWalk)
                    .accessibilityIdentifier("waykin.prepare.beginReal")

                    Button {
                        appModel.selectedWalkMode = mode
                        appModel.startDemo(mode.demoScenario)
                    } label: {
                        Text("Try a Demo Walk")
                            .frame(maxWidth: .infinity, minHeight: WKTokens.Space.minTouch)
                    }
                    .buttonStyle(.bordered)
                    .tint(theme.guide)
                    .disabled(!appModel.canStartWalk)
                    .accessibilityIdentifier("waykin.prepare.beginDemo")
                }
            }
            .padding(.horizontal, WKTokens.Space.screenMarginX)
            .padding(.vertical, WKTokens.Space.lg)
        }
        .onDisappear { appModel.cancelPermissionRequest() }
        .navigationTitle(mode.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct SanctuaryView: View {
    @Environment(WaykinAppModel.self) private var appModel
    @Environment(\.wkTheme) private var theme

    var body: some View {
        ZStack {
            theme.sanctuary.opacity(0.25).ignoresSafeArea()
            theme.backgroundWarm.opacity(0.9).ignoresSafeArea()
            VStack(alignment: .leading, spacing: WKTokens.Space.lg) {
                HStack(spacing: WKTokens.Space.sm) {
                    WKIconView(icon: .sanctuary, size: 28)
                        .foregroundStyle(theme.sanctuaryText)
                    Text("The path can wait.")
                        .font(WKTokens.TypeScale.title)
                        .foregroundStyle(theme.textPrimary)
                        .multilineTextAlignment(.leading)
                        .accessibilityIdentifier("waykin.sanctuary.screen")
                }
                Text("Stopping is protective, never a failure. Resume when ready, or continue to your summary.")
                    .font(.callout)
                    .foregroundStyle(theme.textSecondary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                LiraSessionFigure(presentation: appModel.homePresencePresentation)
                    .frame(maxHeight: 140)
                    .frame(maxWidth: .infinity)
                    .liraSkin(appModel.selectedLiraSkin)
                Spacer(minLength: 0)
                if let summary = appModel.lastSummary {
                    Button {
                        appModel.path.append(AppRoute.summary(summary.id))
                    } label: {
                        Text("Continue to summary")
                            .frame(maxWidth: .infinity, minHeight: 56)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(theme.guide)
                    .accessibilityIdentifier("waykin.sanctuary.continue")
                }
                Button("Back to Home") { appModel.returnHome() }
                    .frame(minHeight: WKTokens.Space.minTouch)
                    .foregroundStyle(theme.guideText)
                    .accessibilityIdentifier("waykin.sanctuary.home")
            }
            .padding(WKTokens.Space.screenMarginX)
        }
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct BondUpdateView: View {
    let summary: SessionSummary
    @Environment(WaykinAppModel.self) private var appModel
    @Environment(\.wkTheme) private var theme

    var body: some View {
        ZStack {
            theme.backgroundWarm.ignoresSafeArea()
            VStack(alignment: .leading, spacing: WKTokens.Space.lg) {
                Text(bondHeadline)
                    .font(WKTokens.TypeScale.title)
                    .foregroundStyle(theme.bondText)
                    .multilineTextAlignment(.leading)
                    .accessibilityIdentifier("waykin.bondUpdate.headline")
                HStack(spacing: WKTokens.Space.md) {
                    WKBondOrbitalRing(bondLevel: appModel.companion.bondLevel, size: 88)
                    Text("Each saved walk adds one point to your Bond.")
                        .font(.callout)
                        .foregroundStyle(theme.textSecondary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !appModel.lastClosingPhrase.isEmpty {
                    Text(appModel.lastClosingPhrase)
                        .font(.headline)
                        .foregroundStyle(theme.textPrimary)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Button("Back to Home") { appModel.returnHome() }
                    .buttonStyle(.borderedProminent)
                    .tint(theme.bond)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .accessibilityIdentifier("waykin.bondUpdate.home")
            }
            .padding(WKTokens.Space.screenMarginX)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("waykin.bondUpdate.screen")
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    private var bondHeadline: String {
        let d = summary.bondDelta
        if d > 0 { return "Bond deepened +\(d)" }
        if d < 0 { return "Bond eased \(d)" }
        return "Bond held"
    }
}

struct SessionSummaryView: View {
    let summary: SessionSummary
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(WaykinAppModel.self) private var appModel
    @Environment(\.wkTheme) private var theme

    var body: some View {
        ZStack {
            theme.backgroundWarm.ignoresSafeArea()
            ScrollView {
                VStack(spacing: WKTokens.Space.lg) {
                    Text(appModel.walkEnding == .preview ? "Demo Walk" : "Your walk with Lira")
                        .font(WKTokens.TypeScale.title)
                        .foregroundStyle(theme.textPrimary)
                        .accessibilityIdentifier("waykin.summary.screen")

                    // Mode framing — title case, no ALLCAPS eyebrow
                    HStack(spacing: WKTokens.Space.sm) {
                        WKIconView(icon: appModel.selectedWalkMode.icon, size: 18)
                        Text(appModel.selectedWalkMode.title)
                            .font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(theme.textSecondary)
                    .accessibilityIdentifier("waykin.summary.mode")

                    // The live celebration expands past its layout bounds. Keep
                    // the pulsing 176 pt orbit inside the 160 pt summary slot.
                    let portrait = summaryPresencePresentation
                    LiraSessionFigure(presentation: portrait)
                        .scaleEffect(min(1, 0.85 / portrait.presenceScale))
                        .frame(height: 160)
                        .liraSkin(appModel.selectedLiraSkin)
                        .accessibilityIdentifier("waykin.summary.lira")

                    Text(summary.memory.text)
                        .font(.title3.weight(.medium))
                        .foregroundStyle(theme.textPrimary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("waykin.summary.memory")

                    if let ending = appModel.walkEnding {
                        Text(ending.message)
                            .font(.callout)
                            .foregroundStyle(theme.textSecondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("waykin.summary.saveStatus")
                    }
                    if appModel.walkEnding == .saved {
                        AnyLayout(dynamicTypeSize.isAccessibilitySize
                            ? AnyLayout(VStackLayout(spacing: WKTokens.Space.sm))
                            : AnyLayout(HStackLayout(spacing: WKTokens.Space.md))) {
                            WKBondOrbitalRing(bondLevel: appModel.companion.bondLevel, size: 52)
                            Text(bondDeltaText)
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(theme.bondText)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("Bond change")
                        .accessibilityValue(bondDeltaText)
                        .accessibilityIdentifier("waykin.summary.bondDelta")
                    }
                    if !appModel.lastClosingPhrase.isEmpty && appModel.walkEnding != .unsaved {
                        Text(appModel.lastClosingPhrase)
                            .font(.callout)
                            .foregroundStyle(theme.bondText)
                            .multilineTextAlignment(.center)
                            .accessibilityIdentifier("waykin.session.closing")
                    }

                    AnyLayout(dynamicTypeSize.isAccessibilitySize
                        ? AnyLayout(VStackLayout(spacing: WKTokens.Space.md))
                        : AnyLayout(HStackLayout(spacing: 24))) {
                        summaryMetric(
                            value: elapsedSummaryText,
                            label: "Time",
                            identifier: "waykin.summary.elapsed"
                        )
                        summaryMetric(
                            value: distanceSummaryText,
                            label: "Distance",
                            identifier: "waykin.summary.distance"
                        )
                    }
                    .accessibilityIdentifier("waykin.summary.stats")

                    if appModel.walkEnding != .noMovement, let pathLine = summary.pathPresentationLine {
                        Text(pathLine)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(theme.guideText)
                            .multilineTextAlignment(.center)
                            .accessibilityIdentifier("waykin.summary.path")
                    }
                    if let cadenceLine = summary.cadencePresentationLine {
                        Text(cadenceLine)
                            .font(.caption)
                            .foregroundStyle(theme.textTertiary)
                            .multilineTextAlignment(.center)
                            .accessibilityIdentifier("waykin.summary.cadence")
                    }
                    if OperatorDebugFeature.showsTestDiagnostics {
                        Text(appModel.walkEnding == .saved ? "WRITTEN" : "MISSING")
                            .accessibilityIdentifier("waykin.summary.memoryWrite")
                        Text(appModel.latestFieldTestReceiptURL.map {
                            FileManager.default.fileExists(atPath: $0.path) ? "WRITTEN" : "MISSING"
                        } ?? "MISSING")
                        .accessibilityIdentifier("waykin.summary.receiptWrite")
                    }

                    if appModel.walkEnding == .saved {
                        Button {
                            appModel.path.append(AppRoute.bondUpdate(summary.id))
                        } label: {
                            WKIconLabel(title: "Bond update", icon: .bond)
                                .foregroundStyle(WKTokens.Day.textPrimary)
                                .frame(maxWidth: .infinity, minHeight: 56)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(theme.bond)
                        .accessibilityIdentifier("waykin.summary.bondUpdate")
                    }

                    Button {
                        appModel.path.append(AppRoute.sanctuary)
                    } label: {
                        WKIconLabel(title: "Sanctuary", icon: .sanctuary)
                            .foregroundStyle(theme.textPrimary)
                            .frame(maxWidth: .infinity, minHeight: WKTokens.Space.minTouch)
                    }
                    .buttonStyle(.bordered)
                    .tint(theme.sanctuaryText)
                    .accessibilityIdentifier("waykin.summary.sanctuary")

                    Button("Back to Home") { appModel.returnHome() }
                        .frame(minHeight: WKTokens.Space.minTouch)
                        .foregroundStyle(theme.guideText)
                        .accessibilityIdentifier("waykin.summary.home")
                }
                .padding(WKTokens.Space.screenMarginX)
            }
        }
        .onChange(of: summary.bondDelta, initial: true) { _, _ in
            appModel.playBondMilestone(for: summary)
        }
    }

    private var bondDeltaText: String {
        let delta = summary.bondDelta
        if delta > 0 { return "Bond +\(delta)" }
        if delta < 0 { return "Bond \(delta)" }
        return "Bond held"
    }

    private var elapsedSummaryText: String {
        let total = max(0, Int(summary.duration.rounded()))
        let minutes = total / 60
        let seconds = total % 60
        return String(format: "%d:%02d", minutes, seconds)
    }

    private var distanceSummaryText: String {
        let meters = max(0, Int(summary.distanceMeters.rounded()))
        return "\(meters) m"
    }

    /// Settled presence for summary art (#148) — celebrate lean when bond grew.
    private var summaryPresencePresentation: CompanionPresencePresentation {
        CompanionPresencePresentation(
            companionName: appModel.companion.name,
            bondLevel: appModel.companion.bondLevel,
            behavior: summary.bondDelta > 0 ? .celebrate : .rest,
            pursuitState: .inactive,
            eventKind: summary.bondDelta > 0 ? .bondMoment : .quietInterval,
            audioCueKind: nil,
            elapsedSeconds: summary.duration,
            distanceMeters: summary.distanceMeters,
            isPaused: false,
            isOpening: false,
            latitude: nil,
            longitude: nil,
            pathRelation: PathRelation(rawValue: summary.pathRelation ?? "") ?? .onPath,
            pathIntegrityPressure: 0,
            energyHint: 0
        )
    }

    private func summaryMetric(value: String, label: String, identifier: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.title2.monospacedDigit().bold())
                .foregroundStyle(theme.textPrimary)
            Text(label)
                .font(.caption)
                .foregroundStyle(theme.textSecondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(label)
        .accessibilityValue(value)
        .accessibilityIdentifier(identifier)
    }
}

// MARK: - Dedicated Memory Row for stable XCUI identity
struct MemoryRowView: View {
    let record: SessionMemoryRecord

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(record.text)
                .accessibilityIdentifier("waykin.memory.text.\(record.id.uuidString)")

            if let scenario = record.scenarioID {
                Text(scenario == SharedWalk.scenarioID ? "Walk with Lira" : "Earlier session")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(record.createdAt, style: .date)
                    .font(.caption)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("waykin.memory.item.\(record.id.uuidString)")
        .accessibilityValue(record.id.uuidString)
    }
}

// MARK: - Query-backed MemoryHistoryView (canonical source)
struct MemoryHistoryView: View {
    @Environment(WaykinAppModel.self) private var appModel
    @Query(sort: \SessionMemoryRecord.createdAt, order: .reverse)
    private var memoryRecords: [SessionMemoryRecord]

    private var queryState: String {
        memoryRecords.isEmpty ? "EMPTY" : "POPULATED"
    }

    var body: some View {
        VStack {
            Text("Memory History")
                .font(.title)
                .accessibilityIdentifier("waykin.memory.screen")

            if OperatorDebugFeature.showsTestDiagnostics {
                Text(String(memoryRecords.count))
                    .accessibilityIdentifier("waykin.persistence.queryMemoryCount")
                Text(memoryRecords.map { $0.id.uuidString }.joined(separator: ","))
                    .accessibilityIdentifier("waykin.persistence.queryMemoryIDs")
                Text(queryState)
                    .accessibilityIdentifier("waykin.memory.queryState")
                Text(appModel.persistenceStorePathHash)
                    .accessibilityIdentifier("waykin.persistence.storePathHash")
            }

            if memoryRecords.isEmpty {
                Text("No memories yet")
                    .accessibilityIdentifier("waykin.memory.empty")
            } else {
                List(memoryRecords) { rec in
                    MemoryRowView(record: rec)
                }
            }
        }
        .padding()
    }
}
