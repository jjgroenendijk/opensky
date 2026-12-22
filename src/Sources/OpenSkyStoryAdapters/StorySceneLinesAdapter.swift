public import Foundation
import OpenSkyActorPresentation
import OpenSkyActorsInterface
import OpenSkyAIPackages
import OpenSkyAudio
import OpenSkyCells
import OpenSkyConditions
import OpenSkyCrime
import OpenSkyDialogue
public import OpenSkyDialogueInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMenusInterface
import OpenSkyQuests
import OpenSkyQuestsInterface
public import OpenSkyRendering
import OpenSkyRuntimeState
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldConditions
import OpenSkyWorldInterface
import OpenSkyWorldState
public import simd

/// What `StorySceneLinesAdapter` reads from the session.
@MainActor
public protocol StorySceneLinesHost: AnyObject, SendableMetatype {
    var audio: any AudioPort { get }
    var dialogue: any DialoguePort { get }
    var dialogueWorld: any DialogueWorldPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var faceMorphs: any FaceMorphPort { get }
    var headTracking: any HeadTrackingPort { get }
    var renderer: (any RendererPort)? { get }
    var streamer: any CellStreamerPort { get }
    var subtitles: any SubtitlePort { get }
    var idles: any IdlePort { get }
    /// The pose the actor's clip holds now, keyed by bone name. Nil without a loaded rig.
    func animatedPose(for key: ReferenceKey) -> [String: float4x4]?
}

/// Part of `StoryWorldAdapter`, over its own narrow host.
public struct StorySceneLinesAdapter {
    public let game: any StorySceneLinesHost
    public let state: StoryPartState
    public let now: () -> Date
}

extension StorySceneLinesAdapter {
    /// The line's seconds plus `fGameplayVoiceFilePadding`, the gap before the next line.
    /// A speaker with no loaded body ends the line at once, as the reference game does.
    public func hasLoadedBody(_ actor: ReferenceKey) -> Bool {
        actor == .player || game.streamer.residentActorEntry(key: actor) != nil
    }

    /// How far from the player a conversation speaker may stand
    /// (docs/skyrim/dialogue/conversation-scenes.md).
    static let conversationPlayerDistance: Float = 3000

    public func isFarFromPlayer(_ actor: ReferenceKey) -> Bool {
        guard
            actor != .player,
            let place = game.dialogueWorld.headPosition(of: actor),
            let player = game.dialogueWorld.headPosition(of: .player)
        else { return false }
        return simd_distance(place, player) > Self.conversationPlayerDistance
    }

    /// True while the actor sits down or stands up, in a seat or a bed.
    public func isChangingSeat(_ actor: ReferenceKey) -> Bool {
        switch game.idles.furnitureResolution.uses[actor]?.sitState {
        case .loading, .readyToSit, .readyToStand: true
        case .sitting, .notSitting, nil: false
        }
    }

    /// The game's limit before a scene line, for the speaker's head: 20 degrees, and 80 while
    /// the speaker walks (docs/skyrim/dialogue/conversation-scenes.md).
    static let standingFaceDegrees: Float = 20
    static let walkingFaceDegrees: Float = 80
    /// A target further to the side than this cannot be tracked, so the line does not wait.
    static let trackedSideDegrees: Float = 120
    static let fullTurnDegrees: Float = 360

    public func sceneSpeakerFaces(
        _ speaker: ReferenceKey, _ listener: ReferenceKey, isPartner: Bool
    ) -> Bool {
        let waits = waitsForHead(speaker, listener, isPartner: isPartner)
        if waits {
            state.turningSpeakers.insert(speaker)
        }
        return !waits
    }

    /// Runs the scenes for one frame, then lets go of each speaker whose line no longer
    /// waits for its turn, as when its scene was stopped.
    func runTurning(_ scenes: () -> [SceneCommand]) -> [SceneCommand] {
        let before = state.turningSpeakers
        state.turningSpeakers = []
        let commands = scenes()
        for speaker in before.subtracting(state.turningSpeakers).sorted() {
            _ = game.streamer.releaseActorFacing(speaker)
        }
        return commands
    }

