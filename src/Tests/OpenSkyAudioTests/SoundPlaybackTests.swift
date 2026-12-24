// The rate, the level, and the load rank of one play, over made-up descriptors.
// See docs/skyrim/audio/sound-mix.md#pitch-and-level-of-one-play.

import AVFAudio
@testable import OpenSkyAudio
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsTesting
import simd
import Testing

struct SoundPlaybackTests {
    private static func parameters(
        shift: Int = 0, variance: Int = 0, priority: Int = 128, decibels: Int = 0,
        attenuation: Float = 0
    ) -> SoundDescriptor.Parameters {
        SoundDescriptor.Parameters(
            frequencyShiftPercent: shift, frequencyVariancePercent: variance,
            priority: priority, decibelVariance: decibels, staticAttenuationDecibels: attenuation
        )
    }

    private static func plays(
        _ parameters: SoundDescriptor.Parameters?, pitch: Float = 1, count: Int = 1
    ) -> [SoundPlayback] {
        var random = SplitMix64(seed: 7)
        return (0 ..< count).map { _ in
            SoundPlayback(path: "a.wav", parameters: parameters, pitch: pitch, random: &random)
        }
    }

    private static func decibels(_ play: SoundPlayback) -> Float {
        20 * log10(play.gain)
    }

    /// The shift is a plain ratio, limited to 0.1 to 2 before the random part.
    @Test func theShiftScalesTheRate() throws {
        for (shift, rate) in [(0, 1), (10, 1.1), (-30, 0.7), (-128, 0.1), (127, 2)] as [(
            Int,
            Float
        )] {
            let play = try #require(Self.plays(Self.parameters(shift: shift)).first)
            #expect(abs(play.rate - rate) < 0.0001)
        }
    }

    /// Shift 10, variance 8, 6 dB of random level, and 3.08 dB of static attenuation.
    @Test func theRandomPartsStayInTheirRange() throws {
        let plays = Self.plays(
            Self.parameters(shift: 10, variance: 8, decibels: 6, attenuation: 3.08), count: 500
        )
        let rates = plays.map(\.rate)
        #expect(rates.allSatisfy { $0 > 1.0199 && $0 < 1.1801 })
        #expect(try #require(rates.min()) < 1.03)
        #expect(try #require(rates.max()) > 1.17)
        let levels = plays.map(Self.decibels)
        #expect(levels.allSatisfy { $0 < -3.079 && $0 > -9.071 })
        #expect(try #require(levels.min()) < -8.8)
        #expect(try #require(levels.max()) > -3.3)
    }

    @Test func theCategoryPitchMultipliesAndTheRateStopsAtTwo() throws {
        let slowed = try #require(Self.plays(Self.parameters(shift: 10), pitch: 0.5).first)
        #expect(abs(slowed.rate - 0.55) < 0.0001)
        let fast = try #require(Self.plays(Self.parameters(shift: 50), pitch: 1.5).first)
        #expect(fast.rate == 2)
    }

    @Test func theLevelStopsAtMinusOneHundredDecibels() throws {
        let play = try #require(Self.plays(Self.parameters(attenuation: 300)).first)
        #expect(abs(Self.decibels(play) + 100) < 0.01)
    }

    @Test func aSoundWithoutValuesPlaysPlain() {
        let plain = Self.plays(nil)
        #expect(plain.first?.rate == 1)
        #expect(plain.first?.gain == 1)
    }

    @Test func thePriorityRanksTheLoad() {
        #expect(SoundLoadRank(priority: 0) == .atOnce)
        #expect(SoundLoadRank(priority: 64) == .atOnce)
        #expect(SoundLoadRank(priority: 65) == .background)
        #expect(SoundLoadRank(priority: 128) == .background)
        #expect(SoundLoadRank(priority: 129) == .backgroundNotKept)
    }
}

