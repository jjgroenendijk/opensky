// The lip drift of a speech line: how far the lips run from where the game puts them.

import OpenSkyAudio
import OpenSkyFormatsESM
import Testing

struct SpeechReadoutTests {
    @Test func linesInStepHaveNoDrift() {
        var line = SpeechLineReadout(speaker: .player, file: "a.fuz", state: "playing")
        line.lipSeconds = 1.3
        line.audioDelay = 0.3
        line.audioSeconds = 1
        #expect(abs((line.lipDrift ?? 1) - 0) < 1e-9)
        line.audioSeconds = 0.9
        #expect(abs((line.lipDrift ?? 0) - 0.1) < 1e-9)
    }

    @Test func aLineWithoutAudioHasNoDrift() {
        var line = SpeechLineReadout(speaker: .player, file: "a.fuz", state: "lips")
        line.lipSeconds = 0.1
        #expect(line.lipDrift == nil)
    }
}
