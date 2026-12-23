// Moving a source to another place in its file, which the game's music does for loops
// and cue points (docs/skyrim/audio/music.md#stops-finales-and-loops).

import AVFAudio

extension WorldAudioEngine {
    /// Plays the file of a non-positional source on from `seconds`. A stream cannot seek,
    /// so a new source starts there with the old one's gain and fade, and the old one stops.
    /// - Returns: the new source's id, or nil when no source with a file has the id.
    public func jumpSource(id: Int, to seconds: Double) throws -> Int? {
        guard let old = sources.first(where: { $0.id == id }), let asset = old.asset else {
            return nil
        }
        var request = AudioPlayRequest.nonPositional(
            name: old.name, category: old.category, gain: old.gain, loops: old.loops
        )
        request.rate = old.rate
        request.soundCategory = old.soundCategory
        request.startSeconds = seconds
        let fresh = try playNonPositional(asset: asset, request: request)
        if let source = sources.first(where: { $0.id == fresh }) {
            source.fadeGain = old.fadeGain
            source.activeFade = old.activeFade
            applyVolume(to: source)
        }
        stopSource(id: id)
        return fresh
    }

    /// The part of `buffer` from `seconds` on; the whole buffer when nothing is left.
    static func tail(of buffer: AVAudioPCMBuffer, from seconds: Double) -> AVAudioPCMBuffer {
        let first = Int(max(seconds, 0) * buffer.format.sampleRate)
        let count = Int(buffer.frameLength) - first
        guard
            first > 0, count > 0,
            let tail = AVAudioPCMBuffer(
                pcmFormat: buffer.format, frameCapacity: AVAudioFrameCount(count)
            ),
            let source = unsafe buffer.floatChannelData, let target = unsafe tail.floatChannelData
        else { return buffer }
        for channel in 0 ..< Int(buffer.format.channelCount) {
            unsafe target[channel].update(from: source[channel] + first, count: count)
        }
        tail.frameLength = AVAudioFrameCount(count)
        return tail
    }
}