/// The engine plays a request at its rate on both paths. Offline rendering.
@MainActor
struct PlaybackRateTests {
    @Test func aRateOutsideTheNodesRangeGoesIntoTheSampleRate() throws {
        let slow = try PlaybackRate(0.46, routing: .positional)
        #expect(slow.node == 0.5)
        #expect(abs(slow.sampleRateScale - 0.92) < 0.0001)
        let near = try PlaybackRate(1.18, routing: .positional)
        #expect(near.node == 1.18)
        #expect(near.sampleRateScale == 1)
        let flat = try PlaybackRate(1.18, routing: .nonPositional)
        #expect(flat.node == 1)
        #expect(abs(flat.sampleRateScale - 1.18) < 0.0001)
        #expect(throws: AudioEngineError.self) {
            _ = try PlaybackRate(0, routing: .positional)
        }
    }

    /// At rate 2 a 0.4 s tone lasts 0.2 s, whenever the node starts it.
    @Test(arguments: [AudioRouting.positional, .nonPositional])
    func aFasterSoundEndsSooner(routing: AudioRouting) throws {
        func seconds(rate: Float) throws -> Double {
            let engine = try OfflineAudioFixture.makeRunningEngine()
            engine.updateListener(worldPosition: .zero, yaw: 0, pitch: 0)
            var request = AudioPlayRequest(
                name: "tone", category: .effects, worldPosition: SIMD3(64, 0, 0)
            )
            request.rate = rate
            let tone = try OfflineAudioFixture.makeToneBuffer(seconds: 0.4)
            if routing == .positional {
                try engine.playPositional(buffer: tone, request: request)
            } else {
                try engine.playNonPositional(buffer: tone, request: request)
            }
            return try OfflineAudioFixture.audibleSeconds(engine)
        }
        let plain = try seconds(rate: 1)
        let fast = try seconds(rate: 2)
        #expect(abs(plain - 0.4) < 0.03)
        #expect(abs(fast - 0.2) < 0.03)
    }

    /// The measurement itself: a sound that starts late is still measured whole.
    @Test func aLateToneIsMeasuredWhole() throws {
        let engine = try OfflineAudioFixture.makeRunningEngine()
        let request = AudioPlayRequest(
            name: "tone", category: .effects, worldPosition: SIMD3(64, 0, 0)
        )
        try engine.playNonPositional(
            buffer: OfflineAudioFixture.makeToneBuffer(seconds: 0.4, after: 0.75), request: request
        )
        #expect(try abs(OfflineAudioFixture.audibleSeconds(engine) - 0.4) < 0.03)
    }

    /// The next play of a pooled node takes its own rate.
    @Test func aReusedNodeTakesTheNewRate() throws {
        let engine = try OfflineAudioFixture.makeRunningEngine()
        var request = AudioPlayRequest(
            name: "tone", category: .effects, worldPosition: SIMD3(64, 0, 0)
        )
        request.rate = 1.5
        let first = try engine.playPositional(
            buffer: OfflineAudioFixture.makeToneBuffer(), request: request
        )
        let node = try #require(engine.sources.first { $0.id == first }?.node)
        #expect(node.rate == 1.5)
        engine.stopSource(id: first)
        request.rate = 0.75
        try engine.playPositional(
            buffer: OfflineAudioFixture.makeToneBuffer(), request: request
        )
        #expect(engine.sources.last?.node === node)
        #expect(node.rate == 0.75)
    }
}

/// A play drawn from a record: its values reach the request.
@MainActor
struct NextPlayTests {
    @Test func aDescriptorsValuesReachTheRequest() throws {
        let records = SoundRecordTests()
        var values = Data([UInt8(bitPattern: -20), 0, 192, 0])
        values.appendUInt16(600)
        let descriptor = ESMFixture.soundDescriptorType
            + ESMFixture.field("ANAM", ESMFixture.zstring("fx\\a.wav"))
            + ESMFixture.field("BNAM", values)
        let store = try records.soundStore(
            descriptors: ESMFixture.record("SNDR", formID: 0x200, data: descriptor),
            sounds: Data()
        )
        let sound = try store.resolveAny(FormID(0x200))
        let play = try #require(try OfflineAudioFixture.makeRunningEngine().nextPlay(of: sound))
        #expect(play.path == "sound\\fx\\a.wav")
        #expect(play.loadRank == .backgroundNotKept)
        var request = AudioPlayRequest(
            name: play.path, category: .effects, worldPosition: .zero, gain: 0.5
        )
        request.apply(play)
        #expect(abs(request.rate - 0.8) < 0.0001)
        #expect(abs(request.gain - 0.5 * 0.501_187) < 0.0001)
    }
}
