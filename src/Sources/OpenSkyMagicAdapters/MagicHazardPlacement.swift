import OpenSkyEffects
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagic
import OpenSkyMagicInterface
import OpenSkyPhysics
public import OpenSkySessionInterface
import simd

/// What `MagicHazardPlacement` reads from the session.
@MainActor
public protocol MagicHazardHost: AnyObject, SendableMetatype {
    var effectsWorld: any EffectsWorldPort { get }
    var hazardWorld: any HazardWorldPort { get }
    var hazards: any HazardPort { get }
}

/// Places a spell's hazard at a point.
@MainActor
struct MagicHazardPlacement {
    let game: any MagicHazardHost

    @discardableResult
    func placeHazard(
        _ hazard: ReferenceKey, at point: SIMD3<Float>, along direction: SIMD3<Float>,
        madeBy maker: HazardMaker
    ) -> Bool {
        guard let spec = game.hazardWorld.hazardSpec(for: hazard) else { return false }
        var placement = HazardPlacement(
            id: game.effectsWorld.nextHazardKey(), spec: spec, position: point
        )
        placement.maker = maker
        if spec.alignsToSurface, let ground = game.hazardWorld.groundHit(below: point) {
            placement.surface = HazardSurface(normal: ground.normal, path: direction)
        }
        game.hazards.spawn(placement)
        return true
    }
}
