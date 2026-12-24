import Foundation
import OpenSkyActorPresentation
import OpenSkyAIPackages
import OpenSkyAudio
import OpenSkyDialogue
import OpenSkyDialogueInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsSWF
import OpenSkyGameData
import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyPlayer
import OpenSkyRendering
import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState

/// What `DialogueMenuController.SpeechAdapter` reads from the session.
@MainActor
protocol DialogueMenuSpeechHost: AnyObject, SendableMetatype {
    var audio: any AudioPort { get }
    var dialogue: any DialoguePort { get }
    var dialogueCamera: any DialogueCameraPort { get }
    var dialogueWorld: any DialogueWorldPort { get }
    var faceMorphs: any FaceMorphPort { get }
    var headTracking: any HeadTrackingPort { get }
    var hud: any HUDPort { get }
    var menuMode: any MenuModePort { get }
    var renderer: (any RendererPort)? { get }
    var storyWorld: any StoryWorldPort { get }
    var streamer: any CellStreamerPort { get }
    var subtitles: any SubtitlePort { get }
}

/// A speaker after its menu closed.
struct PartedSpeaker {
    let key: ReferenceKey
    /// Its voice was heard since the last line ended.
    var sounds: Bool
    /// The parting line that waits for the end of the voice.
    var farewell: FormID?
}

extension DialogueMenuController {
    /// Part of `DialogueMenuController`, over its own narrow host.
    struct SpeechAdapter {
        unowned let owner: DialogueMenuController
        unowned let game: any DialogueMenuSpeechHost
    }
}

extension DialogueMenuController.SpeechAdapter {
    /// docs/skyrim/dialogue/mode.md#the-countdown
    private static let holdingEmotion = 50

    func close(_ close: ConversationClose) {
        guard owner.isOpen else { return }
        owner.isOpen = false
        owner.awaitsScript = false
        let partsLeft = owner.model.line.map { $0.count - $0.index - 1 } ?? 0
        if let speaker = owner.model.speakerKey {
            game.headTracking.clearLook(.dialogue, for: speaker)
        }
        if let face = speakerFace {
            game.faceMorphs.clearEmotion(on: face)
        }
        let farewell = owner.dialogue.closeConversation(close)
        // Its death or its unload cuts the voice; a close alone does not.
        if close == .dismissed, let speaker = owner.model.speakerKey {
            game.audio.stopSpeaking(speaker)
            owner.dialogue.voiceCut(of: speaker, partsLeft: partsLeft)
        }
        owner.model.showTopicList()
        game.menuMode.dismiss(DialogueMenuController.identifier)
        // Hands the view and the speaker back, unless the readout forces the camera.
        game.dialogueCamera.refreshFocus()
        owner.movie.stop()
        publishSubtitle()
        if let speaker = owner.model.speakerKey {
            sayFarewell(farewell, speaker: speaker)
        }
    }

    /// A walk-away line cuts the voice. A parting line waits for the line that still plays.
    private func sayFarewell(_ farewell: DialogueFarewell?, speaker: ReferenceKey) {
        var parted = PartedSpeaker(key: speaker, sounds: game.audio.isSpeaking(speaker))
        if !parted.sounds || farewell?.cutsVoice == true {
            owner.dialogue.voiceCut(of: speaker, partsLeft: 0)
        }
        if let farewell {
            if farewell.cutsVoice || !parted.sounds {
                game.storyWorld.say(farewell.info, speaker: speaker)
            } else {
                parted.farewell = farewell.info
            }
        }
        owner.parted = parted
    }

    /// Tells the dialogue rules when the speaker's voice ends, and then says the parting line
    /// that waited for it.
    func followPartedVoice() {
        guard var parted = owner.parted else { return }
        if game.audio.isSpeaking(parted.key) {
            parted.sounds = true
            owner.parted = parted
            return
        }
        guard parted.sounds else { return }
        game.dialogueWorld.run(owner.dialogue.lineEnded(by: parted.key))
        let farewell = parted.farewell
        owner.parted = farewell == nil ? nil : PartedSpeaker(key: parted.key, sounds: false)
        if let farewell {
            game.storyWorld.say(farewell, speaker: parted.key)
        }
    }

