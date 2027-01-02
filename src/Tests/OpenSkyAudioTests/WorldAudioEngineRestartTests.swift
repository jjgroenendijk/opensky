// The sound after the output went away, under offline rendering with a synthetic tone.

import AVFAudio
import Foundation
@testable import OpenSkyAudio
import OpenSkyFormatsAudio
@testable import OpenSkyFormatsCore
import OpenSkyFormatsTesting
import Testing

@MainActor
struct WorldAudioEngineRestartTests {
    /// The peak once the sound has started. A node can start some render cycles late, and the
    /// first render after that can hold the edge of the mixer's volume ramp.
    private func peak(_ engine: WorldAudioEngine) throws -> Float {
        let format = engine.engine.manualRenderingFormat
        let chunk = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4096))
        func renderedPeak() throws -> Float {
            _ = try engine.engine.renderOffline(4096, to: chunk)
            let samples = unsafe try #require(chunk.floatChannelData)
            return (0 ..< Int(chunk.frameLength)).reduce(0) {
                unsafe max($0, abs(samples[0][$1]))
            }
        }
        let started = ContinuousClock.now
        while try renderedPeak() <= 0.01 {
            try #require(started.duration(to: .now) < .seconds(20), "the sound does not start")
        }
        _ = try renderedPeak()
        return try renderedPeak()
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

    /// Silence: a packet of zeros codes no channel. The header turns off the codec's bit
    /// reservoir and its variable blocks, so each packet is one frame.
    private static func silentFile(packetCount: Int) throws -> XWMFile {
        let blockAlign = Int(XWMFixture.defaultBlockAlign)
        var chunks = XWMFixture.chunk(
            "fmt ", XWMFixture.formatBody(extraData: Data([0, 0, 0, 0, 1, 0]))
        )
        let entries = (1 ... packetCount).map { UInt32($0) * 8192 }
        chunks.append(XWMFixture.chunk("dpds", XWMFixture.packetTableBody(entries)))
        chunks.append(XWMFixture.chunk("data", Data(count: packetCount * blockAlign)))
        return try XWMFile(data: XWMFixture.container(chunks: chunks))
    }

    private func playStream(on engine: WorldAudioEngine) throws -> AudioSourceStreamer {
        _ = try engine.playNonPositional(
            file: Self.silentFile(packetCount: 64),
            request: .nonPositional(name: "stream", category: .music, gain: 1, loops: false)
        )
        engine.decodeQueue.sync {}
        return try #require(engine.sources.first?.streamer)
    }

    /// A call stops the engine before the game hears of it, and the player then reports the
    /// chunks it dropped as played. The end of the stream is not checked, because a restarted
    /// engine without a sound device reports no played buffer.
    @Test func aStreamPlaysAgainAfterTheSystemStoppedTheOutput() throws {
        let engine = try OfflineAudioFixture.makeRunningEngine()
        let streamer = try playStream(on: engine)
        #expect(streamer.scheduledChunkStarts == [0, 16, 32])
        engine.engine.stop()
        engine.restartIfStopped()
        engine.decodeQueue.sync {}
        #expect(engine.isRunning)
        #expect(!streamer.isFinished)
        #expect(streamer.scheduledChunkStarts == [0, 16, 32])
    }

    @Test func aSuspendedStreamHoldsNothingAndStartsAtTheSameChunk() throws {
        let engine = try OfflineAudioFixture.makeRunningEngine()
        let streamer = try playStream(on: engine)
        engine.suspend()
        engine.decodeQueue.sync {}
        #expect(streamer.scheduledChunkStarts.isEmpty)
        #expect(!streamer.isFinished)
        engine.restartIfStopped()
        engine.decodeQueue.sync {}
        #expect(streamer.scheduledChunkStarts == [0, 16, 32])
    }
}
