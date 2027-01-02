// Bink sound decoding over packets built in code. FFmpeg 9.0.2 decodes the same packets to
// the same power and samples, within float rounding.

import Foundation
@testable import OpenSkyFormatsAudio
import OpenSkyTagsTesting
import Testing

struct SoundExpectation: Sendable {
    let count: Int
    let power: Double
    let index: Int
    let sample: Float
}

/// The mean of the squares.
func soundPower(_ samples: [Float]) -> Double {
    samples.reduce(0) { $0 + Double($1) * Double($1) } / Double(samples.count)
}

@Suite("Bink sound", .tags(.parser))
struct BinkAudioDecoderTests {
    private static let tracks = [
        BinkAudioTrack(id: 0, sampleRate: 48000, channelCount: 2, usesDCT: true),
        BinkAudioTrack(id: 0, sampleRate: 48000, channelCount: 2, usesDCT: false),
        BinkAudioTrack(id: 0, sampleRate: 22050, channelCount: 1, usesDCT: true),
        BinkAudioTrack(id: 0, sampleRate: 11025, channelCount: 1, usesDCT: false)
    ]
    private static let expected = [
        SoundExpectation(count: 23040, power: 0.225736, index: 1000, sample: 0.677534),
        SoundExpectation(count: 23040, power: 0.692600, index: 1000, sample: 0.635481),
        SoundExpectation(count: 5760, power: 0.517661, index: 1000, sample: -0.746533),
        SoundExpectation(count: 2880, power: 0.368332, index: 1000, sample: 0.0971547)
    ]

    @Test(arguments: 0 ..< 4) func bothTransformsGiveTheSamples(number: Int) throws {
        let track = Self.tracks[number]
        let expected = Self.expected[number]
        var packets = try BinkTestSound(track: track, seed: UInt64(number + 1))
        let decoder = try BinkAudioDecoder(track: track)
        let samples = try (0 ..< 3).flatMap { _ in try decoder.decode(packet: packets.packet()) }
        #expect(samples.count == expected.count)
        #expect(abs(soundPower(samples) - expected.power) < 1e-4)
        #expect(abs(samples[expected.index] - expected.sample) < 2e-4)
    }

    @Test func damagedPacketsGiveAnErrorOrSamples() throws {
        for track in Self.tracks {
            var packets = try BinkTestSound(track: track, seed: 5)
            var noise = CodecTestNoise(seed: 9)
            let decoder = try BinkAudioDecoder(track: track)
            for _ in 0 ..< 20 {
                var packet = packets.packet()
                packet = packet.prefix(noise.number(below: packet.count))
                for _ in 0 ..< 3 where !packet.isEmpty {
                    packet[noise.number(below: packet.count)] ^= UInt8(1 << noise.number(below: 8))
                }
                do {
                    let samples = try decoder.decode(packet: packet)
                    let allFinite = samples.allSatisfy(\.isFinite)
                    #expect(allFinite)
                } catch is BinkMovieError {
                    continue
                }
            }
        }
    }

    @Test(arguments: [0, 3, 8]) func aPacketWithoutRoomForABlockThrows(byteCount: Int) throws {
        for track in Self.tracks {
            var packets = try BinkTestSound(track: track, seed: 5)
            let decoder = try BinkAudioDecoder(track: track)
            let packet = packets.packet().prefix(byteCount)
            #expect(throws: BinkMovieError.self) { _ = try decoder.decode(packet: packet) }
        }
    }

    @Test func anImpossibleTrackThrows() {
        for (rate, channels) in [(0, 1), (48000, 0), (48000, 3)] {
            let track = BinkAudioTrack(
                id: 0, sampleRate: rate, channelCount: channels, usesDCT: true
            )
            #expect(throws: BinkMovieError.self) { try BinkAudioDecoder(track: track) }
        }
    }
}
