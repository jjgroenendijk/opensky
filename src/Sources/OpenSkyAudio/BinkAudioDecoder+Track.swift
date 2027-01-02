// Decodes a whole sound track of a Bink movie.

public import Foundation
public import OpenSkyFormatsAudio

nonisolated extension BinkAudioDecoder {
    /// The whole track of a short movie, such as the startup logo.
    public static func decodeTrack(
        _ trackIndex: Int, of movie: BinkMovie, data: Data
    ) throws -> DecodedAudio {
        guard movie.audioTracks.indices.contains(trackIndex) else {
            throw BinkMovieError.malformed("no audio track \(trackIndex)")
        }
        let track = movie.audioTracks[trackIndex]
        let decoder = try BinkAudioDecoder(track: track)
        var samples: [Float] = []
        for frame in movie.frames.indices {
            let packets = try movie.packets(ofFrame: frame, in: data)
            if let packet = packets.audio[trackIndex] {
                try samples.append(contentsOf: decoder.decode(packet: packet))
            }
        }
        return DecodedAudio(
            sampleRate: track.sampleRate, channelCount: track.channelCount, samples: samples
        )
    }
}
