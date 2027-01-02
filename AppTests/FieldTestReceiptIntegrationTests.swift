import CoreLocation
import SwiftData
import WaykinCore
import XCTest
@testable import WaykinApp

@MainActor
final class FieldTestReceiptIntegrationTests: XCTestCase {
    func testDemoReceiptIsDeterministicAndDoesNotChangeGameplayOutcome() async throws {
        let enabledStore = ReceiptCaptureStore()
        let enabledClock = ReceiptTestClock(now: Date(timeIntervalSince1970: 1_000))
        let disabledClock = ReceiptTestClock(now: enabledClock.now)
        let enabledAudio = ReceiptAudioSpy()
        let disabledAudio = ReceiptAudioSpy()
        let enabled = try makeModel(clock: enabledClock, audio: enabledAudio, receiptStore: enabledStore)
        let disabled = try makeModel(clock: disabledClock, audio: disabledAudio, receiptStore: nil)

        enabled.startDemo(.calmDayWalk)
        disabled.startDemo(.calmDayWalk)
        XCTAssertEqual(enabled.activePresencePresentation.phrase, "Lira is listening.")
        XCTAssertEqual(disabled.activePresencePresentation.phrase, "Lira is listening.")
        enabled.runDemoToEnd()
        disabled.runDemoToEnd()
        enabledClock.now = enabledClock.now.addingTimeInterval(280)
        disabledClock.now = disabledClock.now.addingTimeInterval(280)
        enabled.endDemo()
        disabled.endDemo()
        await enabled.waitForPendingPersistence()
        await disabled.waitForPendingPersistence()

        XCTAssertEqual(enabled.lastSummary?.duration, disabled.lastSummary?.duration)
        XCTAssertEqual(enabled.lastSummary?.activeTime, disabled.lastSummary?.activeTime)
        XCTAssertEqual(enabled.lastSummary?.distanceMeters, disabled.lastSummary?.distanceMeters)
        XCTAssertEqual(enabled.lastSummary?.outcome, disabled.lastSummary?.outcome)
        XCTAssertEqual(enabled.lastSummary?.bondDelta, disabled.lastSummary?.bondDelta)
        XCTAssertEqual(enabled.lastSummary?.memory.text, disabled.lastSummary?.memory.text)
        XCTAssertEqual(enabled.persistenceMemoryCount, disabled.persistenceMemoryCount)
        XCTAssertEqual(enabledAudio.handledCues.map(\.kind), disabledAudio.handledCues.map(\.kind))

        let receipt = try XCTUnwrap(enabledStore.receipts.single)
        XCTAssertEqual(receipt.mode, .demo)
        XCTAssertEqual(receipt.outcome, .completed)
        XCTAssertEqual(receipt.persistence, .notAttempted)
        XCTAssertEqual(enabled.persistenceMemoryCount, 0)
        XCTAssertEqual(enabled.walkEnding, .preview)
        XCTAssertEqual(receipt.summary.bondDelta, 0)
        XCTAssertEqual(receipt.summary.durationSeconds, 280)
        XCTAssertEqual(receipt.summary.bondDelta, enabled.lastSummary?.bondDelta)
        XCTAssertFalse(receipt.summary.memoryWritten)
        XCTAssertEqual(
            receipt.timeline
                .filter { $0.category == .worldEventEmitted }
                .map(\.code),
            [
                WorldEventKind.companionObserves.rawValue,
                WorldEventKind.companionDrawsNear.rawValue,
                WorldEventKind.distantPresence.rawValue,
                WorldEventKind.pursuitBegins.rawValue,
                WorldEventKind.pursuitIntensifies.rawValue,
                WorldEventKind.pursuitFades.rawValue,
                WorldEventKind.bondMoment.rawValue
            ]
        )
        XCTAssertTrue(receipt.summary.worldEventCounts.values.allSatisfy { $0 == 1 })
        XCTAssertEqual(
            receipt.timeline
                .filter { $0.category == .audioCueRequested }
                .map(\.code),
            [
                AudioCueKind.quietShift.rawValue,
                AudioCueKind.companionNear.rawValue,
                AudioCueKind.distantFootsteps.rawValue,
                AudioCueKind.distantFootsteps.rawValue,
                AudioCueKind.pursuitPressure.rawValue,
                AudioCueKind.pursuitRelease.rawValue,
                AudioCueKind.bondMotif.rawValue
            ]
        )
        // Path-progress surfacing may append a privacy-safe path clause (v1.1 experience loop).
        XCTAssertEqual(
            enabled.lastSummary?.memory.text,
            "Lira watched the path, drew close when a distant presence appeared, and stayed beside you until it faded; the path held steady."
        )
        XCTAssertEqual(receipt.timeline.last?.category, .sessionCompleted)
        XCTAssertTrue(receipt.timeline.contains { $0.category == .audioLifecycleAction && $0.code == "stop" })
    }

