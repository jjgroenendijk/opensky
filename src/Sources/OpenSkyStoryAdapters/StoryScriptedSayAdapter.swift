// `ObjectReference.Say`: how a script's line sounds depends on how near its speaker is
// (docs/skyrim/scripting/papyrus-world-reads.md#say).

import OpenSkyActorsInterface
import OpenSkyAudio
import OpenSkyCombatInterface
import OpenSkyDialogue
import OpenSkyDialogueInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMenusInterface
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorldState

/// What `StoryScriptedSayAdapter` reads from the session.
@MainActor
public protocol StoryScriptedSayHost: AnyObject, SendableMetatype {
    var actorWorld: any ActorWorldPort { get }
    var aiWorld: any AIWorldPort { get }
    var audio: any AudioPort { get }
    var dialogue: any DialoguePort { get }
    var menuWorld: any MenuWorldPort { get }
    var scripts: any ScriptPort { get }
    var streamer: any CellStreamerPort { get }
    var worldState: any WorldStateStorePort { get }
}

/// Part of `StoryWorldAdapter`, over its own narrow host.
struct StoryScriptedSayAdapter {
    enum Speaker: Equatable {
        /// An actor with a loaded body, which is what the High AI level needs.
        case nearActor
        case awayActor(base: FormID)
        case thing
    }

    let game: any StoryScriptedSayHost
    let sceneLines: StorySceneLinesAdapter

    /// The first line of the topic whose conditions pass. An actor speaks as itself, and a
    /// dead one says nothing, loaded or not; another reference picks the line as `speakAs`.
    func say(
        topic: FormID, speaker: ReferenceKey, speakAs: ReferenceKey?, inPlayersHead: Bool
    ) -> Bool {
        let kind = kind(of: speaker)
        let voice = kind == .thing ? speakAs ?? speaker : speaker
        guard
            maySpeak(speaker, kind: kind),
            let runtime = game.dialogue.runtime,
            let offer = runtime.topics(linked: [topic], speaker: voice).offers.first,
            attempt({ try runtime.pick(offer.info, speaker: voice) }) != nil,
            let info = runtime.dialogue.info(offer.info)
        else { return false }
        deliver(info, by: speaker, as: voice, kind: kind, inPlayersHead: inPlayersHead)
        return true
    }

    /// The line of a near actor is dropped while it still talks or its last one still loads.
    func maySpeak(_ speaker: ReferenceKey, kind: Speaker) -> Bool {
        !isDead(speaker) && (kind != .nearActor || !game.audio.isSpeaking(speaker))
    }

    /// The stored death counts for an actor that is not loaded.
    private func isDead(_ speaker: ReferenceKey) -> Bool {
        game.actorWorld.combatActor(key: speaker)?.isDead == true
            || game.worldState.component(ActorDeathState.self, for: speaker)?.isDead == true
    }

    /// The flag has no effect on a near actor, which speaks with its own mouth. An actor far
    /// away is silent without it, and only the fragments of its line run.
    func deliver(
        _ info: TopicInfo, by speaker: ReferenceKey, as voice: ReferenceKey? = nil, kind: Speaker,
        inPlayersHead: Bool
    ) {
        if case let .awayActor(base) = kind {
            guard inPlayersHead else {
                sceneLines.runScripts([.begin, .end], of: info.formID, speaker: voice ?? speaker)
                return
            }
            game.dialogue.noteSpoken(info.responses, by: speaker, greetsPlayer: false)
            let voiceType = game.menuWorld.voiceType(ofBase: base)
                .flatMap { game.dialogue.index?.voiceType($0)?.editorID }
            let seconds = sceneLines.spokenSeconds(of: info, voiceType: voiceType)
                ?? SceneLine.defaultSeconds
            sceneLines.voice(
                OutsideLine(
                    info: info.formID, speaker: speaker, voice: voice ?? speaker,
                    parts: sceneLines.silentParts(of: info, seconds: seconds)
                ),
                paths: sceneLines.voicePaths(of: info.formID, voiceType: voiceType),
                options: SpokenLineOptions(info).inPlayersHead()
                    .timed(speechDelay: 0, padding: sceneLines.padding(of: info))
            )
            sceneLines.showSubtitle(
                of: info, from: game.aiWorld.packageActorPosition(speaker), seconds: seconds
            )
            return
        }
        let seconds = sceneLines.lineDuration(of: info, speaker: speaker) ?? SceneLine
            .defaultSeconds
        sceneLines.startLine(
            info: info.formID, speaker: speaker, lookAt: nil, seconds: seconds, voice: voice,
            inPlayersHead: inPlayersHead && kind == .thing
        )
    }

    func kind(of speaker: ReferenceKey) -> Speaker {
        if speaker == .player || game.streamer.residentActorEntry(key: speaker) != nil {
            return .nearActor
        }
        guard
            let base = game.scripts.bridge?.baseObject(of: speaker),
            game.menuWorld.race(ofBase: base) != nil
        else { return .thing }
        return .awayActor(base: base)
    }
}
