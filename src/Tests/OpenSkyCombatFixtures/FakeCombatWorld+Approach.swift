// What the fake world records of the approach's pace.

public import OpenSkyActorsInterface
public import OpenSkyCombat
public import OpenSkyCombatInterface
public import OpenSkyFormatsESM

extension FakeCombatWorld {
    @discardableResult
    public func repaceCombatActor(
        _ key: ReferenceKey, to _: SIMD3<Float>, pace: CombatPace
    ) -> Bool {
        repaces.append((key, pace))
        return movementSucceeds
    }

    public func combatTargetVelocity(of key: ReferenceKey) -> SIMD3<Float> {
        targetVelocities[key] ?? .zero
    }

    public func combatAimPoint(of aim: NPCSpellAim, at _: ReferenceKey) -> SIMD3<Float>? {
        liveAim(aim)
    }

    public func combatGraphSeconds(
        until _: String, after _: String, on _: ReferenceKey
    ) -> Float? {
        graphSeconds
    }

    public func combatPathPoint(of key: ReferenceKey) -> SIMD3<Float>? {
        pathPoints[key]
    }

    public func combatPathEnd(of key: ReferenceKey, to _: SIMD3<Float>) -> SIMD3<Float>? {
        pathEnds[key]
    }

    public func combatStandsOnNavmesh(_ key: ReferenceKey) -> Bool {
        !offNavmesh.contains(key)
    }

    public func walkCombatActor(_ key: ReferenceKey, _ walk: CombatWalk) -> Bool {
        walks.append((key, walk))
        return moveCombatActor(key, to: walk.goal, pace: walk.pace, within: walk.tolerance)
    }

    public func combatStraightWay(
        from start: SIMD3<Float>, to goal: SIMD3<Float>, radius _: Float
    ) -> CombatStraightWay {
        straightWays(start, goal)
    }

    public func combatSideRunSpeeds(of key: ReferenceKey) -> CombatSideSpeeds? {
        sideSpeeds[key]
    }

    public func combatMovesSideways(_: ReferenceKey) -> Bool {
        walksSideways
    }

    public func combatLineIsOpen(from start: SIMD3<Float>, to end: SIMD3<Float>) -> Bool {
        lineIsOpen(start, end)
    }

    public func combatAttackClips(
        of key: ReferenceKey, right _: CombatHandType, left _: CombatHandType
    ) -> [String: AttackClipReach]? {
        attackClips[key]
    }
}