    func testConcreteAudioDiagnosticsRelayIntoDemoReceiptWithoutChangingGameplay() async throws {
        let enabledStore = ReceiptCaptureStore()
        let enabledClock = ReceiptTestClock(now: Date(timeIntervalSince1970: 1_250))
        let disabledClock = ReceiptTestClock(now: enabledClock.now)
        let enabled = try makeModel(
            clock: enabledClock,
            audio: makeConcreteAudioPlayer(),
            receiptStore: enabledStore
        )
        let disabled = try makeModel(
            clock: disabledClock,
            audio: ReceiptAudioSpy(),
            receiptStore: nil
        )

        enabled.startDemo(.calmDayWalk)
        disabled.startDemo(.calmDayWalk)
        enabled.runDemoToEnd()
        disabled.runDemoToEnd()
        enabled.endDemo()
        disabled.endDemo()
        await enabled.waitForPendingPersistence()
        await disabled.waitForPendingPersistence()

        XCTAssertEqual(enabled.lastSummary?.duration, disabled.lastSummary?.duration)
        XCTAssertEqual(enabled.lastSummary?.activeTime, disabled.lastSummary?.activeTime)
        XCTAssertEqual(enabled.lastSummary?.distanceMeters, disabled.lastSummary?.distanceMeters)
        XCTAssertEqual(enabled.lastSummary?.outcome, disabled.lastSummary?.outcome)
        XCTAssertEqual(enabled.lastSummary?.bondDelta, disabled.lastSummary?.bondDelta)
        XCTAssertEqual(enabled.lastSummary?.memory.text, disabled.lastSummary?.memory.text)
        XCTAssertEqual(enabled.persistenceMemoryCount, disabled.persistenceMemoryCount)

        let receipt = try XCTUnwrap(enabledStore.receipts.single)
        let semanticCueKinds = receipt.timeline
            .filter { $0.category == .audioCueRequested }
            .map(\.code)
        let receivedCueKinds = receipt.timeline
            .filter { $0.category == .audioDiagnostic && $0.audioDiagnosticKind == .cueReceived }
            .compactMap { $0.audioCueKind?.rawValue }
        let acceptedCueKinds = receipt.timeline
            .filter { $0.category == .audioDiagnostic && $0.audioDiagnosticKind == .plannerAccepted }
            .compactMap { $0.audioCueKind?.rawValue }

        XCTAssertFalse(semanticCueKinds.isEmpty)
        XCTAssertEqual(receivedCueKinds, [AudioCueKind.quietShift.rawValue])
        XCTAssertTrue(acceptedCueKinds.isEmpty)
        XCTAssertEqual(receipt.summary.audioDiagnostics.cueReceiptCounts.values.reduce(0, +), semanticCueKinds.count)
        XCTAssertEqual(
            receipt.summary.audioDiagnostics.plannerAcceptedCueCounts.values.reduce(0, +),
            5
        )
        XCTAssertEqual(receipt.summary.audioDiagnostics.fadeCount, 1)
        XCTAssertEqual(
            receipt.timeline.filter { $0.category == .audioLifecycleAction && $0.code == "stop" }.count,
            1
        )
        XCTAssertEqual(
            receipt.timeline.filter { $0.category == .audioDiagnostic && $0.audioDiagnosticKind == .playbackFadeRequested }.count,
            1
        )
        XCTAssertEqual(
            receipt.timeline.filter { $0.category == .audioDiagnostic && $0.audioDiagnosticKind == .playbackStopRequested }.count,
            1
        )
        XCTAssertEqual(
            receipt.timeline.filter { $0.category == .audioDiagnostic && $0.audioDiagnosticKind == .playbackStopped }.count,
            0
        )
        XCTAssertEqual(enabledStore.receipts.count, 1)

        enabled.endDemo()
        await enabled.waitForPendingPersistence()
        XCTAssertEqual(enabledStore.receipts.count, 1)
        XCTAssertEqual(enabled.persistenceMemoryCount, 0)
    }

