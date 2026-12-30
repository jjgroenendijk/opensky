// `ActorWorldAdapter` built over the started session: it registers its frame steps and
// session events as it is built (docs/opensky/decisions/session-scope.md).

import Foundation
import OpenSkyActors
import OpenSkyActorsInterface
import OpenSkyCells
import OpenSkyCombatInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyMenusInterface
import OpenSkyPerceptionInterface
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyQuestsInterface
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkySessionInterface
public import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

extension ActorWorldAdapter {
    /// Without a stage, as in a test, it registers nothing.
    public convenience init(game: any ActorWorldHosts, stage: SessionStage?) {
        self.init(game: game)
        guard let stage else { return }
        registerActorValues(stage: stage)
        let gameSession = stage.gameSession
        gameSession.worldTick.register(.enabledActors) { [weak self] delta in
            self?.enabledActors.advance(by: delta)
        }
        gameSession.worldTick.register(.farAwayModels) { [weak self, weak gameSession] _ in
            self?.advanceFarAwayModels(camera: gameSession?.freeFlyCamera.position)
        }
    }

    /// Without a camera, as before the session draws, nothing switches.
    func advanceFarAwayModels(camera: SIMD3<Float>?) {
        guard let camera else { return }
        farAwayModels.advance(camera: camera, actors: combatActors())
    }

    private func registerActorValues(stage: SessionStage) {
        let provider = stage.data
        let gameSession = stage.gameSession
        actorList = nil
        // The same test the coordinator makes before it builds its runtime.
        guard provider.actorValueBaselines != nil else { return }
        let settings = provider.gameSettings
        // Chained after the Papyrus VM, so neither unhooks the other. The
        // renderer gates the delta, so a menu-paused frame regenerates nothing.
        gameSession.worldTick.register(.actorValues) { [weak game = self.game] delta in
            game?.actorValues.advance(delta: delta)
        }
        gameSession.frameSteps.register(.actorValues) { [weak self, weak gameSession] _ in
            self?.hudMeters.publishHUDMeters(gameSession: gameSession)
        }
        gameSession.motion.breath = PlayerBreath(settings: BreathSettings.resolve(store: settings))
        gameSession.motion.playerMovement = PlayerSpeedScale.provider(
            settings: settings, game: game
        )
        gameSession.motion.magnetismSighting = { [weak self] ray in
            self?.magnetismSighting(along: ray)
        }
        gameSession.worldTick.register(.breath) { [weak self, weak gameSession] delta in
            guard let gameSession else { return }
            self?.breathStep.advanceBreath(delta: delta, gameSession: gameSession)
            if let self {
                let actors = combatActors()
                breathStep.advanceDamagingWater(
                    delta: delta, actors: actors, marks: &gameSession.motion.waterMarks,
                    holder: actorValueHolder(for:)
                )
                let frame = ActorWaterFrame(
                    delta: delta, breathSeconds: gameSession.motion.breath.settings.breathSeconds,
                    swimSpeed: gameSession.walkController.configuration.swimSpeed.value,
                    playerUnderWater: gameSession.motion.breath.isSubmerged
                )
                ActorWaterReactionsStep(game: breathStep.game).advance(
                    frame, actors: actors, states: &gameSession.motion.actorWater,
                    holder: actorValueHolder(for:)
                )
            }
            if let dressed = self?.game.inventory.teammateTrades.dressWaitingActors() {
                self?.dressing.inventoryWorld.run(InventoryResult((), commands: dressed))
            }
            self?.game.inventory.advanceTorch(
                delta: delta, swimming: gameSession.walkController.isSwimming
            )
        }
    }
}

/// The player's movement speed scale from `SpeedMult`, the worn armour weight, and a drawn
/// weapon (docs/opensky/world/walk-mode.md#speed).
enum PlayerSpeedScale {
    static func provider(
        settings: GameSettingStore, game: any ActorWorldHost
    ) -> @MainActor () -> ActorMovementSpeeds {
        let speeds = MovementSpeedSettings.resolve(store: settings)
        let speedMult = ActorValueIdentity.index(named: "SpeedMult")
        let waterWalking = ActorValueIdentity.index(named: "Water Walking")
        return { [weak game] in
            guard let game else { return ActorMovementSpeeds() }
            let runtime = game.actorValues.runtime
            let mult = speedMult.flatMap { runtime?.value(at: $0, on: .player) } ?? 100
            var result = speeds.movement(
                wornWeight: game.inventory.armourWeights.playerWornArmourWeight,
                weaponDrawn: game.combat.isWeaponDrawn,
                speedMult: mult
            )
            result.walksOnWater = waterWalking
                .flatMap { runtime?.value(at: $0, on: .player) }.map { $0 != 0 } ?? false
            return result
        }
    }
}