    private func waitsForHead(
        _ speaker: ReferenceKey, _ listener: ReferenceKey, isPartner: Bool
    ) -> Bool {
        guard
            speaker != .player, !(isResting(speaker) && isResting(listener)),
            let turns = turns(of: speaker, to: listener)
        else { return false }
        let isWalking = game.streamer.isActorWalking(speaker)
        let limit = isWalking ? Self.walkingFaceDegrees : Self.standingFaceDegrees
        guard abs(turns.head) > MatrixMath.radians(fromDegrees: limit) else { return false }
        let side = MatrixMath.radians(fromDegrees: Self.trackedSideDegrees)
        guard
            isPartner || abs(turns.body) <= side,
            game.headTracking.isLookOutOfRange(turn: turns.body, for: speaker)
        else { return false }
        return turnsBody(speaker, toHeading: turns.heading)
    }

    private struct SpeakerTurns {
        let head: Float
        let body: Float
        let heading: Float
    }

    /// True for an NPC in a seat or a bed. A pair of them talks without a turn.
    private func isResting(_ actor: ReferenceKey) -> Bool {
        actor != .player && game.idles.furnitureResolution.uses[actor]?.sitState == .sitting
    }

    /// Asks the body to turn, which carries the head round. A seated body stays, and its line
    /// waits all the same. False only when there is no body to turn.
    private func turnsBody(_ speaker: ReferenceKey, toHeading heading: Float) -> Bool {
        guard !game.streamer.isActorWalking(speaker), !isResting(speaker) else { return true }
        return game.streamer.turnActor(
            speaker, toHeading: heading,
            within: MatrixMath.radians(fromDegrees: Self.standingFaceDegrees)
        ) != nil
    }

    /// The flat turns from the speaker's head and body to its listener, and the heading of the
    /// line between them. Nil when either has no loaded body, or the speaker no posed head.
    private func turns(
        of speaker: ReferenceKey, to listener: ReferenceKey
    ) -> SpeakerTurns? {
        guard
            let from = game.dialogueWorld.headPosition(of: speaker),
            let to = game.dialogueWorld.headPosition(of: listener),
            let front = game.animatedPose(for: speaker)?[HeadTrackingCore.headBone]?.columns.1,
            let facing = facing(of: speaker)
        else { return nil }
        let circle = MatrixMath.radians(fromDegrees: Self.fullTurnDegrees)
        let heading = atan2(to.x - from.x, to.y - from.y)
        let body = (heading - facing).remainder(dividingBy: circle)
        let headFacing = atan2(front.x, front.y) - game.headTracking.headTurn(of: speaker)
        return SpeakerTurns(
            head: (body - headFacing).remainder(dividingBy: circle), body: body, heading: heading
        )
    }

    private func facing(of actor: ReferenceKey) -> Float? {
        game.streamer.npcTransform(for: actor)?.placement.rotation.z
            ?? game.streamer.referenceEntry(key: actor)?.placedActor?.placement.rotation.z
    }

    public func lineDuration(of info: TopicInfo, speaker: ReferenceKey) -> Float? {
        if nonActorPosition(of: speaker) != nil {
            return nonActorSeconds(of: info, speaker: speaker)
                .map { $0 + max(game.dialogue.speechTimers.speechDelay, 0) }
        }
        guard hasLoadedBody(speaker) else { return 0 }
        return spokenSeconds(of: info, voiceType: voiceTypeName(of: speaker))
    }

    /// How long the text of a talking object stays: its sound with the padding, without the
    /// pause before the sound. Nil while its voice file loads.
    func nonActorSeconds(of info: TopicInfo, speaker: ReferenceKey) -> Float? {
        let speech = game.dialogue.speechTimers
        let voice = voiceTypeName(of: speaker)
        return state.voiceTimer.map {
            $0.nonActorDuration(of: info, voiceType: voice, speech: speech)
        } ?? speech.nonActorLineSeconds(soundSeconds: nil)
    }

    /// The time an actor with this voice needs for the line. Nil while its voice file loads.
    func spokenSeconds(of info: TopicInfo, voiceType: String?) -> Float? {
        let texts = responseTexts(of: info)
        let speech = game.dialogue.speechTimers
        let seconds = state.voiceTimer.map {
            $0.duration(
                of: info, voiceType: voiceType, texts: texts, speech: speech
            )
        } ?? SceneCore.lineDuration(texts: texts, speech: speech)
        let subtype = game.dialogue.index?.topic(ofInfo: info.formID)?.subtype
        let unpadded = subtype.map(SpeechTimerSettings.unpaddedSubtypes.contains) ?? false
        return seconds.map { unpadded ? $0 : speech.padded($0) }
    }

