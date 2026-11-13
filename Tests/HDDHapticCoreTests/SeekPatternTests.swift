import Testing
@testable import HDDHapticCore

private struct SeededRandom: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return state
    }
}

@Test func everyPulseFitsItsScheduledWindow() {
    var random = SeededRandom(state: 42)
    let generator = SeekPatternGenerator()
    for frequency in [0.0, 0.2, 0.5, 0.8, 1.0] {
        for _ in 0..<100 {
            let pulses = generator.makePattern(frequency: frequency, strength: 0.7, duration: 0.24, using: &random)
            #expect(pulses.map(\.time) == pulses.map(\.time).sorted())
            for pulse in pulses {
                #expect(pulse.time >= 0 && pulse.time < 0.24)
                #expect(pulse.duration >= 0 && pulse.time + pulse.duration <= 0.240_001)
                #expect(pulse.intensity > 0 && pulse.intensity <= 0.7)
                #expect((0...1).contains(pulse.sharpness))
            }
        }
    }
}

@Test func busyActivityProducesSubstantiallyMoreSeeks() {
    let generator = SeekPatternGenerator()
    var idleRandom = SeededRandom(state: 123)
    var busyRandom = SeededRandom(state: 123)
    let idle = generator.makePattern(frequency: 0, strength: 1, duration: 60, using: &idleRandom)
    let busy = generator.makePattern(frequency: 1, strength: 1, duration: 60, using: &busyRandom)
    #expect(!idle.isEmpty)
    #expect(busy.count > idle.count * 5)
}

@Test func strengthScalesTheSameMechanicalPattern() {
    let generator = SeekPatternGenerator()
    var fullRandom = SeededRandom(state: 7)
    var softRandom = SeededRandom(state: 7)
    let full = generator.makePattern(frequency: 0.7, strength: 1, duration: 3, using: &fullRandom)
    let soft = generator.makePattern(frequency: 0.7, strength: 0.25, duration: 3, using: &softRandom)
    #expect(!full.isEmpty)
    #expect(full.count == soft.count)
    for (a, b) in zip(full, soft) {
        #expect(a.time == b.time)
        #expect(a.duration == b.duration)
        #expect(abs(a.intensity * 0.25 - b.intensity) < 0.000_01)
    }
}

@Test func zeroStrengthAndInvalidDurationsAreSilent() {
    var random = SeededRandom(state: 1)
    let generator = SeekPatternGenerator()
    for duration in [0.0, -1, .nan, .infinity, 61, .greatestFiniteMagnitude] {
        #expect(generator.makePattern(frequency: 1, strength: 1, duration: duration, using: &random).isEmpty)
    }
    #expect(generator.makePattern(frequency: 1, strength: 0, duration: 1, using: &random).isEmpty)
    #expect(generator.makePattern(frequency: 1, strength: .nan, duration: 1, using: &random).isEmpty)
}

@Test func workloadVariesAndAlwaysStaysInRange() {
    var workload = AutomaticWorkload()
    var random = SeededRandom(state: 98)
    var values: [Double] = []
    for _ in 0..<1_000 {
        let value = workload.advance(by: 0.24, using: &random)
        #expect((0...1).contains(value))
        values.append(value)
    }
    #expect(values.contains { $0 < 0.2 })
    #expect(values.contains { $0 > 0.8 })
    workload.reset(to: 0.6)
    #expect(workload.frequency == 0.6)
    #expect(workload.advance(by: .nan, using: &random) == 0.6)
}

@Test func invalidFrequencyInputsAreClampedWithoutChangingThePattern() {
    let generator = SeekPatternGenerator()
    for (input, expected) in [(Double.nan, 0.0), (.infinity, 0), (-1, 0), (2, 1)] {
        var inputRandom = SeededRandom(state: 9)
        var expectedRandom = SeededRandom(state: 9)
        #expect(generator.makePattern(frequency: input, strength: 1, duration: 3, using: &inputRandom)
            == generator.makePattern(frequency: expected, strength: 1, duration: 3, using: &expectedRandom))
    }
}

@Test func workloadResetAndInvalidTimeStepsAreSafe() {
    var workload = AutomaticWorkload()
    var random = SeededRandom(state: 8)
    for (input, expected) in [(Double.nan, 0.0), (.infinity, 0), (-1, 0), (2, 1)] {
        workload.reset(to: input)
        #expect(workload.frequency == expected)
        for step in [0.0, -1, .nan, .infinity] {
            #expect(workload.advance(by: step, using: &random) == expected)
        }
    }
}
