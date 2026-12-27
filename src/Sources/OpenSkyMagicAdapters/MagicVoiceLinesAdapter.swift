import OpenSkyDialogueInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
public import OpenSkySessionInterface

/// What `MagicVoiceLinesAdapter` reads from the session.
@MainActor
public protocol MagicVoiceLinesHost: AnyObject, SendableMetatype {
    var actorGraphs: any ActorGraphPort { get }
    var dialogue: any DialoguePort { get }
    var gameSession: (any GameSessionPort)? { get }
    var idleWorld: any IdleWorldPort { get }
    var magic: any MagicPort { get }
    var storyWorld: any StoryWorldPort { get }
}

/// Part of `MagicWorldAdapter`: the voice actions and the voice power lines
/// of a shouting actor.
public struct MagicVoiceLinesAdapter {
    public let game: any MagicVoiceLinesHost
}

extension MagicVoiceLinesAdapter {
    /// Runs a command of the voice. False for every other command.
    func voice(_ command: MagicCommand) -> Bool {
        switch command {
        case let .voicePowerLine(subtype, actor): speakVoicePower(subtype, by: actor)
        case let .voiceAction(action, actor): performVoice(action, on: actor)
        default: return false
        }
        return true
    }

    /// Sends the event that the action's idle tree picks for this body. A failed start is
    /// ignored; a failed release breaks the shout off (docs/skyrim/magic/shouts.md#voice-actions).
    private func performVoice(_ action: VoiceAction, on actor: ReferenceKey) {
        let event = game.idleWorld.idles.actionEvent(action.rawValue, for: actor)
        let isTaken = event.map { event in
            actor == .player
                ? game.gameSession?.locomotion.raiseGraphEvent(named: event) ?? false
                : game.actorGraphs.raise(event, on: actor)
        } ?? false
        if action == .release, !isTaken {
            game.magic.shoutVoice.voiceReleaseFailed(of: actor)
        }
    }

    func speakVoicePower(_ subtype: FourCC, by actor: ReferenceKey) {
        let now = game.storyWorld.sceneSeconds
        guard
            let id = game.dialogue.npcLine(.voicePower(subtype), speaker: actor, now: now),
            let info = game.dialogue.runtime?.dialogue.info(id)
        else { return }
        let seconds = game.storyWorld.lineDuration(of: info, speaker: actor)
        game.storyWorld.speak(
            info: id, speaker: actor, lookAt: nil, seconds: seconds ?? SceneLine.defaultSeconds
        )
    }
}
