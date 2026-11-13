import Foundation

/// Alternates between idle, ordinary reads, and short bursts of heavy disk activity.
struct AutomaticWorkload {
    private(set) var frequency: Double = 0.35
    private var target: Double = 0.35
    private var remaining: Double = 0

    mutating func reset(to frequency: Double) {
        self.frequency = UnitInterval.clamp(frequency)
        target = self.frequency
        remaining = 0
    }

    mutating func advance<R: RandomNumberGenerator>(by seconds: Double, using random: inout R) -> Double {
        guard seconds.isFinite, seconds > 0 else { return frequency }
        remaining -= seconds
        if remaining <= 0 {
            let choice = Double.random(in: 0...1, using: &random)
            switch choice {
            case ..<0.30: target = Double.random(in: 0.02...0.18, using: &random)
            case ..<0.72: target = Double.random(in: 0.28...0.62, using: &random)
            default: target = Double.random(in: 0.78...1, using: &random)
            }
            remaining = Double.random(in: 1.2...3.6, using: &random)
        }
        frequency += (target - frequency) * (1 - exp(-seconds * 2.2))
        return frequency
    }
}
