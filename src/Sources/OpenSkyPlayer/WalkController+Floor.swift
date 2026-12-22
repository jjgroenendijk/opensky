// Placing the capsule on the ground under a camera that a teleport or a mode switch
// left at any height.

public import OpenSkyPhysics
import OpenSkyRenderCore
import simd

nonisolated extension WalkController {
    /// `sampleGround` answering a repeat of its last position from memory. A step samples
    /// where it aims and where it lands, which is the same place unless something blocked it.
    static func remembering(_ sampleGround: @escaping GroundSampler) -> GroundSampler {
        var last: (position: SIMD2<Float>, sample: TerrainGroundSample?)?
        return { position in
            if let last, last.position == position {
                return last.sample
            }
            let sample = sampleGround(position)
            last = (position, sample)
            return sample
        }
    }

    /// `sampleGround` without the land of a "no landscape" world that lies over `head`: it
    /// must not lift a body under it to its top.
    public static func withoutCeilings(
        _ sampleGround: @escaping GroundSampler, head: Float
    ) -> GroundSampler {
        { position in
            sampleGround(position).flatMap { $0.isCeiling(over: head) ? nil : $0 }
        }
    }

    /// How far below the eye a placement looks for ground: deeper than any drop in Skyrim's
    /// exteriors, so a teleport from high above still lands.
    public static let groundSearchDepth: Float = 16384

    /// The ground a placement stands the feet on: the highest walkable surface, terrain or
    /// collision, at or below the eye. Nil when nothing under the spot has loaded.
    public func groundBelowEye(
        sampleGround: GroundSampler,
        query: CapsuleWorldCollider.CandidateQuery
    ) -> Float? {
        let spot = SIMD2(feetPosition.x, feetPosition.y)
        let eye = cameraPosition.z
        let terrain = sampleGround(spot).flatMap { $0.isCeiling(over: eye) ? nil : $0.height }
        let support = CapsuleWorldCollider(capsule: capsule).stepSupport(
            at: spot,
            minimumHeight: eye - Self.groundSearchDepth,
            maximumHeight: eye,
            query: query
        )?.height
        let below = [terrain, support].compactMap(\.self).filter { $0 <= eye }.max()
        if let below, eye - below <= Self.underWorldDrop {
            return below
        }
        // A surface above and no ground near below means the spot is under the world, such
        // as under the landscape or below a city's streets: stand on top of it.
        let supportAbove = CapsuleWorldCollider(capsule: capsule).stepSupport(
            at: spot,
            minimumHeight: eye,
            maximumHeight: eye + Self.groundSearchDepth,
            query: query
        )?.height
        let above = [terrain, supportAbove].compactMap(\.self).filter { $0 > eye }.max()
        return above ?? below ?? terrain
    }

    /// The deepest drop below a placed eye that still counts as the ground under it when
    /// a surface lies above the eye. A deeper drop means the spot is under the world.
    public static let underWorldDrop: Float = 4096

    /// Stands the feet on `groundBelowEye`, so a teleport or a mode switch puts them on
    /// the ground instead of dropping them from the placed height.
    @discardableResult
    public mutating func standOnGround(
        sampleGround: GroundSampler,
        query: CapsuleWorldCollider.CandidateQuery,
        water: (SIMD3<Float>) -> WaterReading? = { _ in nil }
    ) -> Bool {
        guard let ground = groundBelowEye(sampleGround: sampleGround, query: query) else {
            return false
        }
        var feet = feetPosition
        feet.z = ground
        // Water deep enough to swim in floats the player at the resting depth, as a swimmer.
        if
            let surface = water(feet)?.surface,
            SwimRule.submersion(surface: surface, feetHeight: ground, bodyHeight: capsule.height)
            >= SwimRule.swimSubmersion
        {
            feet.z = max(
                ground,
                SwimRule.restingFeetHeight(surface: surface, bodyHeight: capsule.height)
            )
        }
        reset(cameraPosition: feet + SIMD3<Float>(0, 0, capsule.eyeHeight))
        return true
    }
}
