// Decodes the video packets of a Bink 1 file (revisions f to i) to 4:2:0 pictures.

struct BinkPlane {
    let blocksAcross: Int
    let blocksDown: Int
    let stride: Int
    var pixels: [UInt8]

    init(width: Int, height: Int) {
        blocksAcross = (width + 7) / 8
        blocksDown = (height + 7) / 8
        // A 16 x 16 block can pass the last column or row by one block.
        stride = (blocksAcross + 1) / 2 * 16
        pixels = Array(repeating: 0, count: stride * ((blocksDown + 1) / 2 * 16))
    }
}

final class BinkVideoDecoder {
    private static let alphaFlag = 0x0010_0000

    private let width: Int
    private let height: Int
    private let revision: UInt8
    private let hasAlpha: Bool
    /// Y, U, V, and alpha of the last picture.
    private var previous: [BinkPlane]
    private var block = BinkCoefficients()
    private var small = [UInt8](repeating: 0, count: 64)

    init(file: BinkFile) throws {
        guard (UInt8(ascii: "f") ... UInt8(ascii: "i")).contains(file.revision) else {
            throw ToolError(description: "Bink revision \(file.revision)")
        }
        width = file.width
        height = file.height
        revision = file.revision
        hasAlpha = file.videoFlags & Self.alphaFlag != 0
        let full = BinkPlane(width: width, height: height)
        let half = BinkPlane(width: (width + 1) / 2, height: (height + 1) / 2)
        previous = [full, half, half] + (hasAlpha ? [full] : [])
    }

    func decode(_ packet: [UInt8]) throws -> BinkPicture {
        var reader = BinkBitReader(bytes: packet)
        var planes = previous
        if hasAlpha {
            if revision == UInt8(ascii: "i") { reader.skip(32) }
            try decodePlane(3, &planes[3], &reader)
        }
        if revision == UInt8(ascii: "i") { reader.skip(32) }
        for index in revision >= UInt8(ascii: "h") ? [0, 2, 1] : [0, 1, 2] {
            try decodePlane(index, &planes[index], &reader)
            if reader.bitsLeft <= 0 { break }
        }
        previous = planes
        return BinkPicture(planes: planes.enumerated().map { index, plane in
            crop(plane, isHalf: index == 1 || index == 2)
        })
    }

    private func crop(_ plane: BinkPlane, isHalf: Bool) -> [UInt8] {
        let columns = isHalf ? (width + 1) / 2 : width
        var output: [UInt8] = []
        for row in 0 ..< (isHalf ? (height + 1) / 2 : height) {
            output += plane.pixels[row * plane.stride ..< row * plane.stride + columns]
        }
        return output
    }

    private func decodePlane(
        _ index: Int, _ plane: inout BinkPlane, _ reader: inout BinkBitReader
    ) throws {
        let isHalf = index == 1 || index == 2
        let aligned = (max(isHalf ? width / 2 : width, 8) + 7) & ~7
        var bundles = try BinkBundleKind.allCases.map {
            try BinkBundle(
                kind: $0, blocksAcross: plane.blocksAcross, alignedWidth: aligned,
                hasSignedColours: revision < UInt8(ascii: "i"), reader: &reader
            )
        }
        for row in 0 ..< plane.blocksDown {
            for kind in bundles.indices { try bundles[kind].refill(&reader) }
            var column = 0
            while column < plane.blocksAcross {
                let type = try bundles[BinkBundleKind.blockTypes.rawValue].take()
                let target = row * 8 * plane.stride + column * 8
                if type == 1 {
                    if (row | column) & 1 == 0 {
                        try decodeScaled(at: target, &plane, &bundles, &reader)
                    }
                    column += 2
                    continue
                }
                switch type {
                case 0:
                    break // the picture starts as a copy of the last one
                case 2, 4, 7:
                    try copyMotion(
                        (column, row), reference: previous[index], &plane, &bundles
                    )
                    if type != 2 { try addDifference(type, at: target, &plane, &bundles, &reader) }
                default:
                    try decodeSmall(type, &bundles, &reader)
                    for line in 0 ..< 8 {
                        for x in 0 ..< 8 {
                            plane.pixels[target + line * plane.stride + x] = small[line * 8 + x]
                        }
                    }
                }
                column += 1
            }
        }
        reader.align32()
    }

