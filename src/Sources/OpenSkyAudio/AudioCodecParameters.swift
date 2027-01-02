// Codec description handed to WMADecoder by whichever container framed the payload.
// The fields mirror WAVEFORMATEX, which is what an xWMA RIFF "fmt " chunk carries, but the
// type is deliberately container-agnostic so a future container can reuse the decoder.
// See docs/opensky/decisions/audio-video-decoders.md.

public import Foundation
public import OpenSkyFormatsAudio

/// Everything the decoder needs to interpret a stream of compressed packets.
nonisolated public struct AudioCodecParameters: Equatable, Sendable {
    /// `WAVEFORMATEX.wFormatTag`. WMAv2 is `0x0161`.
    public let formatTag: UInt16
    public let channelCount: Int
    public let sampleRate: Int
    /// `WAVEFORMATEX.nBlockAlign`: the size in bytes of one compressed packet.
    public let blockAlign: Int
    /// `WAVEFORMATEX.nAvgBytesPerSec`, used only to reconstruct the nominal bit rate.
    public let averageBytesPerSecond: Int
    /// `WAVEFORMATEX.cbSize` bytes of codec-private data following the fixed header. Vanilla
    /// `.xwm` files have none.
    let extradata: Data
}

nonisolated extension AudioCodecParameters {
    /// Decoder parameters for a framed `.xwm` file.
    public init(xwm codec: XWMCodecParameters) {
        self.init(
            formatTag: codec.formatTag,
            channelCount: codec.channelCount,
            sampleRate: codec.sampleRate,
            blockAlign: codec.blockAlign,
            averageBytesPerSecond: codec.averageBytesPerSecond,
            extradata: codec.extraData
        )
    }
}

/// Decoded PCM: interleaved 32-bit float.
nonisolated public struct DecodedAudio: Equatable, Sendable {
    public let sampleRate: Int
    public let channelCount: Int
    public let samples: [Float]

    public init(sampleRate: Int, channelCount: Int, samples: [Float]) {
        self.sampleRate = sampleRate
        self.channelCount = channelCount
        self.samples = samples
    }

    /// Sample frames, that is one value per channel counted once.
    public var frameCount: Int {
        channelCount > 0 ? samples.count / channelCount : 0
    }

    public var duration: Double {
        sampleRate > 0 ? Double(frameCount) / Double(sampleRate) : 0
    }
}
