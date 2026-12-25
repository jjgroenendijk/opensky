// Applies the sound category mix to the playing sources: their level, and the pause a menu
// or a loading screen holds them in. The rules are in `SoundCategoryMix`
// (docs/skyrim/audio/sound-mix.md).

import AVFAudio
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import simd

extension WorldAudioEngine {
    /// The mix's level for `source`; full level without a mix.
    func mixLevel(of source: ActiveAudioSource) -> SoundCategoryLevel {
        guard let soundMix else { return SoundCategoryLevel(gain: 1, paused: false) }
        guard source.category == .voice, source.soundCategory == nil else {
            return soundMix.level(of: source.soundCategory ?? mixCategory(for: source.category))
        }
        return voiceLevel(of: source, in: soundMix)
    }

    /// Steps the mix and brings every source to its new level, pausing or resuming it.
    public func advanceSoundMix(_ inputs: SoundMixInputs, seconds: Float) {
        guard soundMix != nil else { return }
        var inputs = inputs
        inputs.movieMute = movieMutesAudio
        let wasUnderMovie = soundMix?.inputs.movieMute == true
        soundMix?.advance(inputs, seconds: seconds)
        voiceMix.advance(sources.filter { $0.category == .voice }.map(voice), seconds: seconds)
        for source in sources {
            let level = mixLevel(of: source)
            source.startedUnderMovie = movieMutesAudio
                && (source.startedUnderMovie ?? wasUnderMovie)
            let paused = level.paused
                || (level.isUnderMovie && source.startedUnderMovie == true)
            if paused, !source.mixPaused {
                source.node.pause()
                source.mixPaused = true
            } else if !paused, source.mixPaused {
                source.node.play()
                source.mixPaused = false
            }
            applyVolume(to: source)
        }
    }

    /// Says where the speaker of `id` stands now. A change of level fades.
    public func setStanding(_ standing: VoiceStanding, ofSource id: Int) {
        sources.first { $0.id == id }?.standing = standing
    }

    /// Notes a voice that has just started, at the level it starts with.
    func startVoice(_ source: ActiveAudioSource) {
        voiceMix.start(voice(source))
        applyVolume(to: source)
    }

    private func voice(_ source: ActiveAudioSource) -> VoiceMix.Voice {
        let played = playbackClockSeconds - source.startClockSeconds
        return VoiceMix.Voice(
            id: source.id,
            distance: source.standing.feet.map { simd_distance($0, listenerWorldPosition) },
            secondsLeft: source.voiceSeconds.map { $0 - played },
            isDialoguePartner: source.standing.isDialoguePartner
        )
    }

    /// The dialogue partner's voice is in one category, every other voice in the other. A
    /// voice that moves between them sounds from both. A line in the player's head and a
    /// talking object are in none (docs/skyrim/audio/sound-mix.md#voices-with-no-category).
    private func voiceLevel(
        of source: ActiveAudioSource, in mix: SoundCategoryMix
    ) -> SoundCategoryLevel {
        guard !source.standing.hasNoCategory
        else { return SoundCategoryLevel(gain: 1, paused: false) }
        let voice = voiceMix.level(of: source.id)
        let partner = mix.level(of: mix.roles[.dialogueVoice])
        let other = mix.level(of: mix.roles[.nonDialogueVoice])
        let share = voice.partnerShare
        return SoundCategoryLevel(
            gain: voice.gain * (partner.gain * share + other.gain * (1 - share)),
            paused: source.standing.isDialoguePartner ? partner.paused : other.paused,
            isUnderMovie: source.standing.isDialoguePartner
                ? partner.isUnderMovie : other.isUnderMovie
        )
    }

    /// The category a sound without a descriptor takes, such as a music track.
    private func mixCategory(for category: AudioCategory) -> FormID? {
        switch category {
        case .music: soundMix?.roles[.music]
        case .voice: soundMix?.roles[.nonDialogueVoice]
        case .effects, .footsteps: soundMix?.category(editorID: category.soundCategoryEditorID)
        }
    }
}