    /// Shows the line's text when the player stands near `place`, or when the line forces it.
    func showSubtitle(of info: TopicInfo?, from place: SIMD3<Float>?, seconds: Float) {
        let player = game.gameSession?.walkController.feetPosition
        let distance = place.flatMap { place in player.map { simd_distance($0, place) } }
        game.subtitles.sayAround(
            info.map { responseTexts(of: $0).compactMap(\.self).joined(separator: " ") } ?? "",
            placement: SubtitlePlacement(
                distance: distance, forced: info?.flags.contains(.forceSubtitle) == true
            ),
            seconds: Double(seconds), now: now().timeIntervalSinceReferenceDate
        )
    }

    public func isInVoiceRange(of info: TopicInfo, speaker: ReferenceKey) -> Bool {
        game.audio.isInVoiceRange(speaker, options: SpokenLineOptions(info))
    }

    /// A shared INFO (`DNAM`) says its target's text.
    private func responseTexts(of info: TopicInfo) -> [String?] {
        let info = game.dialogue.index?.responseSource(ofInfo: info.formID) ?? info
        let strings = game.dialogue.strings
        return info.responses.map { response in
            strings.flatMap { response.resolvedText(using: $0) }
        }
    }

    /// The `VTCK` editor ID, which names the voice folder.
    /// Where a speaker that is a loaded reference but not an actor stands, such as a
    /// talking activator. Nil for an actor.
    func nonActorPosition(of speaker: ReferenceKey) -> SIMD3<Float>? {
        guard
            speaker != .player, let entry = game.streamer.referenceEntry(key: speaker),
            entry.placedActor == nil, let placed = entry.placedReference
        else { return nil }
        return placed.placement.position
    }

    private func voiceTypeName(of speaker: ReferenceKey) -> String? {
        guard
            let voice = game.dialogueWorld.residentVoiceTypes()[speaker]
            ?? game.streamer.referenceEntry(key: speaker).flatMap({
                game.streamer.interactionVoiceType(reference: $0.formID)
            }),
            let record = game.dialogue.index?.voiceType(voice)
        else { return nil }
        return record.editorID
    }

    /// The voice files `speaker` says `info` with, in response order. Empty
    /// without game data or a known voice type.
    public func voicePaths(of info: FormID, speaker: ReferenceKey) -> [String] {
        voicePaths(of: info, voiceType: voiceTypeName(of: speaker))
    }

    func voicePaths(of info: FormID, voiceType: String?) -> [String] {
        guard
            let voiceLocator = state.voiceLocator,
            let record = voiceLocator.dialogue.info(info),
            let voiceType
        else { return [] }
        return voiceLocator.lines(info: record, voiceType: voiceType).map(\.path)
    }

    /// A speaker that is not loaded has no body to speak from, so its line is neither
    /// heard nor subtitled. The scene still times the line.
    public func run(_ commands: [SceneCommand]) {
        for case let .speak(line) in commands {
            LineStart(owner: self).startLine(
                info: line.info,
                speaker: line.speaker,
                lookAt: line.lookAt,
                seconds: line.seconds,
                checksRange: line.checksVoiceRange
            )
        }
    }

    /// Gives each loaded face the emotion of its scene, and takes it back when the actor
    /// left the scene.
    func showSceneEmotions(_ emotions: [ReferenceKey: SceneEmotion]) {
        for (actor, _) in state.sceneFaces where emotions[actor] == nil {
            state.sceneFaces[actor] = nil
            guard let face = face(of: actor) else { continue }
            game.faceMorphs.setSceneEmotion(nil, value: 0, on: face)
        }
        for (actor, emotion) in emotions where state.sceneFaces[actor] != emotion {
            guard let face = face(of: actor) else { continue }
            state.sceneFaces[actor] = emotion
            game.faceMorphs.setSceneEmotion(
                TopicInfo.ResponseEmotion(rawValue: emotion.type), value: emotion.value, on: face
            )
        }
    }

    private func face(of actor: ReferenceKey) -> FormID? {
        game.streamer.referenceEntry(key: actor)?.placedActor?.formID
    }

    /// Says an already recorded line outside the menu, looking at the player.
    public func say(_ id: FormID, speaker: ReferenceKey) {
        guard let info = game.dialogue.runtime?.dialogue.info(id) else { return }
        let seconds = lineDuration(of: info, speaker: speaker) ?? SceneLine.defaultSeconds
        startLine(info: id, speaker: speaker, lookAt: .player, seconds: seconds)
    }

