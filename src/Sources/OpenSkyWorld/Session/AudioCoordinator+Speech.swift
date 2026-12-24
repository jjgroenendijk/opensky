// Dialogue speech: an actor says the voice files of one line in order, at its
// head, with its mouth driven by the line's lip track. Scenes and the dialogue
// menu speak through it; the voice picker stays separate.
// See docs/skyrim/audio/audio-decoding.md.

import Foundation
public import OpenSkyActorPresentation
public import OpenSkyAudio
import OpenSkyFormatsAnimation
import OpenSkyFormatsAudio
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
import simd

/// One actor's spoken line: the voice files still to say, in order.
nonisolated struct SpeechQueue: Equatable {
    private(set) var pending: [String]
    private(set) var current: String?
    let count: Int

    init(paths: [String]) {
        pending = paths
        count = paths.count
    }

    /// The next file to say, which becomes `current`.
    mutating func next() -> String? {
        current = pending.isEmpty ? nil : pending.removeFirst()
        return current
    }

    /// One-based position of `current` in the line.
    var position: Int {
        count - pending.count
    }
}

/// A voice file whose lip track runs while its audio waits out the start delay.
struct DelayedVoice {
    let data: Data
    let path: String
    /// Render animation time the audio starts.
    let due: Float
}

struct SpeechChannel {
    var queue: SpeechQueue
    /// Set while the current file's bytes load.
    var isWaiting = false
    var delayed: DelayedVoice?
    /// Render animation time the speech timer of the last file runs out, when the line
    /// follows the timer.
    var timerDue: Float?
    var playing: VoicePlayback?
    var lip: LipSyncPlayback?
    /// The current file's lips when the speaker's graph moves its face.
    var creatureLips: CreatureLipTrack?
    /// Render animation time the current file's lip track went on the face.
    var lipStart: Float?
    /// Seconds the current file's audio waits after its lips: the lead and `fSpeechDelay`.
    var audioDelay: Double = 0
    var options: SpokenLineOptions
    var onEvent: ((SpokenLineEvent) -> Void)?
}

struct SpeechState {
    var channels: [ReferenceKey: SpeechChannel] = [:]
    var lastError: String?
    /// Newest last, at most `SpeechReadout.endedLimit`.
    var ended: [SpeechEndReadout] = []
}

extension AudioCoordinator {
    /// Says `paths` in order as `speaker`, stopping what it was saying. A line in the
    /// player's head lets the old one play on beside it. A file that does not load is
    /// skipped, and the reason goes to `lastSpeechError`.
    public func speak(
        _ paths: [String], speaker: ReferenceKey, options: SpokenLineOptions = .standard,
        onEvent: ((SpokenLineEvent) -> Void)? = nil
    ) {
        if options.isInPlayersHead {
            letGoOfLine(speaker)
        } else {
            stopSpeaking(speaker)
        }
        guard !paths.isEmpty else { return }
        guard let engine, engine.isRunning, voiceFiles != nil else {
            speech.lastError = engine?.isRunning == true ? "no game data" : "audio is off"
            return
        }
        if options.checksRange, !isInVoiceRange(speaker, options: options) {
            speech.lastError = "out of voice range"
            noteEnd("outOfRange", speaker: speaker, file: paths.first)
            return
        }
        observeVoiceCompletion(engine: engine)
        speech.channels[speaker] = SpeechChannel(
            queue: SpeechQueue(paths: paths), options: options, onEvent: onEvent
        )
        advanceSpeech(speaker)
    }

    /// Cuts `speaker` off.
    public func stopSpeaking(_ speaker: ReferenceKey) {
        guard let channel = removeChannel(of: speaker) else { return }
        noteEnd("stopped", speaker: speaker, channel: channel)
        if let playing = channel.playing {
            engine?.stopSource(id: playing.sourceID)
        }
        channel.lip?.cut(at: world?.audioAnimationTime ?? 0)
        channel.onEvent?(.cut)
    }

