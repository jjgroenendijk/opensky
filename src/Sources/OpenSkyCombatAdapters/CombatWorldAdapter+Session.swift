// `CombatWorldAdapter` built over the started session: it registers its frame steps and
// session events as it is built (docs/opensky/decisions/session-scope.md).

import OpenSkyActorPresentation
import OpenSkyActorsInterface
import OpenSkyAIPackages
import OpenSkyBehavior
import OpenSkyCamera
import OpenSkyCells
import OpenSkyCombat
import OpenSkyCombatInterface
import OpenSkyCrimeInterface
import OpenSkyDialogueInterface
import OpenSkyEffects
import OpenSkyFactionsInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyMenusInterface
import OpenSkyPerceptionInterface
import OpenSkyPlayer
import OpenSkyProgressionInterface
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyScriptingInterface
import OpenSkySessionInterface
public import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState

extension CombatWorldAdapter {
    /// Without a stage, as in a test, it registers nothing.
    public convenience init(
        game: some CombatWorldHosts,
        stage: SessionStage?
    ) {
        self.init(game: game)
        guard let stage else { return }
        frames.registerCombatMelee(stage: stage)
        frames.registerCombatArchery(stage: stage)
        frames.registerCombatLoop(stage: stage)
        frames.registerStuckProjectileUse()
    }
}

extension CombatFrameSteps {
    func registerStuckProjectileUse() {
        hosts.streamer.activationGate.register(.projectile) { [weak self] target in
            self?.stuckProjectileRefusal(for: target.interaction.reference)
        }
    }

    /// A use of a stuck projectile: the first one plays its disable sound, and one that
    /// cannot be picked up is refused without a notice. Nil for any other reference.
    func stuckProjectileRefusal(for reference: FormID) -> ActivationRefusal? {
        guard
            let key = SpawnedReferenceIdentity.key(for: reference),
            let use = hosts.combat.activateStuckProjectile(key)
        else { return nil }
        if let sound = use.disableSound {
            motion.playSound(sound, at: use.position)
        }
        return use.allowsPickUp ? nil : .stuckProjectile
    }
}

extension CombatWorldAdapter {
    func stuckProjectileRefusal(for reference: FormID) -> ActivationRefusal? {
        frames.stuckProjectileRefusal(for: reference)
    }
}

extension CombatFrameSteps {
    /// The fall damage of a landing, and the player's hard-landing sound. The sound has no
    /// position, and no vanilla record has its name.
    func landPlayer(_ landing: WalkLanding) {
        hosts.combat.applyFall(height: landing.height, speed: landing.speed, to: .player)
        guard let name = hosts.combat.lastFall?.hardLandingSound else { return }
        hosts.gameSession?.soundDirector?.playAnimationSound(
            editorID: name, source: .player, node: nil, at: nil
        )
    }

    func registerCombatMelee(stage: SessionStage) {
        let gameSession = stage.gameSession
        // A frame step, not the audio tick: a swing must resolve with audio off.
        let frameSteps = gameSession.frameSteps
        frameSteps.register(.melee) { [weak self, weak gameSession] _ in
            guard let self, let gameSession else { return }
            let combat = hosts.combat
            let locomotion = gameSession.locomotion
            if gameSession.movementMode.isPlayerControlled {
                combat.notePlayerSneaking(hosts.player.isSneaking)
            }
            if let landing = gameSession.walkController.takeLanding() {
                landPlayer(landing)
            }
            for (name, value) in combat.perkGraphFlagChanges() {
                locomotion.write(.bool(value), to: name)
            }
            let commands = combat.advanceMelee(
                events: locomotion.graphEvents.drain(locomotion.meleeEventConsumer),
                intent: locomotion.meleeIntent,
                isPlayerControlled: gameSession.movementMode.isPlayerControlled
            )
            outcomes.run(commands)
        }
    }

    func registerCombatArchery(stage: SessionStage) {
        let gameSession = stage.gameSession
        // The world tick delivers a zero delta on a menu-paused frame, so an
        // arrow hangs in the air behind an open menu.
        let worldTick = gameSession.worldTick
        worldTick.register(.archery) { [weak self, weak gameSession] delta in
            guard let self, let gameSession else { return }
            let combat = hosts.combat
            let locomotion = gameSession.locomotion
            combat.isTimeSlowed = gameSession.magicTimeScale < 1
            let commands = combat.advanceArchery(
                events: locomotion.graphEvents.drain(locomotion.archeryEventConsumer),
                intent: locomotion.archeryIntent,
                isPlayerControlled: gameSession.movementMode.isPlayerControlled,
                delta: delta
            )
            gameSession.bowZoomTimeScale = combat.bowZoomTimeScale
            let weight = combat.archery?.zoom.weight ?? 0
            if weight != gameSession.bowZoomWeight {
                gameSession.bowZoomWeight = weight
                locomotion.write(.real(weight), to: ArcheryGraphNames.bowZoomAmount)
            }
            outcomes.run(commands)
        }
    }

    func registerCombatLoop(stage: SessionStage) {
        let gameSession = stage.gameSession
        gameSession.worldTick.register(.combatLoop) { [weak self] delta in
            guard let self else { return }
            outcomes.run(hosts.combat.advanceLoop(by: delta))
            updateNPCDrawStates()
        }
    }
}
