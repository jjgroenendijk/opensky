// The approach's pace, as the combat loop asks the movement port for it
// (docs/skyrim/combat/approach.md).

import OpenSkyCombatInterface
import OpenSkyFormatsESM
import simd

extension CombatLoopWorldPart {
    @discardableResult
    func repaceCombatActor(_ key: ReferenceKey, to point: SIMD3<Float>, pace: CombatPace) -> Bool {
        shared.world.movement.repaceActor(key, to: point, pace: pace)
    }

    func combatWalkRunSpeeds(of key: ReferenceKey) -> CombatWalkRunSpeeds? {
        shared.world.movement.walkRunSpeeds(of: key)
    }
}
