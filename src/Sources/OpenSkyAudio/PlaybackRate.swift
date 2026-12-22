// Plays a file faster or slower. The environment node changes the rate of its player nodes
// between 0.5 and 2, and that lets one-shots share pooled nodes. The rest of a rate goes
// into the sample rate that the PCM says it has.

import AVFAudio

nonisolated struct PlaybackRate {
    static let nodeRange: ClosedRange<Float> = 0.5 ... 2

    /// `AVAudio3DMixing.rate` of the player node.
    let node: Float
    let sampleRateScale: Double

    /// Throws for a rate that plays nothing.
    init(_ rate: Float, routing: AudioRouting) throws {
        guard rate.isFinite, rate > 0 else { throw AudioEngineError.formatUnavailable }
        node = routing == .positional
            ? min(max(rate, Self.nodeRange.lowerBound), Self.nodeRange.upperBound) : 1
        sampleRateScale = Double(rate / node)
    }

    func format(sampleRate: Double, channels: AVAudioChannelCount) throws -> AVAudioFormat {
        guard
            channels > 0,
            let format = AVAudioFormat(
                standardFormatWithSampleRate: sampleRate * sampleRateScale, channels: channels
            )
        else { throw AudioEngineError.formatUnavailable }
        return format
    }

    /// The same samples under the scaled sample rate.
    func scaled(_ buffer: AVAudioPCMBuffer) throws -> AVAudioPCMBuffer {
        guard sampleRateScale != 1 else { return buffer }
        let format = try format(
            sampleRate: buffer.format.sampleRate, channels: buffer.format.channelCount
        )
        guard
            buffer.format.isStandard,
            let copy = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: buffer.frameLength),
            let source = unsafe buffer.floatChannelData,
            let target = unsafe copy.floatChannelData
        else { throw AudioEngineError.formatUnavailable }
        copy.frameLength = buffer.frameLength
        for channel in 0 ..< Int(format.channelCount) {
            unsafe target[channel].update(
                from: source[channel], count: Int(buffer.frameLength)
            )
        }
        return copy
    }
}
