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

    @discardableResult
    func moveCombatActor(
        _ key: ReferenceKey, to point: SIMD3<Float>, pace: CombatPace?, within tolerance: Float
    ) -> Bool {
        shared.world.movement.moveActor(key, to: point, pace: pace, within: tolerance)
    }

    func combatActionEvent(_ name: String, of key: ReferenceKey) -> String? {
        shared.world.movement.actionEvent(name, of: key)
    }

    func combatPathPoint(of key: ReferenceKey) -> SIMD3<Float>? {
        shared.world.movement.pathPoint(of: key)
    }

    func combatPathEnd(of key: ReferenceKey, to point: SIMD3<Float>) -> SIMD3<Float>? {
        shared.world.movement.pathEnd(of: key, to: point)
    }

    func combatStandsOnNavmesh(_ key: ReferenceKey) -> Bool {
        shared.world.movement.standsOnNavmesh(key)
    }

    func combatHoldPlace(of key: ReferenceKey) -> CombatHoldPlace? {
        guard var place = shared.world.movement.packageHoldPlace(of: key) else { return nil }
        if let half = shared.world.flatHalfSize(of: key) {
            let scale = combatActor(key: key)?.scale ?? 1
            place.actorRadius = max(CombatHoldPlace.smallestActorRadius, half.max() * scale)
        }
        return place
    }

    func combatWalkRunSpeeds(of key: ReferenceKey) -> CombatWalkRunSpeeds? {
        shared.world.movement.walkRunSpeeds(of: key)
    }
}
