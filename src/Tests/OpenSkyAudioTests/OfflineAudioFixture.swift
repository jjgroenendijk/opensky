// The offline engine, test tone, and level reading that the world-audio suites
// share. Nothing plays: the engine renders in manual mode.

import AVFAudio
@testable import OpenSkyAudio
import Testing

@MainActor
enum OfflineAudioFixture {
    static let sampleRate = 44100.0

    /// A stereo engine in manual rendering mode, already enabled and running.
    static func makeRunningEngine() throws -> WorldAudioEngine {
        let format = try #require(
            AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)
        )
        let engine = WorldAudioEngine(manualRenderingFormat: format)
        engine.isEnabled = true
        try #require(engine.isRunning, "offline engine failed: \(engine.unavailableReason ?? "")")
        return engine
    }

    /// A mono 440 Hz tone at half scale, after `silence` seconds of nothing.
    static func makeToneBuffer(
        seconds: Double = 0.25, after silence: Double = 0
    ) throws -> AVAudioPCMBuffer {
        let format = try #require(
            AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1)
        )
        let lead = Int(silence * sampleRate)
        let frameCount = AVAudioFrameCount(lead + Int(seconds * sampleRate))
        let buffer = try #require(
            AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount)
        )
        let channel = unsafe try #require(buffer.floatChannelData?[0])
        for frame in 0 ..< Int(frameCount) {
            let phase = 2 * .pi * 440 * Float(frame - lead) / Float(sampleRate)
            unsafe channel[frame] = frame < lead ? 0 : sinf(phase) * 0.5
        }
        buffer.frameLength = frameCount
        return buffer
    }

    /// Renders about 0.2 s and returns the RMS level of each channel.
    static func channelRMS(_ engine: WorldAudioEngine) throws -> [Float] {
        let format = engine.engine.manualRenderingFormat
        let chunk = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4096))
        var sums = [Float](repeating: 0, count: Int(format.channelCount))
        var frames = 0
        while frames < 8820 {
            let status = try engine.engine.renderOffline(4096, to: chunk)
            guard status == .success else { break }
            let channels = unsafe try #require(chunk.floatChannelData)
            for channel in 0 ..< Int(format.channelCount) {
                for frame in 0 ..< Int(chunk.frameLength) {
                    let sample = unsafe channels[channel][frame]
                    sums[channel] += sample * sample
                }
            }
            frames += Int(chunk.frameLength)
        }
        return sums.map { sqrtf($0 / Float(max(frames, 1))) }
    }

    /// Renders until the sound has ended and returns the time from its first to its last
    /// audible sample. A node can start some render cycles late, so a fixed length can cut
    /// the end off its sound.
    static func audibleSeconds(_ engine: WorldAudioEngine) throws -> Double {
        let format = engine.engine.manualRenderingFormat
        let chunk = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4096))
        let silenceAfter = Int(format.sampleRate / 4)
        let started = ContinuousClock.now
        var (first, last): (Int?, Int) = (nil, 0)
        var frames = 0
        while first == nil || frames - last < silenceAfter {
            try #require(started.duration(to: .now) < .seconds(20), "the sound does not end")
            let status = try engine.engine.renderOffline(4096, to: chunk)
            try #require(status == .success)
            let channel = unsafe try #require(chunk.floatChannelData?[0])
            for frame in 0 ..< Int(chunk.frameLength) {
                let sample = unsafe channel[frame]
                guard abs(sample) > 0.005 else { continue }
                first = first ?? frames + frame
                last = frames + frame
            }
            frames += Int(chunk.frameLength)
        }
        return try Double(last - #require(first)) / format.sampleRate
    }
}
