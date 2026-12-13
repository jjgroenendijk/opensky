// The `state speech` reply: each line's lip timing and the ended lines, newest first.

import Foundation
@testable import OpenSkyAgentAdapters
import OpenSkyAgentControl
import OpenSkyAudio
import OpenSkyFormatsESM
import OpenSkySessionTesting
import Testing

@MainActor
struct AgentSpeechReadoutTests {
    @Test func aLineGivesItsTimesAndTheEndedLinesComeNewestFirst() {
        var readout = SpeechReadout()
        var line = SpeechLineReadout(speaker: .player, file: "a.fuz", state: "playing")
        line.lipSeconds = 1.5
        line.audioDelay = 0.5
        line.audioSeconds = 1
        readout.lines = [line]
        readout.ended = [
            SpeechEndReadout(
                reason: "finished",
                speaker: .player,
                file: "old.fuz",
                playedSeconds: 2,
                audioLength: 2,
                time: 1
            ),
            SpeechEndReadout(
                reason: "stopped",
                speaker: .player,
                file: nil,
                playedSeconds: nil,
                audioLength: nil,
                time: 3
            )
        ]
        readout.lastError = "x.fuz: missing"
        let json = AgentRenderStateReads.speechJSON(readout)
        let first = json["lines"]?.arrayValue?.first
        #expect(first?["file"]?.stringValue == "a.fuz")
        #expect(first?["lipDrift"]?.doubleValue == 0)
        #expect(first?["audioLength"] == .null)
        let ended = json["ended"]?.arrayValue ?? []
        #expect(ended.map { $0["reason"]?.stringValue } == ["stopped", "finished"])
        #expect(json["lastError"]?.stringValue == "x.fuz: missing")
    }
}

extension AgentSpeechReadoutTests {
    @Test func theRenderReadTakesTheReadoutFromTheAudioPort() {
        let host = AgentHost()
        host.fakeAudio.speechReadout = SpeechReadout()
        let world = AgentWorldAdapter(game: host, now: { Date(timeIntervalSinceReferenceDate: 0) })
        let json = world.render.speechState()
        #expect(json["lines"]?.arrayValue?.isEmpty == true)
    }
}