    func testDemoAndPhysicalPathsExposeTheSamePresenceContract() throws {
        let clock = ReceiptTestClock(now: Date(timeIntervalSince1970: 1_500))
        let demo = try makeModel(clock: clock, receiptStore: nil)
        let physical = try makeModel(
            clock: clock,
            provider: ReceiptLocationProvider(status: .authorizedWhenInUse),
            receiptStore: nil
        )

        demo.startDemo(.calmDayWalk)
        physical.startRealCompanionWalk()

        let demoPresence = demo.activePresencePresentation
        let physicalPresence = physical.activePresencePresentation
        XCTAssertEqual(demoPresence.companionName, physicalPresence.companionName)
        XCTAssertEqual(demoPresence.behavior.rawValue, physicalPresence.behavior.rawValue)
        XCTAssertEqual(demoPresence.pursuitState, physicalPresence.pursuitState)
        XCTAssertEqual(demoPresence.phrase, physicalPresence.phrase)
    }

    func testCachedFixesCannotEarnBondAcrossStartOrResume() async throws {
        let store = ReceiptCaptureStore()
        let clock = ReceiptTestClock(now: Date(timeIntervalSince1970: 2_000))
        let provider = ReceiptLocationProvider(status: .authorizedWhenInUse)
        let model = try makeModel(clock: clock, provider: provider, receiptStore: store)
        model.startRealCompanionWalk()
        provider.emit(sample(at: clock.now.addingTimeInterval(-2)))
        provider.emit(sample(at: clock.now, northMeters: 2, speed: 1))
        XCTAssertEqual(model.liveAcceptedCount, 1)
        model.pauseRealSession()
        clock.now.addTimeInterval(6)
        model.resumeRealSession()
        provider.emit(sample(at: clock.now.addingTimeInterval(-4), northMeters: 4, speed: 1))
        provider.emit(sample(at: clock.now.addingTimeInterval(-2), northMeters: 6, speed: 1))
        provider.emit(sample(at: clock.now, northMeters: 8, speed: 1))
        model.endRealSession()
        await model.waitForPendingPersistence()
        XCTAssertEqual(model.walkEnding, .noMovement)
        XCTAssertEqual(store.receipts.single?.summary.bondDelta, 0)
        XCTAssertEqual(model.persistenceMemoryCount, 0)
    }

    func testDiagnosticsFailureDoesNotUndoASuccessfulCommit() async throws {
        let store = ReceiptCaptureStore()
        let clock = ReceiptTestClock(now: Date(timeIntervalSince1970: 2_000))
        let provider = ReceiptLocationProvider(status: .authorizedWhenInUse)
        let model = try makeModel(clock: clock, provider: provider, failCount: true, receiptStore: store)
        let initialBond = model.companion.bondLevel
        model.startRealCompanionWalk()
        provider.emit(sample(at: clock.now))
        clock.now.addTimeInterval(2)
        provider.emit(sample(at: clock.now, northMeters: 2, speed: 1))
        model.endRealSession()
        model.endRealSession()
        await model.waitForPendingPersistence()

        XCTAssertEqual(model.walkEnding, .saved)
        XCTAssertEqual(model.persistenceMemoryCount, 1)
        XCTAssertEqual(try model.persistenceStore.memoryCount(), 1)
        XCTAssertEqual(try model.persistenceStore.loadCompanion()?.bondLevel, initialBond + 1)
        XCTAssertEqual(model.companion.bondLevel, initialBond + 1)
        XCTAssertEqual(store.receipts.single?.summary.memoryWritten, true)
        XCTAssertEqual(store.receipts.single?.summary.bondDelta, 1)
    }

