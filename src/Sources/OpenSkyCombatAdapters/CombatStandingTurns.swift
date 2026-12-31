// The turns an actor makes with its weapon outside a fight
// (docs/skyrim/ai/path-animations.md#turns-on-the-spot).

import OpenSkyCombat
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

struct CombatStandingTurns {
    let game: any CombatMotionHost

    func turnActor(_ key: ReferenceKey, toHeading heading: Float, as turn: CombatTurn) {
        guard
            !game.headTracking.holdsBody(key),
            turn != .warning || !game.streamer.isActorTurning(key)
        else { return }
        let race = game.effectsWorld.race(of: key)?.details.properties?.angularTolerance
        _ = game.streamer.turnActor(
            key, toHeading: heading,
            within: MatrixMath.radians(fromDegrees: turn.degrees(raceAngular: race)),
            pace: turn == .aimedWeapon ? .faceTarget : .package
        )
    }
}
