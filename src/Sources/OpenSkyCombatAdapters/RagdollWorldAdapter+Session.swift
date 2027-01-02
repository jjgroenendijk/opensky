// `RagdollWorldAdapter` built over the started session: it registers its frame steps and
// session events as it is built (docs/opensky/decisions/session-scope.md).

import OpenSkyActorPresentation
import OpenSkyActorsInterface
import OpenSkyAIPackages
import OpenSkyCells
import OpenSkyCombat
import OpenSkyCombatInterface
import OpenSkyCrimeInterface
import OpenSkyEffects
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyMenusInterface
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyRendering
import OpenSkyScriptingInterface
import OpenSkySessionInterface
public import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

extension RagdollWorldAdapter {
    /// Without a stage, as in a test, it registers nothing.
    public convenience init(
        game: some RagdollWorldHosts,
        stage: SessionStage?
    ) {
        self.init(game: game)
        guard let stage else { return }
        registerRagdoll(stage: stage)
        let streamer = stage.streamer
        stage.gameSession.motion.characterBodies = { [weak self, weak streamer] feet in
            guard let self, let streamer else { return [] }
            let standing = streamer.actors.npcStandingActors?() ?? []
            return characterBodies(standing: standing, around: feet) { excluded in
                streamer.actors.npcMovement.characterBodies(
                    standing: standing, feetHeight: feet.z, excluding: excluded
                )
            }
        }
    }

    private func registerRagdoll(stage: SessionStage) {
        let gameSession = stage.gameSession
        let worldTick = gameSession.worldTick
        worldTick.register(.ragdoll) { [weak self, weak gameSession] delta in
            guard let ragdoll = self?.game.ragdoll, let gameSession else { return }
            let locomotion = gameSession.locomotion
            self?.run(ragdoll.advance(
                events: locomotion.graphEvents.drain(locomotion.ragdollEventConsumer),
                controls: locomotion.ragdollGraphControls,
                delta: delta
            ))
            self?.settleArrivedRagdolls()
            self?.playerFall.advancePlayerDeath(delta: delta)
            if let streamer = self?.game.streamer {
                ragdoll.runtime?.solveLinks(to: &streamer.dynamicBodies, frameTime: delta)
            }
            // A pose is relative to the actor's place, which this tick just moved to its body.
            self?.run(ragdoll.publishPoses())
        }
    }

    /// In the tick in which the loose bodies settle behind a loading screen, corpses do too.
    func settleArrivedRagdolls() {
        let streamer = game.streamer
        guard streamer.dynamicBodies.arrival == .settled else { return }
        game.ragdoll.runtime?.settle { key in
            streamer.referenceEntry(key: key)?.placedActor?.skipsSettling == true
        }
    }
}
