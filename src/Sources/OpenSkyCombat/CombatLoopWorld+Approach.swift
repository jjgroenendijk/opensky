// A world without movers, a navmesh, and packages gives no walk and run speed, no area to
// hold, and a free way everywhere.

public import OpenSkyActorsInterface
public import OpenSkyCombatInterface
public import OpenSkyFormatsESM
import simd

/// The ground the fighters stand on: the walks of the movement loop, and what a long attack
/// or a sight line meets.
@MainActor
public protocol CombatGround: AnyObject {
    /// Starts a walk of the movement loop. False when no path reaches its goal.
    func walkCombatActor(_ key: ReferenceKey, _ walk: CombatWalk) -> Bool
    /// How far a body of `radius` gets on a straight walk over the navmesh.
    func combatStraightWay(
        from start: SIMD3<Float>, to goal: SIMD3<Float>, radius: Float
    ) -> CombatStraightWay
    /// The index of the place in `goals` that a path of `key` reaches first.
    func combatFirstReached(of key: ReferenceKey, among goals: [SIMD3<Float>]) -> Int?
    /// The first navmesh spot on the cheapest way that passes `search` and `accepts`.
    func combatSpot(
        for key: ReferenceKey, _ search: CombatSpotSearch, where accepts: (SIMD3<Float>) -> Bool
    ) -> SIMD3<Float>?
    /// Whether nothing solid stands between the eyes of `target` and those of `key` when `key`
    /// stands at `point`.
    func combatSees(
        _ target: ReferenceKey, from key: ReferenceKey, standingAt point: SIMD3<Float>
    ) -> Bool
    /// Keeps the face of a walking `key` on `point`, or with nil on its way.
    func faceCombatWalk(of key: ReferenceKey, on point: SIMD3<Float>?)
    /// Whether the movement type of `key` can walk and run to both sides.
    func combatMovesSideways(_ key: ReferenceKey) -> Bool
    /// The points `key`'s walk still passes. Empty when it does not walk.
    func combatPathAhead(of key: ReferenceKey) -> [SIMD3<Float>]
    /// The run speeds of `key` to its sides before its reference scale, or nil when unknown.
    func combatSideRunSpeeds(of key: ReferenceKey) -> CombatSideSpeeds?
    /// Whether nothing solid stands between two points.
    func combatLineIsOpen(from start: SIMD3<Float>, to end: SIMD3<Float>) -> Bool
    /// Half the actor's larger flat size, scaled. Nil when its body has no bounds.
    func combatHalfSide(of key: ReferenceKey) -> Float?
    /// The first clip of each attack `key`'s project has at these hand types, by its
    /// lowercased event. Nil while that data is not loaded.
    func combatAttackClips(
        of key: ReferenceKey, right: CombatHandType, left: CombatHandType
    ) -> [String: AttackClipReach]?
}

extension CombatLoopWorld {
    @discardableResult
    public func moveCombatActor(
        _ key: ReferenceKey, to point: SIMD3<Float>, pace: CombatPace?, within _: Float
    ) -> Bool {
        moveCombatActor(key, to: point, pace: pace)
    }

    public func combatHoldPlace(of _: ReferenceKey) -> CombatHoldPlace? {
        nil
    }

    public func combatWalkRunSpeeds(of _: ReferenceKey) -> CombatWalkRunSpeeds? {
        nil
    }

    public func walkCombatActor(_ key: ReferenceKey, _ walk: CombatWalk) -> Bool {
        moveCombatActor(key, to: walk.goal, pace: walk.pace, within: walk.tolerance)
    }

    public func combatStraightWay(
        from _: SIMD3<Float>, to _: SIMD3<Float>, radius _: Float
    ) -> CombatStraightWay {
        .free
    }

    public func combatFirstReached(of _: ReferenceKey, among _: [SIMD3<Float>]) -> Int? {
        nil
    }

    public func combatSpot(
        for _: ReferenceKey, _: CombatSpotSearch, where _: (SIMD3<Float>) -> Bool
    ) -> SIMD3<Float>? {
        nil
    }

    public func combatSees(
        _: ReferenceKey, from _: ReferenceKey, standingAt _: SIMD3<Float>
    ) -> Bool {
        true
    }

    public func combatHalfSide(of _: ReferenceKey) -> Float? {
        nil
    }

    public func faceCombatWalk(of _: ReferenceKey, on _: SIMD3<Float>?) {}

    public func combatPathAhead(of key: ReferenceKey) -> [SIMD3<Float>] {
        combatPathPoint(of: key).map { [$0] } ?? []
    }

    public func combatSideRunSpeeds(of _: ReferenceKey) -> CombatSideSpeeds? {
        nil
    }

    public func combatMovesSideways(_: ReferenceKey) -> Bool {
        true
    }
}
