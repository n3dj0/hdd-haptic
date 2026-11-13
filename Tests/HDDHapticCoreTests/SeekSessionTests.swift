import Foundation
import Testing
@testable import HDDHapticCore

@MainActor
private final class TestPlayback: HapticPlayback {
    struct Request {
        let interrupt: @MainActor @Sendable () -> Void
        let reset: @MainActor @Sendable () -> Void
        var continuation: CheckedContinuation<Void, any Error>?
    }

    var supportsHaptics = true
    var currentTime: TimeInterval = 0
    var suspendStarts = false
    var failStart = false
    var failRestart = false
    var failSchedule = false
    var failStrength = false
    var failSound = false
    var requests: [Request] = []
    var restartCount = 0
    var stopCount = 0
    var scheduledTimes: [TimeInterval] = []
    var strengths: [Double] = []
    var soundSettings: [Bool] = []
    var scheduledStrengths: [Double] = []

    func start(
        strength: Double,
        onInterruption: @escaping @MainActor @Sendable () -> Void,
        onReset: @escaping @MainActor @Sendable () -> Void
    ) async throws {
        let index = requests.count
        requests.append(Request(interrupt: onInterruption, reset: onReset))
        if suspendStarts {
            try await withCheckedThrowingContinuation { requests[index].continuation = $0 }
        }
        if failStart { throw TestFailure.expected }
    }

    func completeStart(_ index: Int) {
        let continuation = requests[index].continuation
        requests[index].continuation = nil
        continuation?.resume()
    }

    func restart() async throws {
        restartCount += 1
        if failRestart { throw TestFailure.expected }
    }

    func stop() { stopCount += 1 }

    func schedule(_ pulses: [SeekPulse], at time: TimeInterval, strength: Double) throws {
        if failSchedule { throw TestFailure.expected }
        scheduledTimes.append(time)
        scheduledStrengths.append(strength)
    }

    func updateStrength(_ strength: Double) throws {
        if failStrength { throw TestFailure.expected }
        strengths.append(strength)
    }

    func updateSoundEnabled(_ enabled: Bool) throws {
        if failSound { throw TestFailure.expected }
        soundSettings.append(enabled)
    }

    enum TestFailure: Error { case expected }
}

/// Tests explicitly advance the scheduler; no real timer or haptic hardware is used.
@MainActor
private final class ManualSleeper {
    private var pending: [(id: UUID, continuation: CheckedContinuation<Void, any Error>)] = []
    var isSleeping: Bool { !pending.isEmpty }

    func sleep(for duration: Duration) async throws {
        try Task.checkCancellation()
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { pending.append((id, $0)) }
        } onCancel: {
            Task { @MainActor [weak self] in
                guard let self, let index = self.pending.firstIndex(where: { $0.id == id }) else { return }
                self.pending.remove(at: index).continuation.resume(throwing: CancellationError())
            }
        }
    }

    func advance() {
        guard !pending.isEmpty else { return }
        pending.removeFirst().continuation.resume()
    }
}

@MainActor
private func eventually(_ condition: () -> Bool) async -> Bool {
    let deadline = ContinuousClock.now + .seconds(2)
    while ContinuousClock.now < deadline {
        if condition() { return true }
        await Task.yield()
    }
    return condition()
}

@Suite @MainActor
struct SeekSessionTests {
    @Test func seekAudioDefaultsToOffAndPreferencesCanChangeWhileStopped() {
        let playback = TestPlayback()
        let session = SeekSession(playback: playback)
        #expect(!session.soundEnabled)
        session.setSoundEnabled(true)
        #expect(session.soundEnabled)
        #expect(playback.requests.isEmpty)
        #expect(playback.soundSettings.isEmpty)
    }

    @Test(arguments: [false, true])
    func soundEditsDuringStartupUseTheLatestPreference(enabled: Bool) async throws {
        let playback = TestPlayback()
        playback.suspendStarts = true
        let sleeper = ManualSleeper()
        let session = SeekSession(playback: playback, sleep: sleeper.sleep)
        defer { session.stop() }
        session.setSoundEnabled(!enabled)
        session.start()
        try #require(await eventually { playback.requests.count == 1 })
        session.setSoundEnabled(enabled)
        #expect(playback.soundSettings.isEmpty)
        playback.completeStart(0)
        try #require(await eventually { session.playbackState == .playing })
        #expect(playback.soundSettings == [enabled])
    }