    private func copyMotion(
        _ place: (column: Int, row: Int), reference: BinkPlane, _ plane: inout BinkPlane,
        _ bundles: inout [BinkBundle]
    ) throws {
        let x = try place.column * 8 + bundles[BinkBundleKind.motionX.rawValue].take()
        let y = try place.row * 8 + bundles[BinkBundleKind.motionY.rawValue].take()
        guard (0 ... 8 * (plane.blocksAcross - 1)).contains(x),
              (0 ... 8 * (plane.blocksDown - 1)).contains(y)
        else { throw ToolError(description: "motion leaves the picture") }
        let target = place.row * 8 * plane.stride + place.column * 8
        for line in 0 ..< 8 {
            let from = (y + line) * plane.stride + x
            let to = target + line * plane.stride
            for offset in 0 ..< 8 { plane.pixels[to + offset] = reference.pixels[from + offset] }
        }
    }

    private func addDifference(
        _ type: Int, at target: Int, _ plane: inout BinkPlane, _ bundles: inout [BinkBundle],
        _ reader: inout BinkBitReader
    ) throws {
        if type == 4 {
            block.readResidue(&reader)
        } else {
            try block.readTransform(
                &reader, first: bundles[BinkBundleKind.interDC.rawValue].take(),
                quantisers: BinkTables.interQuantisers
            )
        }
        for line in 0 ..< 8 {
            for x in 0 ..< 8 {
                let index = target + line * plane.stride + x
                plane.pixels[index] &+= UInt8(truncatingIfNeeded: block.values[line * 8 + x])
            }
        }
    }

    private func decodeScaled(
        at target: Int, _ plane: inout BinkPlane, _ bundles: inout [BinkBundle],
        _ reader: inout BinkBitReader
    ) throws {
        let type = try bundles[BinkBundleKind.subBlockTypes.rawValue].take()
        try decodeSmall(type, &bundles, &reader)
        for line in 0 ..< 16 {
            for x in 0 ..< 16 {
                plane.pixels[target + line * plane.stride + x] = small[line / 2 * 8 + x / 2]
            }
        }
    }

    /// Decodes an 8 x 8 block that needs no earlier picture into `small`.
    private func decodeSmall(
        _ type: Int, _ bundles: inout [BinkBundle], _ reader: inout BinkBitReader
    ) throws {
        let colours = BinkBundleKind.colours.rawValue
        switch type {
        case 3:
            try decodeRuns(&bundles, &reader)
        case 5:
            try block.readTransform(
                &reader, first: bundles[BinkBundleKind.intraDC.rawValue].take(),
                quantisers: BinkTables.intraQuantisers
            )
            for index in 0 ..< 64 { small[index] = UInt8(truncatingIfNeeded: block.values[index]) }
        case 6:
            let colour = try UInt8(truncatingIfNeeded: bundles[colours].take())
            for index in 0 ..< 64 { small[index] = colour }
        case 8:
            let first = try UInt8(truncatingIfNeeded: bundles[colours].take())
            let second = try UInt8(truncatingIfNeeded: bundles[colours].take())
            for line in 0 ..< 8 {
                let pattern = try bundles[BinkBundleKind.patterns.rawValue].take()
                for x in 0 ..< 8 { small[line * 8 + x] = pattern >> x & 1 == 0 ? first : second }
            }
        case 9:
            for index in 0 ..< 64 {
                small[index] = try UInt8(truncatingIfNeeded: bundles[colours].take())
            }
        default:
            throw ToolError(description: "block type \(type)")
        }
    }

    private func decodeRuns(_ bundles: inout [BinkBundle], _ reader: inout BinkBitReader) throws {
        let colours = BinkBundleKind.colours.rawValue
        let pattern = reader.read(4) * 64
        var filled = 0
        repeat {
            let run = try bundles[BinkBundleKind.runs.rawValue].take() + 1
            guard filled + run <= 64 else { throw ToolError(description: "run is too long") }
            let isSingle = reader.readFlag()
            var colour: UInt8 = 0
            for step in 0 ..< run {
                if step == 0 || !isSingle {
                    colour = try UInt8(truncatingIfNeeded: bundles[colours].take())
                }
                small[BinkTables.runPatterns[pattern + filled + step]] = colour
            }
            filled += run
        } while filled < 63
        if filled == 63 {
            small[BinkTables.runPatterns[pattern + 63]] =
                try UInt8(truncatingIfNeeded: bundles[colours].take())
        }
    }
}
