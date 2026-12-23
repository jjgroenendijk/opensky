// What a KeepAnEyeOn package reads of its targets
// (docs/skyrim/ai/hold-and-watch-procedures.md).

import OpenSkyActorsInterface
import OpenSkyAIPackages
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPerceptionInterface
import OpenSkySessionInterface
import OpenSkyWorldInterface
import simd

extension AIGuardAdapter {
    private static let smallestRadius: Float = 16
    private static let half: Float = 0.5

    func sight(of actor: ReferenceKey, toward target: ReferenceKey) -> PackageSight {
        guard let pair = game.perception.runtime?.state(observer: actor, target: target) else {
            return PackageSight()
        }
        return PackageSight(
            wasDetected: pair.isDetected || pair.secondsSinceDetected.isFinite,
            hasLineOfSight: pair.hasLineOfSight, isInViewCone: pair.isInViewCone
        )
    }

    /// Half the longer flat side of the actor's record bounds, scaled.
    func radius(of actor: ReferenceKey) -> Float {
        let templates = game.aiRecords?.actorValueBaselines?.resolver?.templates
        guard
            let entry = game.streamer.referenceEntry(key: actor),
            let bounds = templates?
                .actors[ConditionFunctions.baseForm(of: entry).rawValue]?.details.bounds
        else { return Self.smallestRadius }
        let width = Int(bounds.maximum.x) - Int(bounds.minimum.x)
        let depth = Int(bounds.maximum.y) - Int(bounds.minimum.y)
        let scale = game.actorWorld.combatActor(key: actor)?.scale ?? 1
        return max(Self.smallestRadius, Float(max(width, depth)) * Self.half * scale)
    }
}