    @Test func soundWorksWithZeroVibrationAndMutesWithoutRestarting() async throws {
        let playback = TestPlayback()
        let sleeper = ManualSleeper()
        let session = SeekSession(playback: playback, sleep: sleeper.sleep)
        defer { session.stop() }
        session.setStrength(0)
        session.setSoundEnabled(true)
        session.start()
        try #require(await eventually { sleeper.isSleeping })
        #expect(playback.scheduledTimes.count == 1)
        #expect(playback.scheduledStrengths == [0])
        session.setSoundEnabled(false)
        #expect(playback.soundSettings.last == false)
        #expect(session.playbackState == .playing)
        sleeper.advance()
        try #require(await eventually { sleeper.isSleeping })
        #expect(playback.scheduledTimes.count == 1)
        session.setSoundEnabled(true)
        #expect(playback.soundSettings.last == true)
        sleeper.advance()
        try #require(await eventually { playback.scheduledTimes.count == 2 })
        #expect(playback.requests.count == 1)
        #expect(session.strength == 0)
    }

    @Test func liveSoundFailureStopsPlaybackAndCanBeRetried() async throws {
        let playback = TestPlayback()
        let sleeper = ManualSleeper()
        let session = SeekSession(playback: playback, sleep: sleeper.sleep)
        defer { session.stop() }
        session.start()
        try #require(await eventually { sleeper.isSleeping })
        playback.failSound = true
        session.setSoundEnabled(true)
        #expect(session.playbackState == .stopped)
        #expect(session.errorMessage != nil)
        #expect(playback.stopCount > 0)
        playback.failSound = false
        session.start()
        try #require(await eventually { session.playbackState == .playing })
        #expect(session.soundEnabled)
        #expect(playback.soundSettings.last == true)
        #expect(session.errorMessage == nil)
    }

    @Test func unsupportedHardwareStaysStopped() {
        let playback = TestPlayback()
        playback.supportsHaptics = false
        let session = SeekSession(playback: playback)
        session.start()
        #expect(session.playbackState == .stopped)
        #expect(session.errorMessage != nil)
        #expect(playback.requests.isEmpty)
    }

    @Test func pendingStartIsCancellableAndItsLateCompletionIsIgnored() async throws {
        let playback = TestPlayback()
        playback.suspendStarts = true
        let session = SeekSession(playback: playback)
        session.start()
        #expect(session.playbackState == .starting)
        try #require(await eventually { playback.requests.count == 1 })
        session.stop()
        playback.completeStart(0)
        await Task.yield()
        #expect(session.playbackState == .stopped)
        #expect(playback.scheduledTimes.isEmpty)
        #expect(session.errorMessage == nil)
    }

    @Test func duplicateStartsAndOldCallbacksCannotAffectNewSession() async throws {
        let playback = TestPlayback()
        playback.suspendStarts = true
        let sleeper = ManualSleeper()
        let session = SeekSession(playback: playback, sleep: sleeper.sleep)
        defer { session.stop() }
        session.start()
        session.start()
        try #require(await eventually { playback.requests.count == 1 })
        session.stop()
        session.start()
        try #require(await eventually { playback.requests.count == 2 })
        playback.completeStart(1)
        try #require(await eventually { session.playbackState == .playing })
        playback.requests[0].interrupt()
        playback.requests[0].reset()
        playback.completeStart(0)
        await Task.yield()
        #expect(session.playbackState == .playing)
        #expect(session.errorMessage == nil)
        #expect(playback.restartCount == 0)
    }

    @Test func strengthEditsDuringStartupUseTheLatestValue() async throws {
        let playback = TestPlayback()
        playback.suspendStarts = true
        let sleeper = ManualSleeper()
        let session = SeekSession(playback: playback, sleep: sleeper.sleep)
        defer { session.stop() }
        session.start()
        try #require(await eventually { playback.requests.count == 1 })
        session.setStrength(0.2)
        playback.completeStart(0)
        try #require(await eventually { session.playbackState == .playing })
        #expect(playback.strengths.last == 0.2)
        session.setStrength(0)
        #expect(playback.strengths.last == 0)
    }

    @Test func startupFailureReleasesResourcesAndCanBeRetried() async throws {
        let playback = TestPlayback()
        playback.failStart = true
        let session = SeekSession(playback: playback)
        session.start()
        try #require(await eventually { session.errorMessage != nil })
        #expect(session.playbackState == .stopped)
        #expect(playback.stopCount > 0)
        playback.failStart = false
        session.start()
        defer { session.stop() }
        try #require(await eventually { session.playbackState == .playing })
        #expect(session.errorMessage == nil)
    }

    @Test(arguments: [false, true])
    func resetRecoversOrStopsWithAnError(shouldFail: Bool) async throws {
        let playback = TestPlayback()
        let sleeper = ManualSleeper()
        let session = SeekSession(playback: playback, sleep: sleeper.sleep)
        defer { session.stop() }
        session.setSoundEnabled(true)
        session.start()
        try #require(await eventually { sleeper.isSleeping })
        playback.failRestart = shouldFail
        playback.requests[0].reset()
        #expect(session.playbackState == .starting)
        try #require(await eventually { session.playbackState != .starting })
        #expect(playback.restartCount == 1)
        #expect(session.playbackState == (shouldFail ? .stopped : .playing))
        #expect((session.errorMessage != nil) == shouldFail)
        #expect(playback.soundSettings == (shouldFail ? [true] : [true, true]))
    }

