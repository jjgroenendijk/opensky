// WMADecoder tests over synthetic headers and payloads (WMADecoderFixture). These cover
// the header contract, the typed error surface and the requirement that malformed input
// never crashes. Decoding a real payload is a probe against the player's own install, not
// a committed test: no game audio enters this repository.

import Foundation
@testable import OpenSkyAudio
import OpenSkyFormatsAudio
import Testing

struct WMADecoderTests {
    @Test func rejectsForeignFormatTag() {
        let parameters = WMADecoderFixture.parameters(formatTag: 0x0001)
        #expect(throws: WMAError.unsupported("format tag 1")) {
            _ = try WMADecoder(parameters: parameters)
        }
    }

    @Test func rejectsZeroChannels() {
        #expect(throws: WMAError.self) {
            _ = try WMADecoder(parameters: WMADecoderFixture.parameters(channelCount: 0))
        }
    }

    @Test func rejectsAbsurdChannelCount() {
        #expect(throws: WMAError.self) {
            _ = try WMADecoder(parameters: WMADecoderFixture.parameters(channelCount: 4096))
        }
    }

    @Test(arguments: [0, -1, 1_000_000]) func rejectsImplausibleSampleRate(rate: Int) {
        #expect(throws: WMAError.self) {
            _ = try WMADecoder(parameters: WMADecoderFixture.parameters(sampleRate: rate))
        }
    }

    @Test func rejectsZeroBlockAlign() {
        #expect(throws: WMAError.self) {
            _ = try WMADecoder(parameters: WMADecoderFixture.parameters(blockAlign: 0))
        }
    }

    @Test func rejectsWMAProfessional() {
        #expect(throws: WMAError.unsupported("format tag 354")) {
            _ = try WMADecoder(parameters: WMADecoderFixture.parameters(formatTag: 0x0162))
        }
    }

    @Test func rejectsAByteRateThatOverflows() {
        let parameters = WMADecoderFixture.parameters(averageBytesPerSecond: .max)
        #expect(throws: WMAError.self) { _ = try WMADecoder(parameters: parameters) }
    }

    @Test func theOutputHasTheRateAndChannelsOfTheHeader() throws {
        let decoder = try WMADecoder(parameters: WMADecoderFixture.parameters())
        #expect(decoder.outputSampleRate == 44100)
        #expect(decoder.outputChannelCount == 2)
    }

    @Test func acceptsMonoAndCommonSampleRates() throws {
        let parameters = WMADecoderFixture.parameters(
            channelCount: 1,
            sampleRate: 32000,
            blockAlign: 743
        )
        let decoder = try WMADecoder(parameters: parameters)
        #expect(decoder.outputChannelCount == 1)
        #expect(decoder.outputSampleRate == 32000)
    }

    @Test func emptyPacketProducesNoSamples() throws {
        let decoder = try WMADecoder(parameters: WMADecoderFixture.parameters())
        #expect(try decoder.decode(packet: Data()).isEmpty)
    }

    @Test func garbagePacketsNeverCrash() throws {
        let decoder = try WMADecoder(parameters: WMADecoderFixture.parameters())
        for size in [1, 16, 512, 2972] {
            let packet = WMADecoderFixture.noisePacket(byteCount: size)
            // Either outcome is acceptable; crashing or reading out of bounds is not.
            _ = try? decoder.decode(packet: packet)
        }
        decoder.reset()
        _ = decoder.flush()
    }

    @Test func flushOnAnUntouchedDecoderYieldsNothing() throws {
        let decoder = try WMADecoder(parameters: WMADecoderFixture.parameters())
        #expect(decoder.flush().isEmpty)
    }

    @Test func rejectsMoreChannelsThanWMAv2Defines() {
        #expect(throws: WMAError.self) {
            _ = try WMADecoder(parameters: WMADecoderFixture.parameters(channelCount: 6))
        }
    }

    @Test func staticDecodeReportsContainerFormat() throws {
        let parameters = WMADecoderFixture.parameters()
        let audio = try WMADecoder.decode(packets: [], parameters: parameters)
        #expect(audio.sampleRate == 44100)
        #expect(audio.channelCount == 2)
        #expect(audio.samples.isEmpty)
    }

    @Test func streamingOverloadWithEmptyInputInvokesNoCallback() throws {
        let parameters = WMADecoderFixture.parameters()
        var invocations = 0
        try WMADecoder.decode(packets: [], parameters: parameters) { _ in
            invocations += 1
        }
        #expect(invocations == 0)
    }

    @Test func streamingOverloadDeliversOnlyNonEmptyChunks() {
        // Garbage payloads cannot produce valid WMA frames reliably, so the test pins the
        // invariants the streaming contract guarantees without real PCM: it returns
        // without trapping, and every chunk it delivers is non-empty (the decode loop's
        // `!samples.isEmpty` guard). A decode throw is acceptable and swallowed here, as
        // in `garbagePacketsNeverCrash`; a trap or an empty delivered chunk is not.
        let parameters = WMADecoderFixture.parameters()
        var deliveredEmpty = false
        for size in [1, 16, 512, 2972] {
            let packet = WMADecoderFixture.noisePacket(byteCount: size)
            try? WMADecoder.decode(packets: [packet], parameters: parameters) { chunk in
                if chunk.isEmpty {
                    deliveredEmpty = true
                }
            }
        }
        #expect(deliveredEmpty == false)
    }
}

struct DecodedAudioTests {
    @Test func framesAndDurationFollowChannelCount() {
        let audio = DecodedAudio(
            sampleRate: 48000,
            channelCount: 2,
            samples: [Float](repeating: 0, count: 9600)
        )
        #expect(audio.frameCount == 4800)
        #expect(abs(audio.duration - 0.1) < 1e-6)
    }

    @Test func degenerateFormatDoesNotDivideByZero() {
        let audio = DecodedAudio(sampleRate: 0, channelCount: 0, samples: [1, 2, 3])
        #expect(audio.frameCount == 0)
        #expect(audio.duration == 0)
    }
}
