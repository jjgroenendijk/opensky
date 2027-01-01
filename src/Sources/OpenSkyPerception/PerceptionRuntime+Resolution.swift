import Foundation
import OpenSkyFormatsESM
public import OpenSkyPerceptionInterface
import simd

extension PerceptionRuntime {
    /// This pass as a condition seam: every tracked pair plus every roster
    /// member's position. What the player detects joins it.
    public func resolution() -> DetectionResolution {
        var positions: [ReferenceKey: SIMD3<Float>] = [:]
        for observer in observers {
            positions[observer.key] = observer.feet
        }
        for target in targets {
            positions[target.key] = target.feet
        }
        var resolution = DetectionResolution(
            pairs: pairs.merging(playerPairs) { tracked, stored in
                tracked.breakdown.isPerceiving ? tracked : stored
            }, positions: positions
        )
        let unloaded = UnloadedTargetDetection(
            observers: observerIndex, player: targetIndex[.player]?.feet,
            answers: records.answers, step: stepCount, settings: settings
        )
        resolution.detectsUnloaded = { unloaded.detects($0, at: $1) }
        return resolution
    }
}

/// Detects a target that is not loaded: by the last check, or by the formula without sight,
/// light, and sound
/// (docs/skyrim/scripting/condition-functions-unloaded.md#detecting-an-unloaded-actor).
nonisolated struct UnloadedTargetDetection {
    /// The last result stays this long.
    static let keptSeconds: Float = 3

    let observers: [ReferenceKey: PerceptionObserver]
    let player: SIMD3<Float>?
    let answers: [DetectionPairKey: DetectionRecord]
    let step: Int
    let settings: DetectionSettings

    /// False for an observer that the pass does not run.
    func detects(_ pair: DetectionPairKey, at place: SIMD3<Float>) -> Bool {
        guard let observer = observers[pair.observer] else { return false }
        let kept = Int((Self.keptSeconds / PerceptionRuntime.fixedStepSeconds).rounded())
        if let last = answers[pair], step - last.step <= kept {
            return last.value > 0
        }
        guard PerceptionSchedule.isInRange(
            observer: observer.feet, target: place, player: player
        ) else { return false }
        let target = PerceptionTarget(key: pair.target, feet: place)
        var inputs = DetectionInputs(
            distance: PerceptionSight.distance(observer: observer, target: target)
                / DetectionEventRule.rangeShare(observer: observer, target: pair.target),
            hasLineOfSight: false, isInViewCone: false, isExterior: observer.isExterior,
            noticerSkill: observer.sneakSkill
        )
        inputs.observer = PerceptionRuntime.observerState(observer, judging: target)
        return DetectionFormula.breakdown(inputs: inputs, settings: settings).value > 0
    }
}