    /// Forgets the line of `speaker`, whose audio plays to its end. Nothing
    /// more is told about the line (docs/skyrim/scripting/papyrus-world-reads.md#say).
    func letGoOfLine(_ speaker: ReferenceKey) {
        guard let channel = speech.channels.removeValue(forKey: speaker) else { return }
        noteEnd("overlapped", speaker: speaker, channel: channel)
        if let delayed = channel.delayed {
            startDetachedAudio(delayed, options: channel.options, speaker: speaker)
        }
    }

    /// The game's distance test for a line start: a box around the listener, per axis, from
    /// the speaker's feet. A voice model with no attenuation has no limit, and the player's
    /// dialogue partner skips the test.
    public func isInVoiceRange(_ speaker: ReferenceKey, options: SpokenLineOptions) -> Bool {
        guard
            let world, !world.isConversationSpeaker(speaker),
            let point = world.speakerFeetPosition(of: speaker)
        else { return true }
        return Self.isInVoiceRange(
            point, listener: world.audioListenerPose.position,
            limit: voiceModel(of: speaker, options: options)?.attenuation?.maximumDistance
        )
    }

    /// The `INFO`'s own output model, or a default object: the 3D dialogue model for an NPC,
    /// and the 2D one for the player and for a line in the player's head.
    func voiceModel(of speaker: ReferenceKey, options: SpokenLineOptions) -> OutputModelProfile? {
        guard let records = world?.audioWorldData?.effectRecords else { return nil }
        if options.isInPlayersHead {
            return records.dialogueModel2D.map { OutputModelProfile(model: $0) }
        }
        if let model = options.outputModel {
            return WorldAudioSoundDirector.outputModels(records)(model)
        }
        return (speaker == .player ? records.dialogueModel2D : records.dialogueModel3D)
            .map { OutputModelProfile(model: $0) }
    }

    /// A distance equal to the limit on any axis is too far.
    nonisolated static func isInVoiceRange(
        _ point: SIMD3<Float>, listener: SIMD3<Float>, limit: Float?
    ) -> Bool {
        guard let limit else { return true }
        let offset = simd_abs(point - listener)
        return offset.x < limit && offset.y < limit && offset.z < limit
    }

    /// Whether `speaker` is saying or loading a line.
    public func isSpeaking(_ speaker: ReferenceKey) -> Bool {
        speech.channels[speaker] != nil
    }

    public func speechMoment(of speaker: ReferenceKey) -> SpeechMoment? {
        speech.channels[speaker].map { channel in
            SpeechMoment(
                file: channel.queue.position - 1,
                isTalking: channel.isWaiting || channel.delayed != nil || channel.playing != nil
            )
        }
    }

    /// Where a line sounds from: the speaker's head, the place of a speaker with no head, or
    /// nowhere for a line in the player's head.
    func voicePosition(
        of speaker: ReferenceKey, options: SpokenLineOptions
    ) -> SIMD3<Float>? {
        options.isInPlayersHead
            ? nil
            : world?.speakerHeadPosition(of: speaker) ?? world?.speakerFeetPosition(of: speaker)
            ?? triggerPosition()
    }

    /// An actor counts by its feet, whatever its output model. The player's own flat voice
    /// goes to the dialogue category, as the dialogue partner's does. A line in the player's
    /// head and a line of a speaker that is no actor have no category and no feet.
    func standing(of speaker: ReferenceKey, options: SpokenLineOptions) -> VoiceStanding {
        guard let world else { return VoiceStanding() }
        guard !options.isInPlayersHead, world.isActorSpeaker(speaker)
        else { return VoiceStanding(hasNoCategory: true) }
        let isPlayersFlatVoice = speaker == .player
            && voiceModel(of: speaker, options: options)?.routing == .nonPositional
        return VoiceStanding(
            feet: world.speakerFeetPosition(of: speaker),
            isDialoguePartner: isPlayersFlatVoice || world.isConversationSpeaker(speaker)
        )
    }

    /// One row per speaking actor, for the Voice section.
    var speechDescription: String {
        let rows = speech.channels.keys.sorted().compactMap { speaker -> String? in
            guard let channel = speech.channels[speaker], let path = channel.queue.current else {
                return nil
            }
            let state = channel.isWaiting ? "loading" : channel.delayed != nil ? "lips" : "playing"
            return "\(speaker) · \(AudioLabCore.shortVoiceName(path)) · "
                + "\(channel.queue.position) of \(channel.queue.count) · \(state)"
        }
        var lines = rows.isEmpty
            ? ["Dialogue speech: nobody speaking"]
            : ["Dialogue speech:"] + rows
        if let error = speech.lastError {
            lines.append("Speech failed: \(error)")
        }
        return lines.joined(separator: "\n")
    }