    func testPhysicalReceiptAggregatesAcceptedAndRejectedSamples() async throws {
        let store = ReceiptCaptureStore()
        let clock = ReceiptTestClock(now: Date(timeIntervalSince1970: 2_000))
        let provider = ReceiptLocationProvider(status: .authorizedWhenInUse)
        let model = try makeModel(clock: clock, provider: provider, receiptStore: store)

        model.startRealCompanionWalk()
        provider.emit(sample(at: clock.now))
        clock.now = clock.now.addingTimeInterval(2)
        provider.emit(sample(at: clock.now, northMeters: 2, speed: 1))
        clock.now = clock.now.addingTimeInterval(1)
        provider.emit(sample(at: clock.now, northMeters: 102, speed: 100))
        clock.now = clock.now.addingTimeInterval(7)
        model.endRealSession()
        model.endRealSession()
        await model.waitForPendingPersistence()

        let receipt = try XCTUnwrap(store.receipts.single)
        XCTAssertEqual(store.receipts.count, 1)
        XCTAssertEqual(receipt.mode, .physical)
        XCTAssertEqual(receipt.outcome, .userEnded)
        XCTAssertEqual(receipt.summary.acceptedSampleCount, 2)
        XCTAssertEqual(receipt.summary.rejectedSampleCount, 1)
        XCTAssertEqual(receipt.summary.memoryWritten, true)
        XCTAssertEqual(receipt.summary.bondDelta, 1)
        XCTAssertEqual(model.persistenceMemoryCount, 1)
    }

    func testProviderFailureUsesTypedCategoryWithoutRawDetail() throws {
        let store = ReceiptCaptureStore()
        let clock = ReceiptTestClock(now: Date(timeIntervalSince1970: 3_000))
        let provider = ReceiptLocationProvider(status: .authorizedWhenInUse)
        let model = try makeModel(clock: clock, provider: provider, receiptStore: store)

        model.startRealCompanionWalk()
        provider.emitSignal(.failed("private provider detail"))

        let receipt = try XCTUnwrap(store.receipts.single)
        XCTAssertEqual(receipt.outcome, .providerFailed)
        XCTAssertEqual(receipt.summary.finalErrorCategory, .providerUnavailable)
        let json = String(decoding: try JSONEncoder().encode(receipt), as: UTF8.self)
        XCTAssertFalse(json.contains("private provider detail"))
    }

    func testReceiptWriteFailureIsExplicitAndDoesNotUndoMemory() async throws {
        let store = ReceiptCaptureStore(error: .writeFailed)
        let clock = ReceiptTestClock(now: Date(timeIntervalSince1970: 4_000))
        let provider = ReceiptLocationProvider(status: .authorizedWhenInUse)
        let model = try makeModel(clock: clock, provider: provider, receiptStore: store)
        model.startRealCompanionWalk()
        provider.emit(sample(at: clock.now))
        clock.now.addTimeInterval(2)
        provider.emit(sample(at: clock.now, northMeters: 2, speed: 1))
        model.endRealSession()
        await model.waitForPendingPersistence()

        XCTAssertEqual(model.fieldTestReceiptError, .writeFailed)
        XCTAssertEqual(model.persistenceMemoryCount, 1)
        XCTAssertNotNil(model.lastSummary)
    }

    func testDoubleEndDemoDoesNotCorruptCompletedReceipt() async throws {
        let store = ReceiptCaptureStore()
        let clock = ReceiptTestClock(now: Date(timeIntervalSince1970: 5_000))
        let model = try makeModel(clock: clock, receiptStore: store)

        model.startDemo(.calmDayWalk)
        model.runDemoToEnd()
        clock.now = clock.now.addingTimeInterval(120)
        model.endDemo()
        // Second End must be a no-op: previously it finalized the live builder as
        // `.invalidState` and prevented the successful persist path from writing.
        model.endDemo()
        await model.waitForPendingPersistence()

        let receipt = try XCTUnwrap(store.receipts.single)
        XCTAssertEqual(receipt.outcome, .completed)
        XCTAssertEqual(receipt.persistence, .notAttempted)
        XCTAssertFalse(receipt.summary.memoryWritten)
        XCTAssertEqual(model.persistenceMemoryCount, 0)
    }

