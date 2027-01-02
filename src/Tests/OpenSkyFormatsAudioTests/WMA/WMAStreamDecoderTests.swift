// WMA decoding over packets of repeatable noise. Most noise breaks the format, but the seeds
// below give a valid packet. FFmpeg 9.0.2 decodes them to the same samples, within float
// rounding.

import Foundation
@testable import OpenSkyFormatsAudio
import OpenSkyTagsTesting
import Testing

@Suite("WMA packets", .tags(.parser))
struct WMAStreamDecoderTests {
    struct Packet: Sendable {
        let format: WMAStreamFormat
        let seed: UInt64
        let count: Int
        let power: Double
        let middle: Float
    }

    private static let packets = [
        Packet(
            format: WMAStreamFormat(
                channelCount: 2, sampleRate: 44100, blockAlign: 2230, bitRate: 48000
            ),
            seed: 2060, count: 4096, power: 3.1690789e-9, middle: -9.193255e-5
        ),
        Packet(
            format: WMAStreamFormat(
                channelCount: 2, sampleRate: 32000, blockAlign: 2048, bitRate: 48000
            ),
            seed: 208, count: 4096, power: 1.3654738e-11, middle: 6.166048e-6
        ),
        Packet(
            format: WMAStreamFormat(
                channelCount: 1, sampleRate: 22050, blockAlign: 744, bitRate: 20000
            ),
            seed: 535, count: 1024, power: 3.8027639e-9, middle: -2.7776365e-5
        ),
        Packet(
            format: WMAStreamFormat(
                channelCount: 1, sampleRate: 44100, blockAlign: 1487, bitRate: 32000
            ),
            seed: 2190, count: 4096, power: 2.5374264e-11, middle: 0
        )
    ]

    private func noise(seed: UInt64, count: Int) -> Data {
        var noise = CodecTestNoise(seed: seed)
        return Data((0 ..< count).map { _ in UInt8(noise.number(below: 256)) })
    }

    @Test(arguments: 0 ..< 4) func aValidPacketGivesItsSamples(number: Int) throws {
        let packet = Self.packets[number]
        let decoder = try WMAStreamDecoder(format: packet.format)
        let data = noise(seed: packet.seed, count: packet.format.blockAlign)
        let samples = try decoder.decode(packet: data) + decoder.flush()
        #expect(samples.count == packet.count)
        let power = soundPower(samples)
        #expect(abs(power - packet.power) < packet.power * 1e-4)
        #expect(abs(samples[samples.count / 2] - packet.middle) < 1e-8)
        #expect(decoder.flush().isEmpty)
    }

    @Test func aResetDecoderStartsAgain() throws {
        let packet = Self.packets[0]
        let decoder = try WMAStreamDecoder(format: packet.format)
        let data = noise(seed: packet.seed, count: packet.format.blockAlign)
        let first = try decoder.decode(packet: data).count + decoder.flush().count
        decoder.reset()
        #expect(try decoder.decode(packet: data).count + decoder.flush().count == first)
    }

    @Test func noiseGivesAnErrorOrNormalNumbers() throws {
        for packet in Self.packets {
            let decoder = try WMAStreamDecoder(format: packet.format)
            var failures = 0
            for seed in UInt64(1) ... 60 {
                do {
                    let samples = try decoder.decode(
                        packet: noise(seed: seed, count: packet.format.blockAlign)
                    )
                    let allFinite = samples.allSatisfy(\.isFinite)
                    #expect(allFinite)
                } catch is WMAError {
                    failures += 1
                }
            }
            #expect(failures > 0)
        }
    }

    @Test func aShortPacketThrowsAndAnEmptyOneIsSilent() throws {
        let decoder = try WMAStreamDecoder(format: Self.packets[0].format)
        #expect(try decoder.decode(packet: Data()).isEmpty)
        #expect(throws: WMAError.malformedPacket("10 of 2230 bytes")) {
            try decoder.decode(packet: Data(count: 10))
        }
    }

    @Test(arguments: [
        WMAStreamFormat(channelCount: 0, sampleRate: 44100, blockAlign: 2230, bitRate: 48000),
        WMAStreamFormat(channelCount: 3, sampleRate: 44100, blockAlign: 2230, bitRate: 48000),
        WMAStreamFormat(channelCount: 2, sampleRate: 0, blockAlign: 2230, bitRate: 48000),
        WMAStreamFormat(channelCount: 2, sampleRate: 96000, blockAlign: 2230, bitRate: 48000),
        WMAStreamFormat(channelCount: 2, sampleRate: 44100, blockAlign: 0, bitRate: 48000),
        WMAStreamFormat(channelCount: 2, sampleRate: 44100, blockAlign: 2230, bitRate: 0)
    ])
    func anImpossibleHeaderThrows(format: WMAStreamFormat) {
        #expect(throws: WMAError.self) { try WMAStreamDecoder(format: format) }
    }

    @Test func aStreamWithoutExponentCodesIsDeclined() {
        let format = WMAStreamFormat(
            channelCount: 2, sampleRate: 44100, blockAlign: 2230, bitRate: 48000,
            extraData: Data([0, 0, 0, 0, 30, 0])
        )
        #expect(throws: WMAError.unsupported("line spectral exponents")) {
            try WMAStreamDecoder(format: format)
        }
    }
}
