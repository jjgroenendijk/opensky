// Whether the player has room to get off a mount, whether an actor of a pair has room at its mark
// (docs/skyrim/animation/paired-animations.md#the-test-for-room), and where a rider of a flying
// mount lands
// (docs/skyrim/world/riding.md#the-test-before-the-player-gets-off).

import OpenSkyFormatsCore
public import OpenSkyPhysics
public import OpenSkyRenderCore
import simd

nonisolated public struct DismountRoom {
    /// The deepest overlap that still counts as free, and its share of the body's radius.
    static let allowedOverlap: Float = 7
    static let allowedRadiusShare: Float = 0.9
    /// How far above the ground a rider of a flying mount is put.
    static let flyingLift: Float = 30

    public typealias Ground = (SIMD2<Float>) -> TerrainGroundSample?

    let capsule: PlayerCapsule
    let sampleGround: Ground
    let query: CapsuleWorldCollider.CandidateQuery

    public init(
        capsule: PlayerCapsule, sampleGround: @escaping Ground,
        collisionQuery: @escaping CapsuleWorldCollider.CandidateQuery
    ) {
        self.capsule = capsule
        self.sampleGround = sampleGround
        query = collisionQuery
    }

    /// Whether the body fits with its feet at `place`, and nothing stops it on the straight way
    /// from the saddle.
    public func isFree(_ place: SIMD3<Float>, from saddle: SIMD3<Float>) -> Bool {
        let collider = CapsuleWorldCollider(capsule: capsule)
        let blocking = { (bounds: ModelBounds) in query(bounds).filter(\.blocksDismount) }
        let limit = min(Self.allowedOverlap, Self.allowedRadiusShare * capsule.radius)
        return collider.deepestOverlap(at: place, query: blocking) <= limit
            && terrainOverlap(at: place).depth <= limit
            && !collider.isStopped(from: saddle, displacement: place - saddle, query: blocking)
            && !terrainStops(from: saddle, to: place)
    }

    /// Whether an actor of a pair fits with its feet at `mark`, turned to `yaw`, and stands in
    /// nothing now. A wall it only passes on the way to the mark does not count.
    public func isFree(
        mark: SIMD3<Float>, from place: SIMD3<Float>, yaw: Float, longBody: LongBodyShape?
    ) -> Bool {
        let body = longBody.map { CapsuleWorldCollider(longBody: $0, axes: BodyAxes(yaw: yaw)) }
            ?? CapsuleWorldCollider(capsule: capsule)
        let blocking = { (bounds: ModelBounds) in query(bounds).filter(\.blocksDismount) }
        let limit = min(Self.allowedOverlap, Self.allowedRadiusShare * capsule.radius)
        return terrainOverlap(at: mark).depth <= limit && [mark, place].allSatisfy {
            body.deepestOverlap(at: $0, query: blocking) <= limit
        }
    }

    /// The feet of a rider that leaves a flying mount at `feet`: above the ground that lies
    /// within one body height, else the same.
    public func placeUnderFlyingMount(_ feet: SIMD3<Float>) -> SIMD3<Float> {
        let top = feet.z + capsule.height
        let reach = 2 * capsule.height
        let sweep = ShapeSweepQuery.sphere(
            center: SIMD3(feet.x, feet.y, top), radius: 0, direction: SIMD3(0, 0, -1),
            maximumDistance: reach
        )
        let ray = RaySegment(
            origin: SIMD3(feet.x, feet.y, top), direction: SIMD3(0, 0, -1), maximumDistance: reach
        )
        let floor = query(sweep.bounds).filter(\.catchesFlyingRider)
            .compactMap { $0.firstTouch(ofSphere: 0, along: ray)?.z }.max()
        let land = sampleGround(SIMD2(feet.x, feet.y)).flatMap { sample in
            !sample.isHidden && sample.height <= top && sample.height >= top - reach
                ? sample.height : nil
        }
        guard let ground = [floor, land].compactMap(\.self).max() else { return feet }
        return SIMD3(feet.x, feet.y, ground + Self.flyingLift)
    }

    /// The land has no collision shape, so its slope at the feet stands in for it.
    private func terrainOverlap(
        at feet: SIMD3<Float>
    ) -> (depth: Float, normal: SIMD3<Float>) {
        guard let land = sampleGround(SIMD2(feet.x, feet.y)), !land.isHidden else {
            return (0, SIMD3(0, 0, 1))
        }
        let gap = (feet.z + capsule.radius - land.height) * land.normal.z
        return (max(capsule.radius - gap, 0), land.normal)
    }

    private func terrainStops(from start: SIMD3<Float>, to end: SIMD3<Float>) -> Bool {
        let way = end - start
        let steps = max(1, Int((simd_length(way) / max(capsule.radius * 0.5, 1)).rounded(.up)))
        return (0 ... steps).contains { step in
            let touch = terrainOverlap(at: start + way * (Float(step) / Float(steps)))
            return touch.depth > 0 && simd_dot(touch.normal, way) < 0
        }
    }
}
