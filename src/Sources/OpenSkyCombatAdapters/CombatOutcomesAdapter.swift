import OpenSkyActorPresentation
import OpenSkyActorsInterface
import OpenSkyAIPackages
import OpenSkyBehavior
import OpenSkyCamera
import OpenSkyCells
import OpenSkyCombat
public import OpenSkyCombatInterface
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
import OpenSkyQuestsInterface
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState

/// What `CombatOutcomesAdapter` reads from the session.
@MainActor
public protocol CombatOutcomesHost: AnyObject, SendableMetatype {
    var audio: any AudioPort { get }
    var combat: any CombatPort { get }
    var effectsWorld: any EffectsWorldPort { get }
    var hud: any HUDPort { get }
    var perception: any PerceptionPort { get }
    var ragdoll: any RagdollPort { get }
    var scripts: any ScriptPort { get }
    var storyWorld: any StoryWorldPort { get }
    var worldState: any WorldStateStorePort { get }
}

/// Part of `CombatWorldAdapter`, over its own narrow host.
public struct CombatOutcomesAdapter {
    public let game: any CombatOutcomesHost
    public let motion: CombatMotionAdapter
    public let impactEffects: CombatImpactEffectsAdapter
    public let pain: CombatPainAdapter
}

extension CombatOutcomesAdapter {
    /// A record without a sound level sounds at the normal level.
    private func noteSoundEvent(owner: ReferenceKey, level: UInt32?, at position: SIMD3<Float>) {
        guard let runtime = game.perception.runtime else { return }
        let level = level.flatMap(DetectionSoundLevel.init(rawValue:)) ?? .normal
        runtime.noteSoundEvent(
            owner: owner, level: runtime.settings.actionSound(for: level), at: position
        )
    }

    /// Runs what a combat step asked of the session.
    public func run(_ commands: [CombatCommand]) {
        for command in commands {
            switch command {
            case let .showNotification(text): game.hud.showNotification(text)
            case let .showSoundNotification(text, sound):
                game.hud.showNotice(text, sound: sound)
            case let .playImpact(impact, position): motion.playImpact(impact, at: position)
            case let .detectionEvent(owner, level, position):
                noteSoundEvent(owner: owner, level: level, at: position)
            case let .setCombatMusic(active): game.audio.musicDirector?.setCombatActive(active)
            case let .playerAttackedOutsideCombat(use):
                game.storyWorld.notePlayerAct(use == .swing ? .swing : .shot, on: nil)
            case .drewBlood, .muzzleFlash, .placeBloodDecal, .beamLaunched, .strikeSurface:
                showImpact(command)
            case .incrementStat, .playerUsedWeapon: countStat(command)
            case .weaponFired, .rangedKillCam, .playerBowShot: runShot(command)
            case .placeLaunchedHazard, .removeReference, .resetRagdolls, .painReaction,
                 .playerHit, .playerStruck:
                changeWorld(command)
            }
        }
    }

    private func changeWorld(_ command: CombatCommand) {
        switch command {
        case let .placeLaunchedHazard(hazard, position, launch):
            if let key = game.scripts.bridge?.referenceKey(forFormID: hazard) {
                game.effectsWorld.placeLaunchedHazard(key, at: position, launch: launch)
            }
        case let .removeReference(key): game.worldState.reset(key)
        case .resetRagdolls: game.ragdoll.runtime?.reset()
        case let .painReaction(reaction): pain.feelPain(reaction)
        case let .playerHit(attacker, strength): pain.feelHit(by: attacker, strength: strength)
        case let .playerStruck(blocked): pain.feelOwnBlow(blocked: blocked)
        default: return
        }
    }

    private func runShot(_ command: CombatCommand) {
        switch command {
        case let .weaponFired(weapon, shooter, position, firstPerson):
            weaponFired(weapon, by: shooter, at: position, firstPerson: firstPerson)
        case let .rangedKillCam(projectile, target):
            impactEffects.playRangedKillCam(projectile: projectile, target: target)
        case let .playerBowShot(weapon, ammunition, power):
            game.scripts.runtime?.queuePlayerBowShot(
                weapon: weapon, ammunition: ammunition, power: power,
                sunGazing: game.scripts.bridge?.isPlayerSunGazing ?? false
            )
        default: return
        }
    }

    /// The action sound of the weapon, then the `XNAM` sound for the player in first
    /// person, else `SNAM`. A shot itself makes no detection event.
    private func weaponFired(
        _ weapon: FormID, by shooter: ReferenceKey, at position: SIMD3<Float>, firstPerson: Bool
    ) {
        guard let details = game.combat.items?.weapon(weapon)?.details else { return }
        if let runtime = game.perception.runtime {
            runtime.noteActionSound(owner: shooter, level: runtime.settings.actionSound(
                for: details.detectionSoundLevel.flatMap(DetectionSoundLevel.init(rawValue:))
                    ?? .normal
            ))
        }
        let sound = firstPerson
            ? details.firstPersonFireSound ?? details.fireSound : details.fireSound
        guard let sound else { return }
        game.audio.soundDirector?.playSound(formID: sound, source: shooter, at: position)
    }

    private func showImpact(_ command: CombatCommand) {
        switch command {
        case let .drewBlood(hit, target): impactEffects.drewBlood(hit, target: target)
        case let .placeBloodDecal(impact, position, normal):
            impactEffects.placeBloodDecal(impact, at: position, normal: normal)
        case let .strikeSurface(strike, position):
            if impactEffects.showSurfaceStrike(strike, at: position) {
                SurfaceStrikeSounds(motion: motion).playSounds(of: strike, at: position)
            }
        case let .muzzleFlash(visuals, position, direction):
            game.effectsWorld.showMuzzleFlash(visuals, at: position, along: direction)
        case let .beamLaunched(visuals, shooter, position, direction, length):
            guard let model = visuals.model else { return }
            game.effectsWorld.effects.showBeam(LightningBeam(
                model: model,
                light: game.effectsWorld.effects.records.resolve(
                    visuals.light, fromPlugin: game.combat.explosions.itemPlugin
                ),
                caster: shooter, node: nil, origin: position, direction: direction,
                length: length, fullTime: 0, fade: visuals.fadeDuration
            ))
        default: return
        }
    }

    private func countStat(_ command: CombatCommand) {
        switch command {
        case let .incrementStat(name): game.worldState.incrementMiscStat(name)
        case let .playerUsedWeapon(weapon):
            if let key = game.scripts.bridge?.referenceKey(forFormID: weapon) {
                game.worldState.noteFavoriteUse(.weapon, of: key)
            }
        default: return
        }
    }
}
