import OpenSkyEffects
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagic
import OpenSkyMagicInterface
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
    func placeHazard(_ hazard: ReferenceKey, at point: SIMD3<Float>) -> Bool {
        guard let spec = game.hazardWorld.store?.spec(for: hazard) else { return false }
        game.hazards.spawn(HazardPlacement(
            id: game.effectsWorld.nextHazardKey(), spec: spec, position: point
        ))
        return true
    }
}