    /// Says an AI line, such as a hello or a combat bark. It is dropped while the speaker
    /// still talks or its voice still loads (docs/skyrim/animation/lip-sync.md#what-stops-a-line).
    public func speak(
        info id: FormID,
        speaker: ReferenceKey,
        lookAt: ReferenceKey?,
        seconds: Float
    ) {
        guard !game.audio.isSpeaking(speaker) else { return }
        startLine(info: id, speaker: speaker, lookAt: lookAt, seconds: seconds)
    }

    /// Voices, subtitles, and shows one line, as a scene or a script's `Say` does. A line
    /// the speaker still says is cut. The lip track starts now; the voice waits out
    /// `fSpeechDelay` and the track's lead.
    public func startLine(
        info id: FormID,
        speaker: ReferenceKey,
        lookAt: ReferenceKey?,
        seconds: Float,
        inPlayersHead: Bool = false
    ) {
        LineStart(owner: self).startLine(
            info: id,
            speaker: speaker,
            lookAt: lookAt,
            seconds: seconds,
            inPlayersHead: inPlayersHead
        )
    }

    public func playResponseIdles(of info: FormID, speaker: ReferenceKey, listener: ReferenceKey?) {
        guard
            let dialogue = game.dialogue.runtime?.dialogue,
            let source = dialogue.responseSource(ofInfo: info)
        else { return }
        let resolver = dialogue.sourceResolver(ofInfo: source.formID)
        let responses = source.responses
        if let idle = responses.lazy.compactMap(\.speakerIdle).first.flatMap(resolver.resolve) {
            game.idles.fireIdle(idle, on: speaker, ignoringConditions: true)
        }
        if
            let listener, listener != speaker,
            let idle = responses.lazy.compactMap(\.listenerIdle).first.flatMap(resolver.resolve)
        {
            game.idles.fireIdle(idle, on: listener, ignoringConditions: true)
        }
    }
}

extension StorySceneLinesAdapter {
    /// Starts one scene line: its voice, its lip movement, and its head track.
    struct LineStart {
        let owner: StorySceneLinesAdapter
    }
}

extension StorySceneLinesAdapter.LineStart {
    /// `GetDialogueTarget`: a line at an actor sets the speaker's target. A line at a thing,
    /// or at nobody, keeps the old one.
    private func noteAddressed(_ target: ReferenceKey?, by speaker: ReferenceKey, seconds: Float) {
        guard
            let target, target != speaker,
            target == .player
            || owner.game.streamer.referenceEntry(key: target)?.placedActor != nil
        else { return }
        owner.state.addressed[speaker] = (target, owner.state.sceneSeconds + Double(seconds))
    }

    func startLine(
        info id: FormID,
        speaker: ReferenceKey,
        lookAt: ReferenceKey?,
        seconds: Float,
        checksRange: Bool = true,
        inPlayersHead: Bool = false
    ) {
        noteAddressed(lookAt, by: speaker, seconds: seconds)
        guard
            let head = owner.game.dialogueWorld.headPosition(of: speaker)
            ?? owner.nonActorPosition(of: speaker)
        else { return }
        let info = owner.game.dialogue.runtime?.dialogue.info(id)
        var options = info.map(SpokenLineOptions.init) ?? .standard
        options.speechDelay = Double(max(owner.game.dialogue.speechTimers.speechDelay, 0))
        options.checksRange = checksRange
        if inPlayersHead {
            options = options.inPlayersHead()
        }
        owner.game.audio.speak(
            owner.voicePaths(of: id, speaker: speaker), speaker: speaker, options: options
        )
        if let lookAt {
            owner.game.headTracking.setLookTarget(
                lookAt, for: speaker, seconds: seconds, dialogue: true
            )
        }
        if
            let response = info?.responses.first,
            let face = owner.game.streamer.referenceEntry(key: speaker)?.placedActor?.formID
        {
            owner.game.faceMorphs.showEmotion(
                response.emotion, value: response.emotionValue, on: face,
                now: owner.game.renderer?.animationTime ?? 0, seconds: seconds
            )
        }
        owner.playResponseIdles(of: id, speaker: speaker, listener: lookAt)
        // The player's own lines never get a subtitle.
        guard speaker != .player else { return }
        let isObject = owner.nonActorPosition(of: speaker) != nil
        let textSeconds = isObject
            ? info.flatMap { owner.nonActorSeconds(of: $0, speaker: speaker) } : nil
        owner.showSubtitle(of: info, from: head, seconds: textSeconds ?? seconds)
    }
}
