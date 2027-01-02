// The sound track of a synthetic movie. Its packets are counter bytes: noise, but long
// enough for one block each.

import Foundation
import OpenSkyAudio
import OpenSkyFormatsAudio
import OpenSkyFormatsTesting
import Testing

struct BinkAudioTrackTests {
    private static let file = BinkFixture.file(
        tracks: [.init(id: 1), .init(id: 0, rate: 11025, flags: 0)],
        frames: [
            .init(audioSizes: [0, 60]), .init(audioSizes: [0, 0]), .init(audioSizes: [0, 60])
        ]
    )

    @Test func aTrackIsItsPacketsInOrder() throws {
        let movie = try BinkMovie(data: Self.file)
        let decoder = try BinkAudioDecoder(track: movie.audioTracks[1])
        let packet = BinkFixture.packet(60, tag: 0x41)
        let expected = try decoder.decode(packet: packet) + decoder.decode(packet: packet)
        let sound = try BinkAudioDecoder.decodeTrack(1, of: movie, data: Self.file)
        #expect(!expected.isEmpty)
        #expect(sound == DecodedAudio(sampleRate: 11025, channelCount: 1, samples: expected))
    }

    @Test func aTrackTheMovieDoesNotHaveThrows() throws {
        let movie = try BinkMovie(data: Self.file)
        #expect(throws: BinkMovieError.malformed("no audio track 2")) {
            try BinkAudioDecoder.decodeTrack(2, of: movie, data: Self.file)
        }
    }
}
