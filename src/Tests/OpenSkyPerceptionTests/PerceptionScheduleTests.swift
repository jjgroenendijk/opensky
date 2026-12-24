// When a pair is checked again (docs/skyrim/ai/detection-schedule.md).

import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyPerception
@testable import OpenSkyPerceptionInterface
import simd
import Testing

@MainActor
struct PerceptionScheduleTests {
    /// The checks of one pair in one second, counted by their sight lines.
    private static func checks(fighting foe: ReferenceKey?) -> Int {
        var observer = PerceptionFixture.observer()
        observer.combatTarget = foe
        let world = FakePerceptionWorld(
            observers: [observer], targets: [PerceptionFixture.target(feet: SIMD3(100, 0, 0))]
        )
        let runtime = PerceptionRuntime(settings: .synthetic, world: world)
        for _ in 0 ..< 60 {
            runtime.advance(by: PerceptionRuntime.fixedStepSeconds)
        }
        return world.lineOfSightQueries.count
    }

    @Test func aFighterChecksItsTargetsMoreOften() {
        #expect(Self.checks(fighting: nil) == 1)
        #expect(Self.checks(fighting: PerceptionFixture.secondGuardKey) == 2)
        #expect(Self.checks(fighting: .player) == 4)
    }

    /// The observer is measured to the player, and the target to the observer.
    @Test func aPairTooFarApartIsNotDetected() {
        let far = SIMD3<Float>(8200, 0, 0), near = SIMD3<Float>(8000, 0, 0)
        func isInRange(_ target: SIMD3<Float>, _ player: SIMD3<Float>?) -> Bool {
            PerceptionSchedule.isInRange(observer: .zero, target: target, player: player)
        }
        #expect(isInRange(near, near))
        #expect(isInRange(near, nil))
        #expect(!isInRange(far, near))
        #expect(!isInRange(near, far))
        let world = FakePerceptionWorld(
            observers: [PerceptionFixture.observer()],
            targets: [PerceptionFixture.target(feet: far)]
        )
        let runtime = PerceptionRuntime(settings: .synthetic, world: world)
        runtime.advance(by: PerceptionRuntime.fixedStepSeconds)
        #expect(runtime.state(observer: PerceptionFixture.guardKey, target: .player) == .unaware)
        #expect(world.lineOfSightQueries.isEmpty)
    }
}