    @Test func interruptionStopsWithoutRestarting() async throws {
        let playback = TestPlayback()
        let session = SeekSession(playback: playback)
        session.start()
        try #require(await eventually { session.playbackState == .playing })
        playback.requests[0].interrupt()
        #expect(!session.isRunning)
        #expect(session.errorMessage != nil)
        playback.requests[0].reset()
        await Task.yield()
        #expect(playback.restartCount == 0)
    }

    @Test func disablingAutomaticModePreservesTheDisplayedFrequency() async throws {
        let playback = TestPlayback()
        let sleeper = ManualSleeper()
        let session = SeekSession(playback: playback, sleep: sleeper.sleep)
        defer { session.stop() }
        session.start()
        try #require(await eventually { sleeper.isSleeping })
        playback.currentTime = 2
        sleeper.advance()
        try #require(await eventually { playback.scheduledTimes.count == 2 })
        let displayedFrequency = session.accessFrequency
        session.setAutomatic(false)
        #expect(session.accessFrequency == displayedFrequency)
        session.setAutomatic(true)
        #expect(session.accessFrequency == displayedFrequency)
        session.setAccessFrequency(0.8)
        #expect(!session.isAutomatic)
        #expect(session.accessFrequency == 0.8)
    }

    @Test func invalidControlValuesCannotEscapeTheUnitInterval() {
        let session = SeekSession(playback: TestPlayback())
        for (input, expected) in [(Double.nan, 0.0), (.infinity, 0), (-1, 0), (2, 1)] {
            session.setAccessFrequency(input)
            session.setStrength(input)
            #expect(session.accessFrequency == expected)
            #expect(session.strength == expected)
        }
    }

    @Test func mutedPlaybackSchedulesNothingAndCanBeUnmuted() async throws {
        let playback = TestPlayback()
        let sleeper = ManualSleeper()
        let session = SeekSession(playback: playback, sleep: sleeper.sleep)
        defer { session.stop() }
        session.setStrength(0)
        session.start()
        try #require(await eventually { sleeper.isSleeping })
        #expect(playback.scheduledTimes.isEmpty)
        session.setStrength(1)
        playback.currentTime = 0.2
        sleeper.advance()
        try #require(await eventually { !playback.scheduledTimes.isEmpty })
    }

    @Test func delayedSchedulerSkipsMissedWindowsInsteadOfBuildingABacklog() async throws {
        let playback = TestPlayback()
        let sleeper = ManualSleeper()
        let session = SeekSession(playback: playback, sleep: sleeper.sleep)
        defer { session.stop() }
        session.start()
        try #require(await eventually { sleeper.isSleeping })
        playback.currentTime = 10
        sleeper.advance()
        try #require(await eventually { playback.scheduledTimes.count == 2 })
        let latest = try #require(playback.scheduledTimes.last)
        #expect(latest >= 10)
        #expect(latest < 10.1)
    }

    @Test(arguments: [false, true])
    func playbackFailuresStopTheSession(strengthFailure: Bool) async throws {
        let playback = TestPlayback()
        let sleeper = ManualSleeper()
        let session = SeekSession(playback: playback, sleep: sleeper.sleep)
        session.start()
        try #require(await eventually { sleeper.isSleeping })
        if strengthFailure {
            playback.failStrength = true
            session.setStrength(0.5)
        } else {
            playback.failSchedule = true
            sleeper.advance()
        }
        try #require(await eventually { session.errorMessage != nil })
        #expect(session.playbackState == .stopped)
    }

    @Test func runningSessionIsReleasedWhileSchedulerIsSleeping() async throws {
        let playback = TestPlayback()
        let sleeper = ManualSleeper()
        var session: SeekSession? = SeekSession(playback: playback, sleep: sleeper.sleep)
        weak let releasedSession = session
        session?.start()
        try #require(await eventually { sleeper.isSleeping })
        session = nil
        try #require(await eventually { releasedSession == nil })
        #expect(playback.stopCount > 0)
    }

    @Test func sessionIsReleasedWhileStartIsPending() async throws {
        let playback = TestPlayback()
        playback.suspendStarts = true
        var session: SeekSession? = SeekSession(playback: playback)
        weak let releasedSession = session
        session?.start()
        try #require(await eventually { playback.requests.count == 1 })
        session = nil
        try #require(await eventually { releasedSession == nil })
        playback.completeStart(0)
        #expect(playback.stopCount > 0)
    }
}
