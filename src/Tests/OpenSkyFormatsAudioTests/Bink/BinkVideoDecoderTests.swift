// Bink picture decoding over packets built in code. The expected hashes were checked once:
// FFmpeg 9.0.2 decodes the same packets to the same bytes.

import Foundation
@testable import OpenSkyFormatsAudio
import OpenSkyFormatsCore
import OpenSkyFormatsTesting
import OpenSkyTagsTesting
import Testing

@Suite("Bink pictures", .tags(.parser))
struct BinkVideoDecoderTests {
    private static let videoFlagsOffset = 36

    private func movie(
        _ revision: Character, width: UInt32 = 72, height: UInt32 = 56, hasAlpha: Bool = false
    ) throws -> BinkMovie {
        var data = BinkFixture.file(revision: revision, width: width, height: height)
        if hasAlpha { data[Self.videoFlagsOffset + 2] = 0x10 }
        return try BinkMovie(data: data)
    }

    private func hash(_ picture: MoviePicture) -> UInt64 {
        (picture.luma + picture.chromaBlue + picture.chromaRed).reduce(0xCBF2_9CE4_8422_2325) {
            ($0 ^ UInt64($1)) &* 0x100_0000_01B3
        }
    }

    /// One plane per entry: luma, then Cb and Cr, each of one colour.
    private func flatPacket(_ movie: BinkMovie, colours: [Int]) throws -> Data {
        let revision = try #require(BinkRevision(rawValue: movie.revision))
        var writer = BinkBitWriter()
        if revision.hasPlaneHeaders { writer.put(0, 32) }
        for (index, colour) in colours.enumerated() {
            let size = BinkPlaneSize(
                pictureWidth: movie.width, pictureHeight: movie.height, isHalf: index > 0
            )
            let row = Array(repeating: BinkTestBlock.fill(colour), count: size.blocksAcross)
            BinkPlaneWriter(size: size, revision: revision)
                .write(Array(repeating: row, count: size.blocksDown), to: &writer)
        }
        return writer.data
    }

    struct Expected: Sendable {
        let revision: Character
        let hasAlpha: Bool
        let hash: UInt64
    }

    @Test(arguments: [
        Expected(revision: "f", hasAlpha: false, hash: 0x30EC_A39E_DC4C_001D),
        Expected(revision: "g", hasAlpha: false, hash: 0x30EC_A39E_DC4C_001D),
        Expected(revision: "h", hasAlpha: true, hash: 0x0A0F_74D6_6F23_6EBB),
        Expected(revision: "i", hasAlpha: false, hash: 0xA54D_8C72_6F9C_3DEF),
        Expected(revision: "k", hasAlpha: true, hash: 0x9ABA_095D_60F1_7405)
    ])
    func everyBlockTypeDecodesInEveryRevision(expected: Expected) throws {
        let movie = try movie(expected.revision, hasAlpha: expected.hasAlpha)
        var packets = try BinkTestPicture(movie: movie, seed: 7)
        let decoder = try BinkVideoDecoder(movie: movie)
        var last: MoviePicture?
        for frame in 0 ..< 6 {
            last = try decoder.decode(packet: packets.packet(isFirst: frame == 0))
        }
        let picture = try #require(last)
        #expect(hash(picture) == expected.hash)
        #expect(picture.isFullRange == (expected.revision == "k"))
    }

    @Test func aPictureOfOddSizeKeepsItsVisiblePart() throws {
        let movie = try movie("i", width: 13, height: 9)
        let decoder = try BinkVideoDecoder(movie: movie)
        let picture = try decoder.decode(packet: flatPacket(movie, colours: [40, 50, 60]))
        #expect(picture.luma == Data(repeating: 40, count: 13 * 9))
        // Revision i sends Cr before Cb.
        #expect(picture.chromaBlue == Data(repeating: 60, count: 7 * 5))
        #expect(picture.chromaRed == Data(repeating: 50, count: 7 * 5))
    }

    @Test func aSkippedBlockKeepsTheLastPicture() throws {
        let movie = try movie("i", width: 16, height: 16)
        let decoder = try BinkVideoDecoder(movie: movie)
        let first = try decoder.decode(packet: flatPacket(movie, colours: [90, 91, 92]))
        var writer = BinkBitWriter()
        writer.put(0, 32)
        for isHalf in [false, true, true] {
            let size = BinkPlaneSize(pictureWidth: 16, pictureHeight: 16, isHalf: isHalf)
            let row = Array(repeating: BinkTestBlock.skip, count: size.blocksAcross)
            BinkPlaneWriter(size: size, revision: .letterI)
                .write(Array(repeating: row, count: size.blocksDown), to: &writer)
        }
        #expect(try decoder.decode(packet: writer.data) == first)
    }

    @Test func aBlockFromOutsideThePictureThrowsAndKeepsTheLastPicture() throws {
        let movie = try movie("i", width: 8, height: 8)
        let decoder = try BinkVideoDecoder(movie: movie)
        let good = try flatPacket(movie, colours: [10, 20, 30])
        let first = try decoder.decode(packet: good)
        let size = BinkPlaneSize(pictureWidth: 8, pictureHeight: 8, isHalf: false)
        var writer = BinkBitWriter()
        writer.put(0, 32)
        BinkPlaneWriter(size: size, revision: .letterI).write(
            [[BinkTestBlock(type: 2, values: [.motionX: [-1], .motionY: [0]])]], to: &writer
        )
        #expect(throws: BinkMovieError.self) { try decoder.decode(packet: writer.data) }
        #expect(try decoder.decode(packet: good) == first)
    }

    @Test func damagedPacketsGiveAnErrorOrAPicture() throws {
        for revision in "fghik" {
            let movie = try movie(revision, width: 50, height: 34, hasAlpha: true)
            var packets = try BinkTestPicture(movie: movie, seed: 3)
            var noise = CodecTestNoise(seed: 11)
            let decoder = try BinkVideoDecoder(movie: movie)
            var failures = 0
            for frame in 0 ..< 60 {
                var packet = try packets.packet(isFirst: frame == 0)
                if frame % 2 == 0 {
                    packet = packet.prefix(noise.number(below: packet.count))
                }
                for _ in 0 ..< 4 where !packet.isEmpty {
                    packet[noise.number(below: packet.count)] ^= UInt8(1 << noise.number(below: 8))
                }
                do {
                    _ = try decoder.decode(packet: packet)
                } catch is BinkMovieError {
                    failures += 1
                }
            }
            #expect(failures > 0)
        }
    }

    @Test func anOlderRevisionIsDeclined() throws {
        let movie = try movie("b")
        #expect(throws: BinkMovieError.unsupported("Bink revision b")) {
            try BinkVideoDecoder(movie: movie)
        }
    }
}
