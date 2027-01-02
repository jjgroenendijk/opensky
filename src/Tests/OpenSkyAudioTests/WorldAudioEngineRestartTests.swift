// The sound after the output went away, under offline rendering with a synthetic tone.

import AVFAudio
@testable import OpenSkyAudio
@testable import OpenSkyFormatsCore
import Testing

@MainActor
struct WorldAudioEngineRestartTests {
    private func peak(
        _ engine: WorldAudioEngine,
        frames: AVAudioFrameCount = 4096
    ) throws -> Float {
        let format = engine.engine.manualRenderingFormat
        let chunk = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
        // The first render after a start can hold the edge of the mixer's volume ramp.
        for _ in 0 ..< 3 {
            _ = try engine.engine.renderOffline(frames, to: chunk)
        }
        let samples = unsafe try #require(chunk.floatChannelData)
        return (0 ..< Int(chunk.frameLength)).reduce(0) {
            unsafe max($0, abs(samples[0][$1]))
        }
    }

    private func play(on engine: WorldAudioEngine, loops: Bool) throws -> Int {
        try engine.playNonPositional(
            buffer: OfflineAudioFixture.makeToneBuffer(seconds: 0.5),
            request: .nonPositional(name: "tone", category: .music, gain: 0.5, loops: loops)
        )
    }

    @Test func aLoopPlaysOnAtTheSameLevel() throws {
        let engine = try OfflineAudioFixture.makeRunningEngine()
        _ = try play(on: engine, loops: true)
        let before = try peak(engine)
        try #require(before > 0.01)
        engine.restart()
        engine.restart()
        #expect(engine.isRunning)
        #expect(engine.sources.count == 1)
        #expect(try abs(peak(engine) - before) < 0.05)
    }

    @Test func aShortSoundThatWasCutOffEnds() throws {
        let engine = try OfflineAudioFixture.makeRunningEngine()
        _ = try play(on: engine, loops: false)
        engine.restart()
        engine.tick(listenerCell: CellCoordinate(x: 0, y: 0))
        #expect(engine.sources.isEmpty)
    }

    @Test func aStoppedOutputStartsAgainOnlyWhenTheGameUsesSound() throws {
        let engine = try OfflineAudioFixture.makeRunningEngine()
        _ = try play(on: engine, loops: true)
        engine.suspend()
        #expect(!engine.isRunning)
        engine.restartIfStopped()
        #expect(engine.isRunning)
        #expect(try peak(engine) > 0.01)
        engine.isEnabled = false
        engine.restartIfStopped()
        #expect(!engine.isRunning)
    }
}