    /// The menu closes when the speaker's countdown runs out. Its voice holds the countdown,
    /// and so does a face at the emotion value 50.
    func watchCountdown() {
        guard let speaker = owner.model.speakerKey else { return }
        owner.dialogue.holdsCountdown = game.audio.isSpeaking(speaker)
            || speakerFace.flatMap { game.faceMorphs.emotionValues[$0] } == Self.holdingEmotion
        if owner.dialogue.countdownRanOut {
            close(.leaving)
        }
    }

    func say(_ id: FormID) {
        guard let speaker = owner.model.speakerKey else {
            owner.dialogue.lastOutcome = "no dialogue index loaded"
            return
        }
        let chosen = owner.dialogue.choose(id, speaker: speaker)
        game.dialogueWorld.run(chosen.commands)
        guard let info = chosen.value else { return }
        owner.model.beginResponse(
            info: id,
            runs: DialogueMenuModel.responseRuns(
                owner.dialogue.index?.responseSource(ofInfo: id) ?? info,
                strings: owner.dialogue.strings,
                tags: owner.textTags(speaker: owner.model.speakerKey),
                topic: owner.dialogue.index?.topic(ofInfo: id)
            )
        )
        speakCurrentRun()
    }

    /// The last run ended or was skipped. Its voice plays on until it ends, a topic is
    /// picked, or a walk-away line cuts it (docs/opensky/dialogue/runtime.md#pacing-in-the-menu).
    /// A skipped goodbye closes at once, and its end script waits for the voice.
    func finishResponse(skips: Bool) {
        if
            skips, let speaker = owner.model.speakerKey, game.audio.isSpeaking(speaker),
            let info = owner.model.line.flatMap({ owner.dialogue.index?.info($0.info) })
        {
            guard !info.flags.contains(.goodbye) else { return close(.goodbye) }
            if info.flags.contains(.invisibleContinue) {
                game.audio.stopSpeaking(speaker)
            }
        }
        owner.awaitsScript = owner.dialogue.waitsForEndScript()
        if !owner.awaitsScript {
            showNext()
        }
    }

    /// Goes on once the end script is over.
    func followEndScript() {
        guard !owner.dialogue.waitsForEndScript() else { return }
        owner.awaitsScript = false
        showNext()
        publishModel()
        publishSubtitle()
    }

    /// The next topics, the next response, or the close, by the world after the end script.
    private func showNext() {
        switch owner.dialogue.finishResponse(speaker: owner.model.speakerKey) {
        case let .close(close):
            self.close(close)
            return
        case let .continueWith(info):
            say(info)
            return
        case let .topics(selection):
            if let runtime = owner.dialogue.runtime {
                owner.model.setTopics(
                    DialogueMenuModel.rows(
                        selection,
                        runtime: runtime,
                        strings: owner.dialogue.strings,
                        tags: owner.textTags(speaker: owner.model.speakerKey)
                    )
                )
            }
        case .unchanged:
            break
        }
        owner.model.showTopicList()
        if let speaker = owner.model.speakerKey, !game.audio.isSpeaking(speaker) {
            endLine()
        }
    }

    /// The line is over: its emotion stays on the face, as a mood.
    private func endLine() {
        guard let face = speakerFace else { return }
        game.faceMorphs.endLine(on: face)
    }

    // MARK: - Movie