    var lastSpeechError: String? {
        speech.lastError
    }

    /// Starts the files that waited for their bytes, and the audio that waited out its
    /// start delay. Called from `drainVoice` each frame.
    func drainSpeech() {
        let now = world?.audioAnimationTime ?? 0
        for (speaker, channel) in speech.channels {
            if channel.isWaiting {
                playCurrent(speaker)
                continue
            }
            if let delayed = channel.delayed, now >= delayed.due {
                speech.channels[speaker]?.delayed = nil
                startAudio(speaker, delayed.data, path: delayed.path)
            }
            followVoiceClock(speaker, now: now)
            if let playing = channel.playing {
                engine?.setStanding(
                    standing(of: speaker, options: channel.options), ofSource: playing.sourceID
                )
            }
            advanceCreatureLips(speaker, now: now)
            if let due = channel.timerDue, now >= due {
                endOnTimer(speaker)
            }
        }
    }

    /// The speech timer ran out: the line ends and the speaker stops talking, but the
    /// audio plays on to its end.
    private func endOnTimer(_ speaker: ReferenceKey) {
        guard let channel = removeChannel(of: speaker) else { return }
        noteEnd("timer", speaker: speaker, channel: channel)
        if let delayed = channel.delayed {
            startDetachedAudio(delayed, options: channel.options, speaker: speaker)
        }
        channel.onEvent?(.ended)
    }

    func speechSourceFinished(_ id: Int) {
        guard
            let speaker = speech.channels.first(where: { $0.value.playing?.sourceID == id })?.key
        else { return }
        if let channel = speech.channels[speaker] {
            // A finished source no longer reports its position: it played its whole length.
            let length = channel.playing?.duration
            noteEnd(
                "finished", speaker: speaker, file: channel.queue.current, played: length,
                length: length
            )
        }
        speech.channels[speaker]?.playing = nil
        advanceSpeech(speaker)
    }

    /// Moves to the next file, or ends the line when none is left.
    private func advanceSpeech(_ speaker: ReferenceKey) {
        restCreatureLips(speaker)
        guard speech.channels[speaker]?.queue.next() != nil else {
            let onEvent = removeChannel(of: speaker)?.onEvent
            onEvent?(.ended)
            return
        }
        playCurrent(speaker)
    }

    private func playCurrent(_ speaker: ReferenceKey) {
        guard
            let channel = speech.channels[speaker],
            let path = channel.queue.current,
            let voiceFiles, engine != nil
        else { return }
        speech.channels[speaker]?.isWaiting = false
        switch voiceFiles.state(of: path) {
        case .loading:
            speech.channels[speaker]?.isWaiting = true
        case let .failed(failure):
            speech.lastError = "\(AudioLabCore.shortVoiceName(path)): \(failure.reason)"
            skip(speaker)
        case let .ready(data):
            voiceFiles.evict { $0 == path }
            let now = world?.audioAnimationTime ?? 0
            if let padding = channel.options.timerPadding, channel.queue.pending.isEmpty {
                let seconds = attempt { try FUZFile(data: data).audio().declaredDuration }
                    .flatMap(\.self)
                speech.channels[speaker]?.timerDue = now + Float((seconds ?? 0) + padding)
            }
            // The lip track goes on the face now; the audio follows after `fSpeechDelay`
            // plus the track's lead (docs/skyrim/animation/lip-sync.md).
            let lipData = channel.options.lipSync ? WorldAudioEngine.lipData(fuzData: data) : nil
            let lead = startSpeakerLipSync(speaker, lipData: lipData)
            let delay = Self.voiceDelay(speechDelay: channel.options.speechDelay, lead: lead)
            let lips = speech.channels[speaker]?.lip != nil
                || speech.channels[speaker]?.creatureLips != nil
            speech.channels[speaker]?.lipStart = lips ? now : nil
            speech.channels[speaker]?.audioDelay = delay
            guard delay > 0 else {
                startAudio(speaker, data, path: path)
                return
            }
            speech.channels[speaker]?.delayed = DelayedVoice(
                data: data, path: path, due: now + Float(delay)
            )
        }
    }