    func testTwoPreviewsKeepDistinctReceiptsWithoutChangingRealHistory() async throws {
        let store = ReceiptCaptureStore()
        let clock = ReceiptTestClock(now: Date(timeIntervalSince1970: 6_000))
        let model = try makeModel(clock: clock, receiptStore: store)

        model.startDemo(.calmDayWalk)
        model.runDemoToEnd()
        clock.now = clock.now.addingTimeInterval(90)
        model.endDemo()
        // Session-scoped state as it stood at End. The next startDemo resets all of
        // this; the first receipt must still describe the first walk.
        let firstRelation = model.pathProgress.relation.rawValue
        let firstAcceptedSamples = model.pathProgress.acceptedSampleCount
        let firstMetersAlongPath = model.pathProgress.metersAlongPath
        // The second preview must not replace the first receipt.
        model.returnHome()
        clock.now = clock.now.addingTimeInterval(1)
        model.startDemo(.calmDayWalk)
        await model.waitForPendingPersistence()

        XCTAssertEqual(store.receipts.count, 1)
        XCTAssertEqual(store.receipts[0].outcome, .completed)
        XCTAssertEqual(store.receipts[0].persistence, .notAttempted)
        // Diagnostics must be snapshotted at End, not read from globals the next
        // session has already reset — otherwise a completed walk's receipt reports
        // the next session's (or an empty) path trace.
        XCTAssertEqual(store.receipts[0].summary.pathRelation, firstRelation)
        XCTAssertEqual(store.receipts[0].summary.pathAcceptedSampleCount, firstAcceptedSamples)
        XCTAssertEqual(
            store.receipts[0].summary.pathMetersAlongPath ?? 0,
            firstMetersAlongPath,
            accuracy: 0.001
        )
        XCTAssertNotEqual(
            model.pathProgress.acceptedSampleCount,
            firstAcceptedSamples,
            "precondition: the next demo must have reset path state, or this test proves nothing"
        )

        model.runDemoToEnd()
        clock.now = clock.now.addingTimeInterval(90)
        model.endDemo()
        await model.waitForPendingPersistence()

        XCTAssertEqual(store.receipts.count, 2)
        XCTAssertEqual(store.receipts[1].outcome, .completed)
        let companion = try model.persistenceStore.loadCompanion()
        XCTAssertEqual(companion?.bondLevel, model.companion.bondLevel)
        let memoryCount = try await model.persistence.memoryCount()
        XCTAssertEqual(memoryCount, 0)
        XCTAssertEqual(companion?.bondLevel, CanonicalCompanionIdentity.defaultCompanion().bondLevel)
    }

