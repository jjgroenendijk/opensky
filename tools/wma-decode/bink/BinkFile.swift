// The Bink 1 container: header, audio tracks, and the packets of each frame.
// Layout: docs/skyrim/formats/bink.md.

import Foundation

struct BinkTrack {
    let sampleRate: Int
    let channelCount: Int
    let usesDCT: Bool
}

struct BinkFile {
    let revision: UInt8
    let width: Int
    let height: Int
    let rate: (numerator: Int, denominator: Int)
    let videoFlags: Int
    let tracks: [BinkTrack]
    private let bytes: [UInt8]
    private let frameRanges: [Range<Int>]

    var frameCount: Int { frameRanges.count }

    init(bytes: [UInt8]) throws {
        func number(_ offset: Int, _ size: Int = 4) throws -> Int {
            guard offset >= 0, offset + size <= bytes.count else {
                throw ToolError(description: "the Bink header ends early")
            }
            return (0 ..< size).reduce(0) { $0 | Int(bytes[offset + $1]) << (8 * $1) }
        }
        guard bytes.starts(with: Array("BIK".utf8)) else {
            throw ToolError(description: "not a Bink 1 file")
        }
        self.bytes = bytes
        revision = bytes[3]
        let count = try number(8)
        width = try number(20)
        height = try number(24)
        rate = try (number(28), number(32))
        videoFlags = try number(36)
        let trackCount = try number(40)
        guard (1 ... 1_000_000).contains(count), trackCount <= 256,
              (1 ... 32767).contains(width), (1 ... 32767).contains(height),
              rate.numerator > 0, rate.denominator > 0
        else { throw ToolError(description: "Bink header field out of range") }
        var offset = revision == UInt8(ascii: "k") ? 48 : 44
        tracks = try (0 ..< trackCount).map {
            let entry = offset + 4 * trackCount + 4 * $0
            let flags = try number(entry + 2, 2)
            return try BinkTrack(
                sampleRate: number(entry, 2), channelCount: flags & 0x2000 != 0 ? 2 : 1,
                usesDCT: flags & 0x1000 != 0
            )
        }
        offset += 12 * trackCount
        let end = try min(bytes.count, number(4) + 8)
        let starts = try (0 ..< count).map { try number(offset + 4 * $0) & ~1 }
        frameRanges = try starts.indices.map {
            let stop = $0 + 1 < count ? starts[$0 + 1] : end
            guard starts[$0] < stop, stop <= end else {
                throw ToolError(description: "frame \($0) lies outside the file")
            }
            return starts[$0] ..< stop
        }
    }

    /// The audio packet of each track, empty when it has none, and the video packet.
    func packets(ofFrame index: Int) throws -> (audio: [[UInt8]], video: [UInt8]) {
        var range = frameRanges[index]
        var audio: [[UInt8]] = []
        for _ in tracks {
            guard range.count >= 4 else { throw ToolError(description: "frame ends early") }
            let size = (0 ..< 4).reduce(0) { $0 | Int(bytes[range.lowerBound + $1]) << (8 * $1) }
            guard size <= range.count - 4 else { throw ToolError(description: "audio too large") }
            let start = range.lowerBound + 4
            audio.append(size >= 4 ? Array(bytes[start ..< start + size]) : [])
            range = start + size ..< range.upperBound
        }
        return (audio, Array(bytes[range]))
    }
}
