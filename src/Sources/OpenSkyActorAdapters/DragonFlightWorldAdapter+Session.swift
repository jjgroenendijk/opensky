// `DragonFlightWorldAdapter` built over the started session: it registers its frame steps and
// session events as it is built (docs/opensky/decisions/session-scope.md).

import OpenSkyActorPresentation
import OpenSkyActors
import OpenSkyAIPackages
import OpenSkyBehavior
import OpenSkyCells
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyScriptingInterface
import OpenSkySessionInterface
public import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

extension DragonFlightWorldAdapter {
    /// Without a stage, as in a test, it registers nothing.
    public convenience init(
        game: some DragonFlightWorldHost & DragonFlightCandidatesHost & DragonGrabBodiesHost,
        stage: SessionStage?
    ) {
        self.init(game: game)
        guard let stage else { return }
        stage.gameSession.worldTick.register(.dragonFlight, FlightSetup.flightStep(self))
    }
}

extension DragonFlightWorldAdapter {
    /// Registers the flight tick and picks its clips.
    struct FlightSetup {
        let owner: DragonFlightWorldAdapter
    }
}

extension DragonFlightWorldAdapter.FlightSetup {
    /// The world tick step that moves every flying dragon.
    static func flightStep(_ owner: DragonFlightWorldAdapter) -> (Float) -> Void {
        { [weak owner] delta in
            owner?.game.dragonFlight.tick(deltaTime: delta)
        }
    }

    func clips(
        _ action: String, for actor: ReferenceKey, target: ReferenceKey?
    ) -> [DragonLandingClip] {
        owner.game.idleWorld.idles
            .actionClips(action, for: actor, target: target, variables: variables(of: actor))
            .map { clip($0.event, travel: $0.travel, of: actor) }
    }

    /// The entry direction that the graph blends the clips of a landing or a grab at.
    func variables(of actor: ReferenceKey) -> [String: Float] {
        let direction = owner.game.actorGraphs
            .variable(named: DragonFlightGraphNames.tweenEntryDirection, on: actor)?.realValue
        return direction.map {
            [
                DragonFlightGraphNames.tweenEntryDirection:
                    DragonFlightGraphNames.tweenEntryDirectionKey($0)
            ]
        } ?? [:]
    }

    func clip(
        _ event: String, travel: IdleClipTravel?, of actor: ReferenceKey
    ) -> DragonLandingClip {
        let scale = owner.game.streamer.referenceEntry(key: actor)?.placedActor?.scale ?? 1
        return DragonLandingClip(
            event: event, travel: (travel?.travel ?? .zero) * scale,
            seconds: travel?.seconds ?? 0
        )
    }
}
