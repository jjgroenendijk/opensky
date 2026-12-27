// The births of an emitter controller in one update
// (docs/skyrim/rendering/particle-motion.md#birth-rate).

@testable import OpenSkyFormatsMesh
import OpenSkyTagsTesting
import Testing

@Suite(.tags(.parser))
struct ParticleBirthsTests {
    @Test func anEvenRateCarriesItsFraction() {
        let controller = Self.controller(rate: 5)
        // A little over a second, because the steps do not add up to it exactly.
        #expect(Self.births(controller, steps: 63) == 5)
        #expect(Self.births(controller, steps: 603) == 50)
    }

    /// The span is on from 0.25 to 0.75 of a loop of 1 s, so half of the births fall away.
    @Test func anOffTrackGivesNoBirths() {
        let controller = Self.controller(rate: 40, cycle: .loop, stop: 1, active: [
            NIFKey(time: 0, value: false), NIFKey(time: 0.25, value: true),
            NIFKey(time: 0.75, value: false)
        ])
        #expect(abs(Self.births(controller, steps: 60) - 20) <= 1)
        #expect(abs(Self.births(controller, steps: 180) - 60) <= 1)
    }

    @Test func aLoopEndSplitsAnUpdate() {
        let controller = Self.controller(rate: 30, cycle: .loop, stop: 1)
        var carry = ParticleBirthCarry()
        let births = controller.births(in: Self.step(0.95, 1.05), density: 1, carry: &carry)
        #expect(births + Int((carry.births + 0.01).rounded(.down)) == 3)
    }

    @Test func aClampedControllerEndsItsBirths() {
        let controller = Self.controller(rate: 60, cycle: .clamp, stop: 0.5)
        #expect(abs(Self.births(controller, steps: 120) - 30) <= 1)
    }

    @Test func oneFrameGivesAtMostFifteen() {
        var carry = ParticleBirthCarry()
        let controller = Self.controller(rate: 6000)
        #expect(controller.births(in: Self.step(0, 1 / 60), density: 1, carry: &carry) == 15)
    }

    @Test func theBudgetKeepsAShareWithItsOwnCarry() {
        let controller = Self.controller(rate: 60)
        #expect(abs(Self.births(controller, steps: 60, density: 0.25) - 15) <= 1)
        #expect(Self.births(controller, steps: 60, density: 0) == 0)
    }

    /// 2 s into a span, 10 births a second: the scale falls from 1 to 0.99, which takes back
    /// 0.2 of the 0.5 births of the step.
    @Test func aFallingEmitScaleGivesFewerBirths() {
        let controller = Self.controller(rate: 10)
        var carry = ParticleBirthCarry()
        let falling = ParticleBirthStep(start: 2, end: 2.05, scale: 0.99, scaleBefore: 1)
        #expect(controller.births(in: falling, density: 1, carry: &carry) == 0)
        #expect(abs(carry.births - 0.295) < 1e-3)
        let sudden = ParticleBirthStep(start: 2.05, end: 2.1, scale: 0.2, scaleBefore: 0.99)
        #expect(controller.births(in: sudden, density: 1, carry: &carry) == 0)
        #expect(abs(carry.births - 0.295) < 1e-3)
    }

    @Test func aControllerWithoutARateGivesNone() {
        var carry = ParticleBirthCarry()
        var controller = Self.controller(rate: 10)
        controller = ParticleEmitterController(
            modifierName: nil, timing: controller.timing, birthRate: [], active: []
        )
        #expect(controller.births(in: Self.step(0, 1), density: 1, carry: &carry) == 0)
        let off = Self.controller(rate: 10, active: [NIFKey(time: 0, value: false)])
        #expect(off.births(in: Self.step(0, 1), density: 1, carry: &carry) == 0)
    }

    private static func births(
        _ controller: ParticleEmitterController, steps: Int, density: Float = 1
    ) -> Int {
        var carry = ParticleBirthCarry()
        return (0 ..< steps).reduce(0) { births, index in
            let start = Float(index) / 60 + 0.001
            let step = step(start, start + 1 / 60)
            return births + controller.births(in: step, density: density, carry: &carry)
        }
    }

    private static func step(_ start: Float, _ end: Float) -> ParticleBirthStep {
        ParticleBirthStep(start: start, end: end, scale: 1, scaleBefore: 1)
    }

    private static func controller(
        rate: Float, cycle: ControllerCycle = .clamp, stop: Float = 0, active: [NIFKey<Bool>] = []
    ) -> ParticleEmitterController {
        ParticleEmitterController(
            modifierName: nil,
            timing: ControllerTiming(
                cycle: cycle, frequency: 1, phase: 0, startTime: 0, stopTime: stop
            ),
            birthRate: [NIFKey(time: 0, value: rate)], active: active
        )
    }
}
