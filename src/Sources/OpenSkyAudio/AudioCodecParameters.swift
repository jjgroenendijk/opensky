// Codec description handed to WMADecoder by whichever container framed the payload.
// The fields mirror WAVEFORMATEX, which is what an xWMA RIFF "fmt " chunk carries, but the
// type is deliberately container-agnostic so a future container can reuse the decoder.
// See docs/opensky/decisions/ffmpeg-audio.md.

public import Foundation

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
    /// `WAVEFORMATEX.cbSize` bytes of codec-private data following the fixed header.
    let extradata: Data
}

/// Decoded PCM: interleaved 32-bit float, native endianness, one canonical shape whatever
/// sample format the underlying decoder happened to produce.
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

/// Failures the decoder reports. Every case is recoverable by the caller: nothing here
/// leaves a half-built decoder behind, and no case is reachable from valid input.
nonisolated public enum FFmpegDecoderError: Error, Equatable {
    /// The container described a codec this decoder does not implement.
    case unsupportedFormatTag(UInt16)
    /// A header field is outside the range the decoder can act on.
    case invalidParameters(String)
    /// The linked ffmpeg build lacks the decoder, which means it was misconfigured.
    case decoderUnavailable
    /// An ffmpeg allocation returned null; the argument names what could not be allocated.
    case allocationFailed(String)
    /// `avcodec_open2` refused the parameters; the code is the raw ffmpeg error.
    case openFailed(code: Int32)
    /// A packet could not be decoded; the code is the raw ffmpeg error.
    case decodeFailed(code: Int32)
    /// Conversion to interleaved float failed; the code is the raw ffmpeg error.
    case resampleFailed(code: Int32)
    /// The decoder emitted a sample format libswresample declined to convert.
    case unsupportedSampleFormat(Int32)
    /// A video decoder emitted a pixel format other than 8-bit YCbCr 4:2:0.
    case unsupportedPixelFormat(Int32)
}
