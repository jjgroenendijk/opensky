public import OpenSkyCombatInterface
import OpenSkyDialogueInterface
import OpenSkyEffects
import OpenSkyFormatsESM
import OpenSkyGameData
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
    var storyWorld: any StoryWorldPort { get }
}

/// Part of `CombatWorldAdapter`: what a pain reaction shows, plays, and says.
public struct CombatPainAdapter {
    public let game: any CombatPainHost
}

extension CombatPainAdapter {
    /// The player's `GetHit` flash and right-motor rumble; an NPC's Hit line instead.
    /// See docs/engine/hit-reactions.md#pain-reaction.
    public func feelPain(_ reaction: PainReaction) {
        let settings = reaction.settings
        guard reaction.actor == .player else {
            if reaction.cause.speaksHitLine {
                speakHitLine(reaction.actor)
            }
            return
        }
        // The kill cam stands in for VATS, whose camera skips the flash but not the rumble.
        if let gameSession = game.gameSession, !game.cinematicCamera.isPlaying {
            let modifier = ReferenceKey.plugin(
                name: EffectsBasePlugin.name.lowercased(),
                objectID: PainReaction.getHitModifier.rawValue
            )
            game.effects.startModifier(
                modifier, strength: settings.flashStrength, on: &gameSession.imageSpace
            )
        }
        game.controllerRumble.pain(
            strength: settings.rumbleStrength,
            seconds: settings.rumbleSeconds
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
