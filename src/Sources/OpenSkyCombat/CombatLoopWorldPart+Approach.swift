// The approach's pace, as the combat loop asks the movement port for it
// (docs/skyrim/combat/approach.md).

import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyPhysics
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

    func walkCombatActor(_ key: ReferenceKey, _ walk: CombatWalk) -> Bool {
        shared.world.movement.walkActor(key, walk)
    }

    func combatStraightWay(
        from start: SIMD3<Float>, to goal: SIMD3<Float>, radius: Float
    ) -> CombatStraightWay {
        shared.world.movement.straightWay(from: start, to: goal, radius: radius)
    }

    func combatFirstReached(of key: ReferenceKey, among goals: [SIMD3<Float>]) -> Int? {
        shared.world.movement.firstReached(of: key, among: goals)
    }

    func combatSpot(
        for key: ReferenceKey, _ search: CombatSpotSearch, where accepts: (SIMD3<Float>) -> Bool
    ) -> SIMD3<Float>? {
        shared.world.movement.spot(for: key, search, where: accepts)
    }

    func combatSees(
        _ target: ReferenceKey, from key: ReferenceKey, standingAt point: SIMD3<Float>
    ) -> Bool {
        guard let actor = combatActor(key: key) else { return false }
        let eye = SIMD3<Float>(0, 0, actor.capsule.eyeHeight * actor.scale)
        let other: SIMD3<Float>
        if target == combatPlayer.key {
            let player = combatPlayer
            other = player.feet + SIMD3(0, 0, player.capsule.eyeHeight * player.scale)
        } else if let seen = combatActor(key: target) {
            other = seen.feet + SIMD3(0, 0, seen.capsule.eyeHeight * seen.scale)
        } else {
            return false
        }
        return combatLineIsOpen(from: point + eye, to: other)
    }

    func combatLineIsOpen(from start: SIMD3<Float>, to end: SIMD3<Float>) -> Bool {
        let way = end - start
        let length = simd_length(way)
        guard length > 0 else { return true }
        return shared.world.movement.sweep(.sphere(
            center: start, radius: Self.sightRadius, direction: way / length,
            maximumDistance: length
        )) == nil
    }

    func combatHalfSide(of key: ReferenceKey) -> Float? {
        shared.world.flatHalfSize(of: key).map {
            $0.max() * (combatActor(key: key)?.scale ?? 1)
        }
    }

    func combatAttackEvents(
        of key: ReferenceKey, right: CombatHandType, left: CombatHandType
    ) -> Set<String>? {
        shared.world.attackEvents(of: key, right: right, left: left)
    }

    func combatAttackTravel(
        of key: ReferenceKey, right: CombatHandType, left: CombatHandType
    ) -> Float {
        shared.world.attackTravel(of: key, right: right, left: left)
    }

    func combatAttackClips(
        of key: ReferenceKey, right: CombatHandType, left: CombatHandType
    ) -> [String: AttackClipReach]? {
        shared.world.attackClips(of: key, right: right, left: left)
    }

    func faceCombatWalk(of key: ReferenceKey, on point: SIMD3<Float>?) {
        shared.world.movement.faceWalk(of: key, on: point)
    }

    func combatPathAhead(of key: ReferenceKey) -> [SIMD3<Float>] {
        shared.world.movement.pathAhead(of: key)
    }

    func combatSideRunSpeeds(of key: ReferenceKey) -> CombatSideSpeeds? {
        shared.world.movement.sideRunSpeeds(of: key)
    }

    func combatMovesSideways(_ key: ReferenceKey) -> Bool {
        shared.world.movement.movesSideways(key)
    }

    /// A line of sight has no width; the sweep needs one.
    private static let sightRadius: Float = 0.1
}
