// Moving a source to another place in its file, for the loops and cue points of music.

import AVFAudio
import Foundation
@testable import OpenSkyAudio
import OpenSkyFormatsAudio
import OpenSkyFormatsTesting
import Testing

@MainActor
struct WorldAudioEngineSeekTests {
    /// A second of mono samples that count up.
    private static let wav = WAVFixture.file(
        channels: 1, sampleRate: 22050, bits: 16, samples: (0 ..< 22050).map { Int16($0) }
    )

    @Test func aJumpKeepsTheGainAndTheFade() throws {
        let engine = try MusicAudioFixture.makeRunningEngine()
        let id = try engine.playNonPositional(
            asset: AudioFileAsset(data: Self.wav),
            request: .nonPositional(name: "song", category: .music, gain: 0.5)
        )
        engine.fadeSource(id: id, to: 0, overSeconds: 2)
        engine.advanceFades(deltaTime: 1)
        let moved = try #require(try engine.jumpSource(id: id, to: 0.4))
        let source = try #require(engine.sources.first)
        #expect(engine.sources.map(\.id) == [moved])
        #expect(source.name == "song")
        #expect(source.gain == 0.5)
        #expect(abs(source.fadeGain - 0.5) < 0.001)
        #expect(engine.isFading(id: moved))
        #expect(source.startOffsetSeconds == 0.4)
    }

    @Test func aSourceWithoutAFileCannotJump() throws {
        let engine = try MusicAudioFixture.makeRunningEngine()
        let id = try MusicAudioFixture.playMusic(engine)
        #expect(try engine.jumpSource(id: id, to: 1) == nil)
        #expect(engine.sources.map(\.id) == [id], "it plays on")
    }

    @Test func theTailStartsAtTheAskedSample() throws {
        let file = try WAVFile(data: Self.wav)
        let whole = try WorldAudioEngine.makeBuffer(wav: file, downmixToMono: false)
        let tail = WorldAudioEngine.tail(of: whole, from: 0.25)
        #expect(tail.frameLength == 16538)
        let first = unsafe tail.floatChannelData.map { unsafe $0[0][0] }
        #expect(abs((first ?? 0) - 5512.0 / 32768) < 1e-4)
        #expect(WorldAudioEngine.tail(of: whole, from: 0) === whole)
        #expect(WorldAudioEngine.tail(of: whole, from: 5) === whole, "nothing is left")
    }
}
