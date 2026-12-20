// A water walker stands on the water, and a horse holds its swim depth. See
// docs/skyrim/physics/ground-and-water-contact.md#water-walkers.

public import OpenSkyGameData
public import OpenSkyPhysics
import OpenSkyRenderCore
import simd

nonisolated extension ActorMovementSpeeds {
    public var swimBody: SwimBody {
        if walksOnWater { return .waterWalker }
        return holdsSwimDepth ? .holdsDepth : .normal
    }
}

nonisolated extension WalkController {
    /// `sampler` with the water at each point raised to a floor at the water walker's rest
    /// depth, so the capsule stands on the water as on ground.
    public static func waterWalkerGround(
        _ sampler: @escaping GroundSampler, surface: @escaping (SIMD2<Float>) -> Float?
    ) -> GroundSampler {
        { position in
            let ground = sampler(position)
            guard
                let floor = SwimRule.waterWalkerFloor(
                    surface: surface(position), ground: ground?.height
                ),
                floor > ground?.height ?? -.infinity
            else { return ground }
            return TerrainGroundSample(height: floor, normal: SIMD3(0, 0, 1))
        }
    }
}
