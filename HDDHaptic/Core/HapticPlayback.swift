import Foundation

/// Hardware boundary. Session state and scheduling can be tested without Core Haptics.
@MainActor
protocol HapticPlayback: AnyObject {
    var supportsHaptics: Bool { get }
    var currentTime: TimeInterval { get }

    func start(
        strength: Double,
        onInterruption: @escaping @MainActor @Sendable () -> Void,
        onReset: @escaping @MainActor @Sendable () -> Void
    ) async throws
    func restart() async throws
    func stop()
    func schedule(_ pulses: [SeekPulse], at time: TimeInterval, strength: Double) throws
    func updateStrength(_ strength: Double) throws
    /// Mutes queued audio immediately without changing haptic intensity or timing.
    func updateSoundEnabled(_ enabled: Bool) throws
}

/// Shared input policy: nonfinite values are silent/idle; finite values are clamped.
enum UnitInterval {
    static func clamp(_ value: Double) -> Double {
        value.isFinite ? min(1, max(0, value)) : 0
    }
}
