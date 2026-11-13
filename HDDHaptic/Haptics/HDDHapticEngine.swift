import CoreHaptics
import Foundation
import OSLog

/// Owns Core Haptics resources; UI and workload state live in SeekSession.
@MainActor
final class HDDHapticEngine: HapticPlayback {
    let supportsHaptics = CHHapticEngine.capabilitiesForHardware().supportsHaptics
    var currentTime: TimeInterval { engine?.currentTime ?? 0 }

    private struct ScheduledPlayer {
        let start: TimeInterval
        let end: TimeInterval
        let player: any CHHapticPatternPlayer
    }

    private var engine: CHHapticEngine?
    private var engineID: UUID?
    private var players: [ScheduledPlayer] = []
    private var seekAudioResources: [CHHapticAudioResourceID] = []
    private static let seekSampleDuration: TimeInterval = 0.032
    private let logger = Logger(subsystem: "com.nedjo.hddhaptic", category: "Haptics")

    isolated deinit { stop() }

    func start(
        strength: Double,
        onInterruption: @escaping @MainActor @Sendable () -> Void,
        onReset: @escaping @MainActor @Sendable () -> Void
    ) async throws {
        try Task.checkCancellation()
        stop()
        let id = UUID()
        // A fresh engine prevents an old asynchronous Stop from affecting Start.
        let engine: CHHapticEngine
        do {
            engine = try CHHapticEngine()
        } catch {
            logger.error("Engine creation failed: \(String(describing: error), privacy: .public)")
            throw error
        }
        // Audio must be allowed before startup so the toggle works without an
        // engine restart. Keep it muted until the session applies its settings.
        engine.playsHapticsOnly = false
        engine.isMutedForAudio = true
        engine.isMutedForHaptics = UnitInterval.clamp(strength) == 0
        engine.isAutoShutdownEnabled = false
        engine.stoppedHandler = { [weak self] reason in
            Task { @MainActor [weak self] in
                guard let self, self.engineID == id else { return }
                self.logger.notice("Engine interrupted: \(reason.rawValue)")
                onInterruption()
            }
        }
        engine.resetHandler = { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.engineID == id else { return }
                self.logger.notice("Engine reset")
                onReset()
            }
        }
        self.engine = engine
        engineID = id
        try await startEngine(engine, id: id)
    }

    func restart() async throws {
        guard let engine, let id = engineID else { throw PlaybackError.engineUnavailable }
        players.removeAll() // A media-server reset invalidates all old players.
        seekAudioResources.removeAll() // Registered audio IDs are invalid too.
        engine.isMutedForAudio = true // didStart reapplies the latest preference.
        try await startEngine(engine, id: id)
    }

    func stop() {
        engineID = nil
        engine?.isMutedForAudio = true
        engine?.isMutedForHaptics = true
        for item in players { try? item.player.cancel() }
        players.removeAll()
        engine?.stoppedHandler = { _ in }
        engine?.resetHandler = {}
        engine?.stop(completionHandler: nil)
        engine = nil
        seekAudioResources.removeAll()
    }

    func schedule(_ pulses: [SeekPulse], at time: TimeInterval, strength: Double) throws {
        guard let engine else { throw PlaybackError.engineUnavailable }
        players.removeAll { $0.end <= engine.currentTime }
        guard !pulses.isEmpty else { return }
        do {
            // No baked time-zero intensity: it would overwrite slider updates
            // sent while a player was waiting for its scheduled start.
            var events = pulses.map(Self.event)
            // Keep audio events in queued patterns while muted so re-enabling
            // sound also works for players that have already been scheduled.
            if !seekAudioResources.isEmpty {
                for (index, pulse) in pulses.filter({ $0.kind == .impact }).enumerated() {
                    events.append(CHHapticEvent(
                        audioResourceID: seekAudioResources[index % seekAudioResources.count],
                        parameters: [
                            CHHapticEventParameter(parameterID: .audioVolume, value: pulse.intensity * 0.65)
                        ],
                        relativeTime: pulse.time,
                        duration: Self.seekSampleDuration
                    ))
                }
            }
            let pattern = try CHHapticPattern(events: events, parameters: [])
            let player = try engine.makePlayer(with: pattern)
            try player.start(atTime: time)
            do {
                try player.sendParameters([Self.strengthParameter(strength)], atTime: time)
            } catch {
                try? player.cancel()
                throw error
            }
            players.append(ScheduledPlayer(start: time, end: time + pattern.duration, player: player))
        } catch {
            logger.error("Scheduling failed: \(String(describing: error), privacy: .public)")
            throw error
        }
    }

    func updateStrength(_ strength: Double) throws {
        guard let engine else { throw PlaybackError.engineUnavailable }
        let strength = UnitInterval.clamp(strength)
        engine.isMutedForHaptics = strength == 0
        let now = engine.currentTime
        // Patterns often finish before the end of their scheduling window.
        players.removeAll { $0.end <= now }
        do {
            for item in players {
                // Future players receive the latest value at their start time;
                // currently playing patterns receive it immediately.
                try item.player.sendParameters(
                    [Self.strengthParameter(strength)], atTime: max(item.start, now)
                )
            }
        } catch {
            logger.error("Strength update failed: \(String(describing: error), privacy: .public)")
            throw error
        }
    }

    func updateSoundEnabled(_ enabled: Bool) throws {
        guard let engine else { throw PlaybackError.engineUnavailable }
        if enabled && seekAudioResources.isEmpty {
            // Register lazily: silent sessions never load or allocate audio.
            var resources: [CHHapticAudioResourceID] = []
            do {
                for index in 1...3 {
                    guard let url = Bundle.main.url(
                        forResource: "HDDSeek-\(index)", withExtension: "wav", subdirectory: "Audio"
                    ) else { throw PlaybackError.missingSeekSound }
                    resources.append(try engine.registerAudioResource(
                        url, options: [CHHapticAudioResourceKeyUseVolumeEnvelope: false]
                    ))
                }
            } catch {
                for resource in resources { try? engine.unregisterAudioResource(resource) }
                logger.error("Seek audio loading failed: \(String(describing: error), privacy: .public)")
                throw error
            }
            seekAudioResources = resources
        }
        engine.isMutedForAudio = !enabled
    }

    private func startEngine(_ engine: CHHapticEngine, id: UUID) async throws {
        do {
            try await engine.start()
            try Task.checkCancellation()
            guard engineID == id else { throw CancellationError() }
        } catch {
            if !(error is CancellationError) {
                logger.error("Engine start failed: \(String(describing: error), privacy: .public)")
            }
            // Only touch this engine: another Start may already own a new one.
            try? await engine.stop()
            throw error
        }
    }

    private static func strengthParameter(_ strength: Double) -> CHHapticDynamicParameter {
        CHHapticDynamicParameter(
            parameterID: .hapticIntensityControl,
            value: Float(UnitInterval.clamp(strength)), relativeTime: 0
        )
    }

    private static func event(for pulse: SeekPulse) -> CHHapticEvent {
        let parameters = [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: pulse.intensity),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: pulse.sharpness)
        ]
        switch pulse.kind {
        case .impact:
            return CHHapticEvent(eventType: .hapticTransient, parameters: parameters, relativeTime: pulse.time)
        case .movement:
            return CHHapticEvent(
                eventType: .hapticContinuous, parameters: parameters,
                relativeTime: pulse.time, duration: pulse.duration
            )
        }
    }

    private enum PlaybackError: Error { case engineUnavailable, missingSeekSound }
}
