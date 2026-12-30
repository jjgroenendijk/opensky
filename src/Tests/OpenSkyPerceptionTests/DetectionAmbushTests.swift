// The ambush term: an observer that runs an Ambush package notices its ambush target
// more, and hears it as if in line of sight (docs/skyrim/ai/detection.md#ambush-packages).

import OpenSkyFormatsESM
@testable import OpenSkyPerception
@testable import OpenSkyPerceptionInterface
import OpenSkyPhysics
import simd
import Testing

struct DetectionAmbushTests {
    private let settings = DetectionSettings.synthetic

    @Test func theAmbushTargetAddsToTheWeightAndOthersAddTheNonTargetValue() {
        var inputs = DetectionInputs(distance: 0, noticerSkill: 40)
        #expect(DetectionFormula.noticerFactor(inputs: inputs, settings: settings) == 20)
        inputs.observer.ambush = .target
        #expect(DetectionFormula.noticerFactor(inputs: inputs, settings: settings) == 70)
        inputs.observer.ambush = .other
        #expect(DetectionFormula.noticerFactor(inputs: inputs, settings: settings) == 20)
        var tuned = settings
        tuned.ambushNonTargetMod = MovementSetting(value: -0.25, source: "test")
        #expect(DetectionFormula.noticerFactor(inputs: inputs, settings: tuned) == 15)
    }

    @Test func theAmbushTargetIsHeardAsIfInLineOfSight() {
        var inputs = DetectionInputs(distance: 0, hasLineOfSight: false, gait: .walk)
        let muffled = DetectionFormula.soundFactor(inputs: inputs, settings: settings)
        inputs.observer.ambush = .target
        let heard = DetectionFormula.soundFactor(inputs: inputs, settings: settings)
        #expect(abs(muffled - heard * settings.soundLosMult.value) < 1e-4)
        #expect(heard > muffled)
    }

    private static func target(at feet: SIMD3<Float>) -> PerceptionTarget {
        var target = PerceptionTarget(key: .player, feet: feet)
        target.bodyRadius = 20
        target.bodyHeight = 120
        return target
    }

    @Test func aPlaceReachesItsRadiusAndTheBodyOfTheTarget() {
        let area = DetectionAmbushArea.within(center: .zero, radius: 100)
        #expect(area.contains(Self.target(at: SIMD3(120, 0, 0))))
        #expect(!area.contains(Self.target(at: SIMD3(121, 0, 0))))
    }

    /// From 30 units below the feet to 30 above the head the height is left out.
    @Test(arguments: [(30, true), (-150, true), (31, false), (-151, false)])
    func theHeightCountsOnlyAwayFromTheBody(feet: Float, matches: Bool) {
        let area = DetectionAmbushArea.within(center: .zero, radius: 0)
        #expect(area.contains(Self.target(at: SIMD3(20, 0, feet))) == matches)
    }

    @Test func theOtherAreasNameTheirTargets() {
        let far = Self.target(at: SIMD3(9000, 0, 0))
        #expect(DetectionAmbushArea.everyone.contains(far))
        #expect(DetectionAmbushArea.holding([.player]).contains(far))
        #expect(!DetectionAmbushArea.holding([.generated(1)]).contains(far))
        #expect(!DetectionAmbushArea.unmatched.contains(far))
    }
}