    /// While the audio plays, the lip track runs on the voice's clock: the audio clock and
    /// the animation clock step apart, and the mouth must stay on the voice.
    private func followVoiceClock(_ speaker: ReferenceKey, now: Float) {
        guard
            let channel = speech.channels[speaker], channel.lipStart != nil,
            let played = channel.playing?.clock.position
        else { return }
        let trackTime = Float(played + channel.audioDelay)
        channel.lip?.follow(trackTime: trackTime, at: now)
        speech.channels[speaker]?.lipStart = now - trackTime
    }

    /// The game caps the voice's start delay at 10 seconds.
    nonisolated static var longestVoiceDelay: Double {
        10
    }

    /// Seconds a line with no usable lip track waits.
    nonisolated static var delayWithoutLips: Double {
        0.001
    }

    /// `lead` is the lip track's lead, nil without a usable track.
    nonisolated static func voiceDelay(speechDelay: Double, lead: Double?) -> Double {
        lead.map { min(speechDelay + $0, longestVoiceDelay) } ?? delayWithoutLips
    }

    private func startAudio(_ speaker: ReferenceKey, _ data: Data, path: String) {
        guard let channel = speech.channels[speaker] else { return }
        do {
            guard let playback = try playVoice(data, path: path, options: channel.options, speaker)
            else { return }
            speech.channels[speaker]?.playing = playback
            speech.lastError = nil
            channel.onEvent?(.partStarted)
        } catch {
            speech.lastError = "\(AudioLabCore.shortVoiceName(path)): \(error)"
            skip(speaker)
        }
    }

    /// A line that ended on its timer before its audio started still plays the audio.
    private func startDetachedAudio(
        _ delayed: DelayedVoice, options: SpokenLineOptions, speaker: ReferenceKey
    ) {
        do {
            _ = try playVoice(delayed.data, path: delayed.path, options: options, speaker)
        } catch {
            speech.lastError = "\(AudioLabCore.shortVoiceName(delayed.path)): \(error)"
        }
    }

    private func playVoice(
        _ data: Data, path: String, options: SpokenLineOptions, _ speaker: ReferenceKey
    ) throws -> VoicePlayback? {
        guard let engine else { return nil }
        return try engine.playVoice(
            fuzData: data,
            name: path,
            worldPosition: voicePosition(of: speaker, options: options),
            standing: standing(of: speaker, options: options),
            outputModel: voiceModel(of: speaker, options: options)
        )
    }

    /// A file that cannot play does not end the line early: the next one plays.
    private func skip(_ speaker: ReferenceKey) {
        guard speech.channels[speaker]?.queue.pending.isEmpty == false else {
            // The line ended on a failure, so nothing played to its end.
            if let channel = removeChannel(of: speaker) {
                noteEnd("failed", speaker: speaker, channel: channel)
                channel.onEvent?(.failed)
            }
            return
        }
        speech.channels[speaker]?.onEvent?(.partStarted)
        advanceSpeech(speaker)
    }

    /// Starts the speaker's lip track and returns the track's lead in seconds, nil without a
    /// usable track. A line flagged with no lip file keeps the mouth still.
    func startSpeakerLipSync(_ speaker: ReferenceKey, lipData: Data?) -> Double? {
        guard
            voice.lipSyncEnabled, speech.channels[speaker]?.options.lipSync != false,
            let path = speech.channels[speaker]?.queue.current
        else { return nil }
        if
            let lipData, world?.lipVariableNames(of: speaker).isEmpty == false,
            let track = attempt({ try LIPFile(data: lipData) }),
            startCreatureLips(speaker, track: track)
        {
            speech.channels[speaker]?.lip = nil
            return track.audioLead
        }
        let started = startLipSync(
            lipData: lipData, path: path, on: world?.lipSyncTarget(for: speaker)
        )
        speech.channels[speaker]?.lip = started.driver
        return started.track?.audioLead
    }
}
