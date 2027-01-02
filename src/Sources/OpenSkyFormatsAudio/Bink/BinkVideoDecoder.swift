// Bink 1 picture decoder: video packets in, 4:2:0 pictures out.
// See docs/skyrim/formats/bink-codec.md.

public import Foundation
public import OpenSkyFormatsCore

/// The letters of Bink 1 this decoder knows. An earlier one codes its blocks in another way.
nonisolated enum BinkRevision: UInt8, Comparable {
    case letterF = 0x66, letterG, letterH, letterI
    case letterK = 0x6B

    static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    var hasSignedColours: Bool {
        self < .letterI
    }

    /// 32 unused bits come before the alpha plane and before the first colour plane.
    var hasPlaneHeaders: Bool {
        self >= .letterI
    }

    var sendsRedFirst: Bool {
        self >= .letterH
    }
}

nonisolated public final class BinkVideoDecoder {
    private static let alphaFlag: UInt32 = 0x0010_0000
    private static let planeHeaderBits = 32

    private let width: Int
    private let height: Int
    private let revision: BinkRevision
    /// Y, Cb, Cr, and the alpha plane when the movie has one, of the last good picture.
    private var planes: [BinkPlane]

    public init(movie: BinkMovie) throws {
        guard let revision = BinkRevision(rawValue: movie.revision) else {
            let letter = Character(Unicode.Scalar(movie.revision))
            throw BinkMovieError.unsupported("Bink revision \(letter)")
        }
        self.revision = revision
        width = movie.width
        height = movie.height
        let hasAlpha = movie.videoFlags & Self.alphaFlag != 0
        planes = ([false, true, true] + (hasAlpha ? [false] : [])).map { isHalf in
            BinkPlane(size: BinkPlaneSize(
                pictureWidth: movie.width, pictureHeight: movie.height, isHalf: isHalf
            ))
        }
    }

    /// The picture of one video packet. A frame builds on the one before it, so every frame
    /// decodes, in order, even when it is not shown. An error keeps the last good picture.
    public func decode(packet: Data) throws -> MoviePicture {
        var reader = BinkBitReader(bytes: [UInt8](packet))
        var decoded = planes
        if planes.count > 3 {
            skipPlaneHeader(&reader)
            try decodePlane(3, of: &decoded, &reader)
        }
        skipPlaneHeader(&reader)
        for index in revision.sendsRedFirst ? [0, 2, 1] : [0, 1, 2] {
            try decodePlane(index, of: &decoded, &reader)
            // A grey picture can end after its first plane.
            if reader.bitsLeft <= 0 { break }
        }
        planes = decoded
        return MoviePicture(
            width: width, height: height, luma: Data(decoded[0].visiblePixels),
            chromaBlue: Data(decoded[1].visiblePixels),
            chromaRed: Data(decoded[2].visiblePixels), isFullRange: revision == .letterK
        )
    }

    private func skipPlaneHeader(_ reader: inout BinkBitReader) {
        if revision.hasPlaneHeaders {
            reader.skip(Self.planeHeaderBits)
        }
    }

    private func decodePlane(
        _ index: Int, of decoded: inout [BinkPlane], _ reader: inout BinkBitReader
    ) throws {
        var decoder = BinkPlaneDecoder(reference: planes[index], revision: revision)
        decoded[index] = try decoder.decode(&reader)
    }
}