    /// A missing install or a failed movie degrades to a readout, never to a
    /// conversation that cannot be left.
    func startMovie() {
        owner.movie.start(MenuMovie(
            path: DialogueMenuMovieBridge.moviePath,
            activationTicks: DialogueMenuController.activationTicks,
            prepare: DialogueMenuMovieBridge.prepare(runtime:),
            activate: { [weak owner] runtime in
                DialogueMenuMovieBridge.activate(runtime: runtime) { [weak owner] in
                    owner?.route(.button(.cancel))
                }
            },
            didLoad: { [weak owner] in owner?.speech.publishModel() }
        ))
    }

    func publishModel() {
        guard owner.movieLoaded else {
            publishSubtitle()
            return
        }
        let model = owner.model
        let showsSubtitle = game.subtitles.settings.dialogue
        owner.movie.publish { runtime in
            DialogueMenuMovieBridge.publish(model, runtime: runtime, showsSubtitle: showsSubtitle)
        }
    }

    /// Clears a line so it does not outlive its menu. While the menu is up, its
    /// own `SubtitleText` carries the line.
    func publishSubtitle() {
        guard game.hud.isLoaded, let renderer = game.renderer else { return }
        let subtitle = owner.isOpen && game.subtitles.settings.dialogue ? owner.model.subtitle : nil
        do {
            try renderer.updateSWFHUD { runtime in
                HUDMovieBridge.setSubtitleText(subtitle, runtime: runtime)
            }
        } catch {
            DialogueMenuController.logger.error(
                "[ERROR] dialogue subtitle: \(String(describing: error), privacy: .public)"
            )
        }
    }

    /// Says the run on screen in the speaker's voice. A run with no voice file
    /// waits for Enter.
    func speakCurrentRun() {
        guard let speaker = owner.model.speakerKey, let line = owner.model.line else { return }
        noteSpoken(line, by: speaker)
        showEmotion(of: line)
        let paths = game.storyWorld.voicePaths(of: line.info, speaker: speaker)
        guard paths.indices.contains(line.index) else {
            game.audio.stopSpeaking(speaker)
            return
        }
        // The menu moves on when the speech timer runs out, not when the audio ends
        // (docs/opensky/dialogue/runtime.md#pacing-in-the-menu).
        let timers = game.dialogue.speechTimers
        let options = (owner.dialogue.runtime?.dialogue.info(line.info)
            .map(SpokenLineOptions.init) ?? .standard)
            .timed(speechDelay: timers.speechDelay, padding: timers.padded(0))
        let path = paths[line.index]
        game.audio.speak([path], speaker: speaker, options: options) { [weak owner] event in
            if event == .ended {
                owner?.speech.voiceEnded(line)
            }
        }
    }

    private func noteSpoken(_ line: DialogueResponseLine, by speaker: ReferenceKey) {
        guard
            let info = owner.dialogue.runtime?.dialogue.info(line.info),
            info.responses.indices.contains(line.index)
        else { return }
        owner.dialogue.noteSpoken(
            [info.responses[line.index]], by: speaker, greetsPlayer: false
        )
    }

    /// The speech timer of the run ran out.
    private func voiceEnded(_ line: DialogueResponseLine) {
        guard owner.isOpen else { return }
        endLine()
        guard owner.model.line == line else { return }
        owner.advance()
        publishModel()
        publishSubtitle()
    }

    /// The placed actor whose face the speaker's expression goes on.
    private var speakerFace: FormID? {
        owner.model.speakerKey
            .flatMap { game.streamer.referenceEntry(key: $0)?.placedActor?.formID }
    }

    /// Puts the emotion of the run on screen (INFO `TRDT`) on the speaker's face.
    private func showEmotion(of line: DialogueResponseLine) {
        guard
            let face = speakerFace,
            let info = owner.dialogue.runtime?.dialogue.info(line.info),
            info.responses.indices.contains(line.index)
        else { return }
        let response = info.responses[line.index]
        game.faceMorphs.showEmotion(
            response.emotion, value: response.emotionValue, on: face,
            now: game.renderer?.animationTime ?? 0
        )
    }
}
