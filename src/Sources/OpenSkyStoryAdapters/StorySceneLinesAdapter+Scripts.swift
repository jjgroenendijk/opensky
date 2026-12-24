// The scripts of a line outside the menu follow its sound
// (docs/skyrim/dialogue/response-scripts.md#outside-the-menu).

import OpenSkyAudio
import OpenSkyCombatInterface
import OpenSkyDialogue
import OpenSkyFormatsESM
import OpenSkySessionInterface

extension StorySceneLinesAdapter {
    /// Voices the line. Its scripts run by the events of its sound, or by the length of its
    /// text when nothing sounds.
    func voice(_ line: OutsideLine, paths: [String], options: SpokenLineOptions) {
        let id = follow(line, overlaps: options.isInPlayersHead)
        game.audio.speak(
            paths, speaker: line.speaker, options: options,
            onEvent: { [weak game = self.game, weak state = self.state, now = self.now] event in
                guard let game, let state else { return }
                StorySceneLinesAdapter(game: game, state: state, now: now).note(event, of: id)
            }
        )
        if !game.audio.isSpeaking(line.speaker) {
            note(.failed, of: id)
        }
    }

    /// The scripts of a line that nobody hears.
    func runSilently(_ line: OutsideLine) {
        note(.failed, of: follow(line, overlaps: false))
    }

    private func follow(_ line: OutsideLine, overlaps: Bool) -> Int {
        var line = line
        line.diesWithSpeaker = !isDead(line.speaker)
        let started = state.outsideLines.start(line, overlaps: overlaps)
        run(started.runs)
        return started.id
    }

    func note(_ event: SpokenLineEvent, of id: Int) {
        run(state.outsideLines.note(event, of: id, now: state.sceneSeconds))
    }

    /// Runs once a frame. The death and the unload of a speaker cut its line.
    func advanceScripts() {
        run(state.outsideLines.advance(to: state.sceneSeconds))
        for (id, line) in state.outsideLines.lines.sorted(by: { $0.key < $1.key })
            where isGone(line)
        {
            game.audio.stopSpeaking(line.speaker)
            note(.cut, of: id)
        }
    }

    private func isGone(_ line: OutsideLine) -> Bool {
        if line.diesWithSpeaker, isDead(line.speaker) {
            return true
        }
        return line.hasBody && game.dialogueWorld.headPosition(of: line.speaker) == nil
            && nonActorPosition(of: line.speaker) == nil
    }

    private func isDead(_ speaker: ReferenceKey) -> Bool {
        game.actorWorld.combatActor(key: speaker)?.isDead == true
    }

    private func run(_ runs: [OutsideLines.Run]) {
        for run in runs {
            runScripts([run.phase], of: run.info, speaker: run.voice)
        }
    }

    func runScripts(
        _ phases: [TopicInfoFragmentPhase], of info: FormID, speaker: ReferenceKey
    ) {
        guard let runtime = game.dialogue.runtime else { return }
        for phase in phases {
            runtime.runScript(phase, of: info, speaker: speaker)
        }
    }

    /// The seconds of each part of a line without a voice. The last part gets what is left of
    /// `seconds`, so it holds the padding too.
    func silentParts(of info: TopicInfo?, seconds: Float) -> [Float] {
        let texts = info.map(responseTexts) ?? []
        let speech = game.dialogue.speechTimers
        let before = texts.dropLast().map { SceneCore.lineDuration(texts: [$0], speech: speech) }
        return before + [max(seconds - before.reduce(0, +), 0)]
    }
}
