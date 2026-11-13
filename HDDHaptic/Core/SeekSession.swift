import Foundation
import Observation

@MainActor
@Observable
final class SeekSession {
    enum PlaybackState { case stopped, starting, playing }
    typealias Sleep = @MainActor @Sendable (Duration) async throws -> Void

    private(set) var playbackState = PlaybackState.stopped
    private(set) var isAutomatic = true
    private(set) var manualFrequency = 0.35
    private(set) var automaticFrequency = 0.35
    private(set) var strength = 1.0
    private(set) var soundEnabled = false
    private(set) var errorMessage: String?

    var isRunning: Bool { playbackState != .stopped }
    /// Normalized activity (0–1), rather than a frequency measured in hertz.
    var accessFrequency: Double { isAutomatic ? automaticFrequency : manualFrequency }
    var activityName: String {
        switch accessFrequency {
        case ..<0.22: "Idle"
        case ..<0.72: "Normal"
        default: "Busy"
        }
    }

    @ObservationIgnored private let playback: any HapticPlayback
    @ObservationIgnored private let sleep: Sleep
    @ObservationIgnored private var startupTask: Task<Void, Never>?
    @ObservationIgnored private var playbackTask: Task<Void, Never>?
    @ObservationIgnored private var sessionID: UUID?
    @ObservationIgnored private var nextScheduledTime: TimeInterval?
    @ObservationIgnored private var lastWorkloadTime: TimeInterval?
    @ObservationIgnored private var random = SystemRandomNumberGenerator()
    @ObservationIgnored private var workload = AutomaticWorkload()
    @ObservationIgnored private let generator = SeekPatternGenerator()

    // Keep the look-ahead short so controls remain responsive.
    private static let chunkDuration = 0.24
    private static let lookAhead = 0.06

    init(
        playback: any HapticPlayback,
        sleep: @escaping Sleep = { try await Task.sleep(for: $0) }
    ) {
        self.playback = playback
        self.sleep = sleep
    }

    isolated deinit {
        startupTask?.cancel()
        playbackTask?.cancel()
        playback.stop()
    }

    func setAutomatic(_ enabled: Bool) {
        guard enabled != isAutomatic else { return }
        // Preserve the displayed value in both directions; disabling automatic
        // mode must not jump back to a manual value from an earlier interaction.
        let frequency = accessFrequency
        manualFrequency = frequency
        automaticFrequency = frequency
        isAutomatic = enabled
        workload.reset(to: frequency)
        lastWorkloadTime = nil
    }

    func setAccessFrequency(_ value: Double) {
        manualFrequency = UnitInterval.clamp(value)
        isAutomatic = false
        workload.reset(to: manualFrequency)
    }

    func setStrength(_ value: Double) {
        let value = UnitInterval.clamp(value)
        guard value != strength else { return }
        strength = value
        guard playbackState == .playing else { return }
        do {
            try playback.updateStrength(value)
        } catch {
            fail("Haptics were interrupted. Tap Start to try again.")
        }
    }

    func setSoundEnabled(_ enabled: Bool) {
        guard enabled != soundEnabled else { return }
        soundEnabled = enabled
        guard playbackState == .playing else { return }
        do {
            try playback.updateSoundEnabled(enabled)
        } catch {
            fail("Couldn’t change seek sounds. Tap Start to try again.")
        }
    }

    func togglePlayback() {
        if isRunning { stop() } else { start() }
    }

    func start() {
        guard !isRunning else { return }
        guard playback.supportsHaptics else {
            errorMessage = "Haptics aren’t available here. Run this app on your iPhone to feel the drive."
            return
        }

        errorMessage = nil
        let id = UUID()
        sessionID = id
        playbackState = .starting
        let initialStrength = strength
        // Only the backend is retained across startup. The session can be
        // released while either startup or a scheduler sleep is suspended.
        startupTask = Task { @MainActor [weak self, playback] in
            do {
                try await playback.start(
                    strength: initialStrength,
                    onInterruption: { [weak self] in self?.interrupted(id: id) },
                    onReset: { [weak self] in self?.recoverAfterReset(id: id) }
                )
                self?.didStart(id: id)
            } catch {
                guard let self, self.sessionID == id else { return }
                self.fail("Couldn’t start haptics. Please try again.")
            }
        }
    }

    func stop() {
        sessionID = nil // Invalidate callbacks before cancelling hardware work.
        playbackState = .stopped
        startupTask?.cancel()
        startupTask = nil
        playbackTask?.cancel()
        playbackTask = nil
        nextScheduledTime = nil
        lastWorkloadTime = nil
        playback.stop()
    }

    private func interrupted(id: UUID) {
        guard sessionID == id else { return }
        fail("Haptics were interrupted. Tap Start to try again.")
    }

    private func recoverAfterReset(id: UUID) {
        guard sessionID == id, playbackState == .playing else { return }
        playbackState = .starting
        playbackTask?.cancel()
        playbackTask = nil
        startupTask = Task { @MainActor [weak self, playback] in
            do {
                try await playback.restart()
                self?.didStart(id: id)
            } catch {
                guard let self, self.sessionID == id else { return }
                self.fail("Haptics couldn’t recover. Tap Start to try again.")
            }
        }
    }

    private func didStart(id: UUID) {
        guard sessionID == id, playbackState == .starting else { return }
        startupTask = nil
        do {
            // Include slider edits made while the asynchronous start was pending.
            try playback.updateStrength(strength)
            try playback.updateSoundEnabled(soundEnabled)
        } catch {
            fail("Couldn’t configure playback. Please try again.")
            return
        }
        playbackState = .playing
        workload.reset(to: accessFrequency)
        nextScheduledTime = nil
        lastWorkloadTime = playback.currentTime
        playbackTask = Task { @MainActor [weak self, sleep] in
            while !Task.isCancelled {
                // This synchronous call releases self before the suspension.
                guard let delay = self?.scheduleNextChunk(id: id) else { return }
                do { try await sleep(.seconds(delay)) }
                catch { return }
            }
        }
    }

    private func scheduleNextChunk(id: UUID) -> TimeInterval? {
        guard sessionID == id, playbackState == .playing else { return nil }
        let now = playback.currentTime
        let scheduledTime = max(nextScheduledTime ?? now + 0.02, now + 0.008)
        if isAutomatic, let lastWorkloadTime {
            automaticFrequency = workload.advance(by: now - lastWorkloadTime, using: &random)
        }
        lastWorkloadTime = now
        // Skip players only when both outputs are silent. Audio follows the same
        // seeks even at zero vibration strength; speaker volume is independent.
        if strength > 0 || soundEnabled {
            let pulses = generator.makePattern(
                frequency: accessFrequency, strength: 1,
                duration: Self.chunkDuration, using: &random
            )
            do {
                try playback.schedule(pulses, at: scheduledTime, strength: strength)
            } catch {
                fail("Playback stopped. Tap Start to try again.")
                return nil
            }
        }
        nextScheduledTime = scheduledTime + Self.chunkDuration
        return max(0.01, scheduledTime + Self.chunkDuration - playback.currentTime - Self.lookAhead)
    }

    private func fail(_ message: String) {
        stop()
        errorMessage = message
    }
}