    func testTwoShortRealWalksCommitOnceEachAndPreviewCannotReplaceThem() async throws {
        let clock = ReceiptTestClock(now: Date(timeIntervalSince1970: 7_000))
        let store = ReceiptCaptureStore()
        let provider = ReceiptLocationProvider(status: .authorizedWhenInUse)
        let model = try makeModel(clock: clock, provider: provider, receiptStore: store)
        let initial = model.companion.bondLevel
        for index in 1...2 {
            model.startRealCompanionWalk()
            provider.emit(sample(at: clock.now))
            clock.now.addTimeInterval(2)
            provider.emit(sample(at: clock.now, northMeters: 2, speed: 1))
            model.endRealSession()
            model.endRealSession()
            await model.waitForPendingPersistence()
            let saved = try XCTUnwrap(model.lastSummary)
            XCTAssertEqual(model.walkEnding, .saved)
            XCTAssertEqual(saved.bondDelta, 1)
            XCTAssertEqual(store.receipts.last?.summary.memoryWritten, true)
            XCTAssertEqual(store.receipts.last?.summary.pathAcceptedSampleCount, 1)
            XCTAssertEqual(model.companion.bondLevel, initial + index)
            XCTAssertEqual(model.companion.lastSessionID, saved.sessionID)
            model.returnHome()
            model.startDemo(.calmDayWalk)
            model.runDemoToEnd()
            model.endDemo()
            await model.waitForPendingPersistence()
            XCTAssertEqual(model.companion.lastSessionID, saved.sessionID)
            XCTAssertEqual(model.companion.bondLevel, initial + index)
            let rows = try await model.persistence.recentCompletedSessions(limit: 10)
            XCTAssertEqual(rows.count, index)
            XCTAssertEqual(rows.first?.memoryText, saved.memory.text)
            XCTAssertEqual(rows.first?.sessionID, saved.sessionID)
            XCTAssertEqual(try model.persistenceStore.loadCompanion()?.bondLevel, initial + index)
            model.returnHome()
            clock.now.addTimeInterval(10)
        }
        XCTAssertEqual(store.receipts.map(\.mode), [.physical, .demo, .physical, .demo])
    }

    private func makeModel(
        clock: ReceiptTestClock,
        audio: (any AudioCuePlaying)? = nil,
        provider: ReceiptLocationProvider = ReceiptLocationProvider(status: .authorizedWhenInUse),
        failCount: Bool = false,
        receiptStore: (any FieldTestReceiptStoring)?
    ) throws -> WaykinAppModel {
        let schema = Schema([CompanionRecord.self, SessionMemoryRecord.self])
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        let container = try ModelContainer(for: schema, configurations: configuration)
        let store = PersistenceStore(modelContainer: container)
        var persistence: (any WaykinPersistenceServing)?
        if failCount {
            persistence = CountReadFailure(store: try XCTUnwrap(store.makeGateway()))
        }
        return WaykinAppModel(
            persistenceStore: store,
            persistence: persistence,
            audioPlayer: audio ?? ReceiptAudioSpy(),
            movementEngine: MovementEngine(
                clock: clock,
                integrityConfiguration: MovementIntegrityConfiguration(speedWindowSize: 1)
            ),
            realLocationProvider: provider,
            fieldTestReceiptStore: receiptStore,
            fieldTestNow: { clock.now }
        )
    }

    private func makeConcreteAudioPlayer() -> AppAudioCuePlayer {
        AppAudioCuePlayer(
            audioSession: IntegrationAudioSession(),
            assetLocator: IntegrationAssetLocator(),
            playerFactory: IntegrationAudioPlayerFactory(),
            diagnostic: { _ in },
            notificationCenter: NotificationCenter()
        )
    }

    private func sample(
        at timestamp: Date,
        northMeters: Double = 0,
        speed: Double = 0
    ) -> LocationSample {
        LocationSample(
            timestamp: timestamp,
            latitude: 37.7749 + northMeters / 111_111,
            longitude: -122.4194,
            altitude: 10,
            horizontalAccuracy: 5,
            reportedSpeedMetersPerSecond: speed
        )
    }
}

private final class ReceiptTestClock: ClockProviding {
    var now: Date
    init(now: Date) { self.now = now }
}

private final class ReceiptCaptureStore: FieldTestReceiptStoring {
    private(set) var receipts: [FieldTestReceipt] = []
    let error: FieldTestReceiptStoreError?

    init(error: FieldTestReceiptStoreError? = nil) {
        self.error = error
    }

    func save(_ receipt: FieldTestReceipt) throws -> URL {
        if let error { throw error }
        receipts.append(receipt)
        return URL(fileURLWithPath: "/tmp/\(receipt.receiptID.uuidString).json")
    }

    func loadLatest() throws -> FieldTestReceipt? { receipts.last }

    func loadLatestStored() throws -> (url: URL, receipt: FieldTestReceipt)? {
        guard let receipt = receipts.last else { return nil }
        return (URL(fileURLWithPath: "/tmp/\(receipt.receiptID.uuidString).json"), receipt)
    }
}

