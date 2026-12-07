// `DragonFlightWorldAdapter` built over the started session: it registers its frame steps and
// session events as it is built (docs/decisions/session-scope.md).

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
        game: some DragonFlightWorldHost & DragonFlightCandidatesHost,
        stage: SessionStage?
    ) {
        self.init(game: game)
        guard let stage else { return }
        FlightSetup.registerDragonFlight(self, stage: stage)
    }
}

extension DragonFlightWorldAdapter {
    /// Registers the flight tick and picks its clips.
    struct FlightSetup {
        let owner: DragonFlightWorldAdapter
    }
}

extension DragonFlightWorldAdapter.FlightSetup {
    static func registerDragonFlight(
        _ owner: DragonFlightWorldAdapter, stage: SessionStage
    ) {
        let gameSession = stage.gameSession
        gameSession.worldTick.register(.dragonFlight) { [weak owner] delta in
            owner?.game.dragonFlight.tick(deltaTime: delta)
        }
    }

    func clips(
        _ action: String, for actor: ReferenceKey, target: ReferenceKey?
    ) -> [DragonLandingClip] {
        let direction = owner.game.actorGraphs
            .variable(named: DragonFlightGraphNames.tweenEntryDirection, on: actor)?.realValue
        let variables = direction.map {
            [
                DragonFlightGraphNames.tweenEntryDirection:
                    DragonFlightGraphNames.tweenEntryDirectionKey($0)
            ]
        } ?? [:]
        let clips = owner.game.idleWorld.idles
            .actionClips(action, for: actor, target: target, variables: variables)
        let scale = owner.game.streamer.referenceEntry(key: actor)?.placedActor?.scale ?? 1
        return clips.map { clip in
            DragonLandingClip(
                event: clip.event, travel: (clip.travel?.travel ?? .zero) * scale,
                seconds: clip.travel?.seconds ?? 0
            )
        }
    }
}
