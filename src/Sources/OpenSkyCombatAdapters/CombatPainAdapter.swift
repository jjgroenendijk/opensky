public import OpenSkyCombatInterface
import OpenSkyDialogueInterface
import OpenSkyEffects
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyRenderCore
import OpenSkyRendering
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldState

/// What `CombatPainAdapter` reads from the session.
@MainActor
public protocol CombatPainHost: AnyObject, SendableMetatype {
    var cinematicCamera: any CinematicCameraPort { get }
    var controllerRumble: any ControllerRumblePort { get }
    var dialogue: any DialoguePort { get }
    var effects: any EffectsPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var magic: any MagicPort { get }
    var ragdoll: any RagdollPort { get }
    var storyWorld: any StoryWorldPort { get }
}

/// Part of `CombatWorldAdapter`: what a pain reaction shows, plays, and says.
public struct CombatPainAdapter {
    public let game: any CombatPainHost
}

extension CombatPainAdapter {
    func feelsNoPain(_ key: ReferenceKey) -> Bool {
        game.ragdoll.isDownedEssential(key)
            || game.magic.commanded.contains { $0.actor == key && $0.kind == .reanimated }
    }

    /// The player's `GetHit` flash and right-motor rumble; an NPC's Hit line instead.
    /// See docs/skyrim/combat/hit-reactions.md#pain-reaction.
    public func feelPain(_ reaction: PainReaction) {
        let settings = reaction.settings
        guard reaction.actor == .player else {
            if reaction.cause.speaksHitLine {
                speakHitLine(reaction.actor)
            }
            return
        }
        flashGetHit(strength: settings.flashStrength, target: nil)
        game.controllerRumble.pain(
            strength: settings.rumbleStrength,
            seconds: settings.rumbleSeconds
        )
    }

    /// A weapon hit on the player: `GetHit` centred on the attacker, or on the screen centre
    /// for a blocked hit. The controller rumbles with it.
    func feelHit(by attacker: ReferenceKey?, strength: Float) {
        flashGetHit(strength: strength, target: attacker.map { ModifierTarget(actor: $0) })
        game.controllerRumble.weaponHit(.hit(playerIsStruck: true, blocked: attacker == nil))
    }

    /// The player's own blow on another actor rumbles, without a flash.
    func feelOwnBlow(blocked: Bool) {
        game.controllerRumble.weaponHit(.hit(playerIsStruck: false, blocked: blocked))
    }

    /// A `HitShader` text key: `GetHit` centred on the reference that played it, stronger
    /// the nearer it is to the player.
    func flashHitShader(on reference: ReferenceKey, distance: Float, settings: PainSettings) {
        guard let strength = HitShaderKey.strength(distance: distance, settings: settings) else {
            return
        }
        flashGetHit(strength: strength, target: ModifierTarget(actor: reference))
    }

    /// The kill cam stands in for VATS, whose camera skips the flash but not the rumble.
    private func flashGetHit(strength: Float, target: ModifierTarget?) {
        guard let gameSession = game.gameSession, !game.cinematicCamera.isPlaying else { return }
        let modifier = ReferenceKey.plugin(
            name: EffectsBasePlugin.name.lowercased(),
            objectID: PainReaction.getHitModifier.rawValue
        )
        game.effects.startTargetedModifier(
            modifier, strength: strength, target: target, on: &gameSession.imageSpace
        )
    }

    private func speakHitLine(_ actor: ReferenceKey) {
        let now = game.storyWorld.sceneSeconds
        guard
            let id = game.dialogue.combatLine(.combatHit, speaker: actor, now: now),
            let info = game.dialogue.runtime?.dialogue.info(id)
        else { return }
        let seconds = game.storyWorld.lineDuration(of: info, speaker: actor)
        game.storyWorld.speak(
            info: id, speaker: actor, lookAt: nil, seconds: seconds ?? SceneLine.defaultSeconds
        )
    }
}
