// The speech readout: who says what now, how the lips sit against the audio, and how
// the last lines ended.

public import OpenSkyAudio
import OpenSkyFormatsESM

extension AudioCoordinator {
    public var speechReadout: SpeechReadout {
        var readout = SpeechReadout()
        readout.lastError = speech.lastError
        readout.ended = speech.ended
        let now = world?.audioAnimationTime ?? 0
        readout.lines = speech.channels.keys.sorted().compactMap { speaker in
            guard let channel = speech.channels[speaker], let path = channel.queue.current else {
                return nil
            }
            let state = channel.isWaiting ? "loading" : channel.delayed != nil ? "lips" : "playing"
            var line = SpeechLineReadout(speaker: speaker, file: path, state: state)
            line.lipSeconds = channel.lipStart.map { Double(now - $0) }
            line.audioDelay = channel.audioDelay
            line.audioSeconds = channel.playing?.clock.position
            line.audioLength = channel.playing?.duration
            return line
        }
        return readout
    }

    func noteEnd(_ reason: String, speaker: ReferenceKey, channel: SpeechChannel) {
        noteEnd(
            reason, speaker: speaker, file: channel.queue.current,
            played: channel.playing?.clock.position, length: channel.playing?.duration
        )
    }

    func noteEnd(
        _ reason: String, speaker: ReferenceKey, file: String?,
        played: Double? = nil, length: Double? = nil
    ) {
        speech.ended.append(SpeechEndReadout(
            reason: reason, speaker: speaker, file: file, playedSeconds: played,
            audioLength: length, time: world?.audioAnimationTime ?? 0
        ))
        if speech.ended.count > SpeechReadout.endedLimit {
            speech.ended.removeFirst(speech.ended.count - SpeechReadout.endedLimit)
        }
    }
}
