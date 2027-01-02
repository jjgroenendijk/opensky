// The Papyrus natives `ScriptActorBindingsAdapter` fills as the bridge is built.

import OpenSkyActorPresentation
import OpenSkyAIPackages
import OpenSkyCells
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyEffects
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyMenusInterface
import OpenSkyPerceptionInterface
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyQuestsInterface
import OpenSkyRendering
import OpenSkyRuntimeState
public import OpenSkyScripting
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkyWeather
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

extension ScriptActorBindingsAdapter {
    /// A boss is enabled when its own state and its enable parents say so; one no cell
    /// holds reads its saved enable state.
    private func bossEnabled(bridge: PapyrusWorldStateBridge) -> (ReferenceKey) -> Bool {
        { [weak game = self.game, weak bridge] boss in
            guard let streamer = game?.streamer, let world = bridge?.worldState else {
                return true
            }
            let enable = EnableParentResolver(
                delta: { world.delta(for: $0) },
                parent: { streamer.enableParent(formID: $0) }
            )
            return streamer.referenceEntry(key: boss).map { enable.isEnabled($0) }
                ?? (world.component(ReferenceEnableState.self, for: boss)?.isEnabled != false)
        }
    }

    /// Fills these natives as the bridge is built.
    public func fillActorNatives(bridge: PapyrusWorldStateBridge) {
        bridge.natives.actor
            .actorValueRuntime = { [weak game = self.game] in game?.actorValues.runtime }
        bridge.natives.actor.ragdollRuntime = { [weak game = self.game] in game?.ragdoll.runtime }
        bridge.natives.actor.tryHeldDeath = { [weak game = self.game] in
            game?.ragdoll.tryHeldDeath(of: $0) ?? false
        }
        bridge.natives.actor.navmeshTilt = { [weak game = self.game] actor, position, heading in
            game?.streamer.actors.navmeshTilt(of: actor, at: position, heading: heading) ?? .zero
        }
        bridge.natives.actor.combatRuntime = { [weak game = self.game] in game?.combat.loop }
        bridge.natives.crime.noteAttackSeen = { [weak game = self.game] victim in
            game?.combat.loop?.noteAttackSeen(by: .player, on: victim)
        }
        bridge.natives.actor.stopPlayerRest = { [weak game = self.game] in
            game?.menuScreens.sleepWait.stopRest()
        }
        bridge.natives.actor.endAlert = { [weak game = self.game, weak resets = self.resets] in
            game?.crime.endAlert(of: $0)
            resets?.factions.forgetAnger(of: $0)
        }
        bridge.natives.actor.forgetSeenCrimes = { [weak game = self.game] in
            game?.crime.forgetSeenCrimes(by: $0)
        }
        bridge.natives.actor.markBeingArrested = { [weak game = self.game] in
            game?.crime.markBeingArrested()
        }
        bridge.natives.actor.inventoryWasReset = { [weak resets = self.resets] in
            resets?.inventory.teammateTrades.actorReset($0)
        }
        bridge.natives.actor.forgetCrimes = { [weak game = self.game] in
            game?.crime.forgetCrimes(against: $0)
        }
        // The same answer as the condition `IsWeaponMagicOut` reads.
        bridge.natives.actor.weaponDrawState = { [weak game = self.game] key in
            guard key != .player else { return game?.combat.melee?.state.drawState }
            guard let loop = game?.combat.loop else { return nil }
            return loop.drawState(of: key)
        }
        bridge.natives.actor.isBossEnabled = bossEnabled(bridge: bridge)
        NativeFills.fillSession(
            bridge: bridge,
            game: game,
            bindings: (skyBindings, physicsBindings)
        )
        NativeFills.fillPerception(bridge: bridge, game: game)
    }
}

extension ScriptActorBindingsAdapter {
    /// The session and perception natives, each filled from the session's systems.
    enum NativeFills {
        static func fillSession(
            bridge: PapyrusWorldStateBridge, game: any ScriptActorBindingsHost,
            bindings: (sky: ScriptSkyBindingsAdapter, physics: ScriptPhysicsBindingsAdapter)
        ) {
            let skyBindings = bindings.sky
            let physicsBindings = bindings.physics
            bridge.natives.session.conditionData = { [weak game] in
                game?.runtimeStateWorld.conditionData() ?? .empty
            }
            bridge.natives.session.currentPackage = { [weak game] actor in
                game?.packages.runtime?.currentPackage(for: actor)?.package.formID
            }
            bridge.natives.session
                .packageTemplate = { [weak game] package in
                    game?.packages.template(of: package)
                }
            bridge.natives.session.encounterLevel = { [weak game] key, difficulty in
                game?.actorValues.runtime?.baselines.leveling.encounterLevel(
                    of: key, cell: game?.streamer.cellLocation(of: key), difficulty: difficulty
                )
            }
            bridge.natives.session.lockEncounterLevel = { [weak game] key in
                game?.actorValues.runtime?.baselines.leveling.lockLevel(
                    of: key, cell: game?.streamer.cellLocation(of: key)
                )
            }
            bridge.natives.session.cellFog = { [sky = skyBindings] cell, change in
                sky.changeFog(change, in: cell)
            }
            bridge.natives.session.havokMass = { [weak game] key in
                if let body = game?.streamer.dynamicBodies.body(for: key) {
                    return body.definition.mass
                }
                return game?.ragdoll.runtime?.world.ragdolls.first { $0.key == key }?
                    .instance.bodies.reduce(0) { $0 + $1.definition.mass }
            }
            bridge.natives.session.awaitsRebuild = { [weak game] cell in
                game?.streamer.awaitsRebuild(of: cell) == true
            }
            let physics = physicsBindings
            bridge.natives.session.publishTranslationPoses = { [weak bridge] poses in
                physics.publishTranslations(poses, moves: bridge?.runState.translations ?? [:])
            }
        }

        static func fillPerception(
            bridge: PapyrusWorldStateBridge,
            game: any ScriptActorBindingsHost
        ) {
            bridge.natives.perception
                .detection = { [weak game] in game?.perception.perceptionResolution() }
            bridge.natives.perception.lightLevel = { [weak game] actor in
                game?.aiWorld.scriptLightLevel(of: actor)
            }
            bridge.natives.perception.livePosition = { [weak game] key in
                guard let game else { return nil }
                guard key != .player
                else { return game.gameSession?.locomotion.status.feetPosition }
                return game.actorWorld.combatActor(key: key)?.feet
            }
            bridge.natives.perception.liveTransform = { [weak game] key in
                game?.streamer.npcTransform(for: key)
            }
        }
    }
}
