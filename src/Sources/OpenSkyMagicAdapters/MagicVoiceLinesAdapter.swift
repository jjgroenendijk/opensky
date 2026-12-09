import OpenSkyDialogueInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkySessionInterface

/// What `MagicVoiceLinesAdapter` reads from the session.
@MainActor
public protocol MagicVoiceLinesHost: AnyObject, SendableMetatype {
    var dialogue: any DialoguePort { get }
    var storyWorld: any StoryWorldPort { get }
}

/// Part of `MagicWorldAdapter`: the voice power lines a shouting NPC speaks.
public struct MagicVoiceLinesAdapter {
    public let game: any MagicVoiceLinesHost
}

extension MagicVoiceLinesAdapter {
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
