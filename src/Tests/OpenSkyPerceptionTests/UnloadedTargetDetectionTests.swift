// What an observer detects of an actor that is not loaded
// (docs/skyrim/scripting/condition-functions-unloaded.md#detecting-an-unloaded-actor).

import OpenSkyFeaturesTesting
import OpenSkyFormatsESM
@testable import OpenSkyPerception
@testable import OpenSkyPerceptionInterface
import simd
import Testing

struct UnloadedTargetDetectionTests {
    private static let pair = DetectionPairKey(
        observer: PerceptionFixture.guardKey, target: PerceptionFixture.secondGuardKey
    )

    private func detects(
        skill: Float, distance: Float, player: SIMD3<Float>? = nil,
        last: DetectionRecord? = nil, step: Int = 1000
    ) -> Bool {
        UnloadedTargetDetection(
            observers: [Self.pair.observer: PerceptionObserver(
                key: Self.pair.observer, feet: .zero, isExterior: true, name: "Guard",
                sneakSkill: skill
            )],
            player: player, answers: last.map { [Self.pair: $0] } ?? [:], step: step,
            settings: .synthetic
        ).detects(Self.pair, at: SIMD3(distance, 0, 0))
    }

    @Test func onlyTheSkillOfTheObserverReachesAnUnloadedTarget() {
        #expect(detects(skill: 50, distance: 1150))
        #expect(!detects(skill: 50, distance: 1250))
        #expect(detects(skill: 100, distance: 2340))
        #expect(!detects(skill: 100, distance: 2450))
        #expect(!detects(skill: 30, distance: 1))
    }

    @Test func theLastResultStaysForThreeSeconds() {
        let found = DetectionRecord(value: 20, step: 1000)
        #expect(detects(skill: 15, distance: 6000, last: found, step: 1180))
        #expect(!detects(skill: 15, distance: 6000, last: found, step: 1181))
        let missed = DetectionRecord(value: -5, step: 1000)
        #expect(!detects(skill: 100, distance: 100, last: missed, step: 1100))
    }

    @Test func anObserverFarFromThePlayerOrOutsideThePassDetectsNothing() {
        #expect(!detects(skill: 100, distance: 100, player: SIMD3(9000, 0, 0)))
        let nobody = UnloadedTargetDetection(
            observers: [:], player: nil, answers: [:], step: 0, settings: .synthetic
        )
        #expect(!nobody.detects(Self.pair, at: .zero))
    }
}
