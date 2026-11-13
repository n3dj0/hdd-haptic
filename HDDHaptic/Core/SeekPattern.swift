import Foundation

/// A mechanical seek: a sharp head movement, a soft landing, and occasional chatter.
/// The renderer can pair each impact with a recorded seek on the same timeline.
struct SeekPulse: Equatable, Sendable {
    enum Kind: Sendable { case impact, movement }

    let kind: Kind
    let time: Double
    let duration: Double
    let intensity: Float
    let sharpness: Float
}

struct SeekPatternGenerator {
    /// Generate bounded windows; callers needing longer playback should stream them.
    static let maximumDuration: TimeInterval = 60

    func makePattern<R: RandomNumberGenerator>(
        frequency: Double,
        strength: Double,
        duration: Double,
        using random: inout R
    ) -> [SeekPulse] {
        guard duration.isFinite, duration > 0, duration <= Self.maximumDuration else { return [] }
        let frequency = UnitInterval.clamp(frequency)
        let strength = UnitInterval.clamp(strength)
        guard strength > 0 else { return [] }

        // Exponential waiting times avoid a metronomic vibration. Higher activity
        // produces both more seeks and longer clusters of small head corrections.
        let rate = 1.2 + pow(frequency, 1.7) * 26
        var time = waitingTime(rate: rate, using: &random)
        var pulses: [SeekPulse] = []

        while time < duration {
            let travel = Double.random(in: 0.009...0.024, using: &random)
            let weight = Double.random(in: 0.48...1, using: &random)
            let sharpness = Float.random(in: 0.55...0.95, using: &random)
            pulses.append(SeekPulse(
                kind: .movement, time: time, duration: min(travel, duration - time),
                intensity: Float(strength * weight * 0.28), sharpness: 0.22
            ))
            pulses.append(SeekPulse(
                kind: .impact, time: time, duration: 0,
                intensity: Float(strength * weight), sharpness: sharpness
            ))

            let corrections = Int.random(in: 1...(1 + Int(frequency * 4)), using: &random)
            var correctionTime = time + travel
            for index in 0..<corrections where correctionTime < duration {
                pulses.append(SeekPulse(
                    kind: .impact, time: correctionTime, duration: 0,
                    intensity: Float(strength * weight * 0.46 / Double(index + 1)),
                    sharpness: min(1, sharpness + 0.04)
                ))
                correctionTime += Double.random(in: 0.007...0.017, using: &random)
            }
            time = correctionTime + waitingTime(rate: rate, using: &random)
        }
        // Each cluster finishes before the next starts, so order is already monotonic.
        return pulses
    }

    private func waitingTime<R: RandomNumberGenerator>(rate: Double, using random: inout R) -> Double {
        -log(Double.random(in: 0.000_001...1, using: &random)) / rate
    }
}
