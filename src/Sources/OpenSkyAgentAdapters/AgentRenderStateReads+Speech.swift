// The speech readout: the lines playing now, how their lips sit against the audio, and
// how the last lines ended.

import OpenSkyAgentControl
import OpenSkyAudio
import OpenSkyFormatsESM
import OpenSkySessionInterface

extension AgentRenderStateReads {
    func speechState() -> AgentJSON {
        Self.speechJSON(game.audio.speechReadout)
    }

    static func speechJSON(_ readout: SpeechReadout) -> AgentJSON {
        func seconds(_ value: Double?) -> AgentJSON {
            value.map { .number($0) } ?? .null
        }
        return [
            "lines": .array(readout.lines.map { line in
                [
                    "speaker": .string(line.speaker.description),
                    "file": .string(line.file),
                    "state": .string(line.state),
                    "lipSeconds": seconds(line.lipSeconds),
                    "audioDelay": .number(line.audioDelay),
                    "audioSeconds": seconds(line.audioSeconds),
                    "audioLength": seconds(line.audioLength),
                    "lipDrift": seconds(line.lipDrift)
                ]
            }),
            "ended": .array(readout.ended.reversed().map { end in
                [
                    "reason": .string(end.reason),
                    "speaker": .string(end.speaker.description),
                    "file": .init(end.file),
                    "playedSeconds": seconds(end.playedSeconds),
                    "audioLength": seconds(end.audioLength),
                    "time": .init(end.time)
                ]
            }),
            "lastError": .init(readout.lastError)
        ]
    }
}