private final class ReceiptLocationProvider: RealLocationProviding {
    var onLocationSample: ((LocationSample) -> Void)?
    var onAuthorizationChange: ((CLAuthorizationStatus) -> Void)?
    var onSignalStateChange: ((LiveLocationSignalState) -> Void)?
    var authorizationStatus: CLAuthorizationStatus
    var locationServicesEnabled = true

    init(status: CLAuthorizationStatus) {
        authorizationStatus = status
    }

    func requestAuthorization() {}
    func startUpdatingLocation() {}
    func stopUpdatingLocation() {}
    func emit(_ sample: LocationSample) { onLocationSample?(sample) }
    func emitSignal(_ state: LiveLocationSignalState) { onSignalStateChange?(state) }
}

@MainActor
private final class ReceiptAudioSpy: AudioCuePlaying {
    var handledCues: [AudioCue] = []
    func handle(_ cues: [AudioCue]) { handledCues.append(contentsOf: cues) }
    func pauseAll() {}
    func resumeAll() {}
    func stopAll(fadeOut: Bool) {}
}

@MainActor
private final class IntegrationAudioSession: AudioSessionControlling {
    var currentRouteCategory: AudioOutputRouteCategory = .builtInSpeaker

    func configureAmbientMixing() throws {}
    func activate() throws {}
    func deactivate() throws {}
}

@MainActor
private final class IntegrationAudioPlayerFactory: AudioPlayerMaking {
    let player = IntegrationAudioPlayer()

    func makePlayer(contentsOf url: URL) throws -> any AudioPlayerControlling {
        player
    }
}

@MainActor
private final class IntegrationAudioPlayer: AudioPlayerControlling {
    var isPlaying = false
    var numberOfLoops = 0
    var volume: Float = 1
    var pan: Float = 0

    func prepareToPlay() {}

    func play() -> Bool {
        isPlaying = true
        return true
    }

    func pause() { isPlaying = false }
    func stop() { isPlaying = false }
    func setVolume(_ volume: Float, fadeDuration: TimeInterval) {
        self.volume = volume
    }

    func setPlaybackCallbacks(
        onFinished: @escaping @MainActor (Bool) -> Void,
        onDecodeError: @escaping @MainActor () -> Void
    ) {}
}

private struct IntegrationAssetLocator: AudioAssetLocating {
    func url(for descriptor: AudioAssetDescriptor) -> URL? {
        URL(fileURLWithPath: "/tmp/\(descriptor.assetName).\(descriptor.fileExtension)")
    }
}

private extension Array {
    var single: Element? { count == 1 ? first : nil }
}

/// Forward every operation to SwiftData except the optional diagnostic read.
private struct CountReadFailure: WaykinPersistenceServing {
    let store: any WaykinPersistenceServing
    var availability: PersistenceAvailability { get async { await store.availability } }
    var storeURL: URL? { get async { await store.storeURL } }
    func memoryCount() async throws -> Int { throw PersistenceError.unavailable }
    func loadCanonicalCompanion() async throws -> Companion? { try await store.loadCanonicalCompanion() }
    func saveCompanion(_ companion: Companion) async throws { try await store.saveCompanion(companion) }
    func saveMemory(_ memory: SessionMemory) async throws -> PersistenceWriteReceipt {
        try await store.saveMemory(memory)
    }
    func memory(for sessionID: UUID) async throws -> SessionMemory? { try await store.memory(for: sessionID) }
    func recentMemories(limit: Int) async throws -> [SessionMemory] { try await store.recentMemories(limit: limit) }
    func saveCompletedSession(_ session: CompletedSession, companion: Companion) async throws -> PersistenceWriteReceipt {
        try await store.saveCompletedSession(session, companion: companion)
    }
    func completedSession(for sessionID: UUID) async throws -> CompletedSession? {
        try await store.completedSession(for: sessionID)
    }
    func recentCompletedSessions(limit: Int) async throws -> [CompletedSession] {
        try await store.recentCompletedSessions(limit: limit)
    }
    func resetDemoData() async throws { try await store.resetDemoData() }
}
