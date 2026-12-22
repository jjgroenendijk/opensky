// Voice playback and the playback clock. A `.fuz` is a lip-sync blob plus a RIFF
// stream. An xWMA payload streams like any `.xwm` effect; a WAVE payload, from a loose
// `.wav` line, plays from one buffer. The lip blob is returned to the caller.
// See docs/skyrim/audio/audio-decoding.md.

import AVFAudio
public import Foundation
import OpenSkyFormatsAudio
import OpenSkyFormatsCore
import simd

/// What a started voice line hands back: the source to track, how long the
/// line runs, and the lip-sync bytes that came with it.
nonisolated public struct VoicePlayback: Equatable, Sendable {
    /// Source id, for `playbackPosition(ofSource:)`, `stopSource(id:)` and the
    /// `onSourceFinished` callback.
    public let sourceID: Int
    /// Playing time in seconds from the xWMA packet table, or nil when the
    /// stream carries no `dpds` chunk.
    public let duration: Double?
    /// `.lip` bytes from the container, or nil when the line has none. Decoded by lip sync,
    /// not here.
    public let lipData: Data?
    /// Nonisolated snapshot of this source's authoritative playback position.
    /// Starts at zero, advances on the audio tick, and becomes nil when the
    /// source is retired or stopped.
    public let clock: VoicePlaybackClock
}

extension WorldAudioEngine {
    /// Plays one `.fuz` voice line at the speaker's head (native units) on the voice
    /// submix. `name` is the VFS path the readout shows. A line without a position, or with a
    /// flat output model, plays without a place.
    @discardableResult
    public func playVoice(
        fuzData: Data,
        name: String,
        worldPosition: SIMD3<Float>?,
        gain: Float = 1,
        isDialoguePartner: Bool = false,
        hasNoCategory: Bool = false,
        outputModel: OutputModelProfile? = nil
    ) throws -> VoicePlayback {
        let container = try FUZFile(data: fuzData)
        let audio = try AudioFileAsset(data: container.audioData)
        var request = AudioPlayRequest(
            name: name,
            category: .voice,
            worldPosition: worldPosition ?? .zero,
            gain: gain
        )
        request.outputModel = outputModel
        let isFlat = worldPosition == nil || outputModel?.routing == .nonPositional
        let sourceID = try isFlat
            ? playNonPositional(asset: audio, request: request)
            : playPositional(asset: audio, request: request)
        let clock = VoicePlaybackClock()
        let duration = Self.duration(of: audio)
        if let source = sources.first(where: { $0.id == sourceID }) {
            source.voiceClock = clock
            source.voiceSeconds = duration
            source.isDialoguePartner = isDialoguePartner
            source.hasNoCategory = hasNoCategory
            startVoice(source)
        }
        return VoicePlayback(
            sourceID: sourceID,
            duration: duration,
            lipData: container.lipData,
            clock: clock
        )
    }

    /// The `.lip` part of a `.fuz` line, read before its audio starts; nil when it has none.
    nonisolated public static func lipData(fuzData: Data) -> Data? {
        attempt { try FUZFile(data: fuzData).lipData }.flatMap(\.self)
    }

    /// A `.wav` line's length from its frames; an `.xwm` line's from its packet table.
    nonisolated static func duration(of audio: AudioFileAsset) -> Double? {
        switch audio {
        case let .wav(file):
            file.format.sampleRate > 0
                ? Double(file.frameCount) / Double(file.format.sampleRate) : nil
        case let .xwm(file): file.declaredDuration
        }
    }

    /// Seconds a source has played, or nil. Subtracts its start from
    /// `playbackClockSeconds`, because `playerTime(forNodeTime:)` hangs offline
    /// rendering (docs/opensky/tools/environment.md). It may run a few ms ahead of the output.
    public func playbackPosition(ofSource id: Int) -> Double? {
        guard let source = sources.first(where: { $0.id == id }) else { return nil }
        let elapsed = playbackClockSeconds - source.startClockSeconds
        return elapsed > 0 ? elapsed : nil
    }

    /// The monotonic playback clock in seconds. Offline it is the manual-rendering
    /// sample time, so tests are deterministic. Live it sums the renderer's
    /// paused-aware frame delta, so it freezes in menu mode.
    public var playbackClockSeconds: Double {
        guard engine.manualRenderingMode == .offline else { return liveClockSeconds }
        let sampleRate = engine.manualRenderingFormat.sampleRate
        guard sampleRate > 0 else { return liveClockSeconds }
        return Double(engine.manualRenderingSampleTime) / sampleRate
    }
}
