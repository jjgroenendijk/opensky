// One plane of a Bink picture: its size in blocks, and its pixels.

nonisolated struct BinkPlaneSize: Equatable {
    /// The visible size.
    let width: Int
    let height: Int
    let blocksAcross: Int
    let blocksDown: Int
    /// The width the value lists count with. For some odd sizes it is smaller than the blocks.
    let countedWidth: Int
    /// The part that a plain fill of revision k covers.
    let filledWidth: Int
    let filledHeight: Int

    init(pictureWidth: Int, pictureHeight: Int, isHalf: Bool) {
        let divisor = isHalf ? 2 : 1
        width = (pictureWidth + divisor - 1) / divisor
        height = (pictureHeight + divisor - 1) / divisor
        blocksAcross = (width + 7) / 8
        blocksDown = (height + 7) / 8
        filledWidth = pictureWidth / divisor
        filledHeight = pictureHeight / divisor
        countedWidth = (max(filledWidth, 8) + 7) & ~7
    }
}

nonisolated struct BinkPlane {
    let size: BinkPlaneSize
    let stride: Int
    private(set) var pixels: [UInt8]

    /// A black plane, or for a colour plane one of zeros, as before the first picture. A
    /// block of 16 x 16 can pass the last column and row by one block.
    init(size: BinkPlaneSize) {
        self.size = size
        stride = (size.blocksAcross + 1) / 2 * 16
        pixels = Array(repeating: 0, count: stride * ((size.blocksDown + 1) / 2 * 16))
    }

    /// The visible rows without the space after them.
    var visiblePixels: [UInt8] {
        var output: [UInt8] = []
        output.reserveCapacity(size.width * size.height)
        for row in 0 ..< size.height {
            output += pixels[row * stride ..< row * stride + size.width]
        }
        return output
    }

    mutating func fill(with value: UInt8) {
        for row in 0 ..< size.filledHeight {
            for index in row * stride ..< row * stride + size.filledWidth {
                pixels[index] = value
            }
        }
    }

    /// `block` holds 8 x 8 pixels; each one becomes `scale` x `scale` pixels here.
    mutating func draw(_ block: [UInt8], column: Int, row: Int, scale: Int = 1) {
        for line in 0 ..< 8 * scale {
            let start = (row * 8 + line) * stride + column * 8
            for offset in 0 ..< 8 * scale {
                pixels[start + offset] = block[line / scale * 8 + offset / scale]
            }
        }
    }

    /// Adds without a limit: the low 8 bits stay, as the format asks.
    mutating func add(_ numbers: [Int32], column: Int, row: Int) {
        for line in 0 ..< 8 {
            let start = (row * 8 + line) * stride + column * 8
            for offset in 0 ..< 8 {
                pixels[start + offset] &+= UInt8(truncatingIfNeeded: numbers[line * 8 + offset])
            }
        }
    }

    /// Copies the block that starts `move` pixels away in `reference`.
    mutating func copy(
        from reference: BinkPlane, column: Int, row: Int, move: SIMD2<Int>
    ) throws {
        let fromX = column * 8 + move.x
        let fromY = row * 8 + move.y
        guard
            (0 ... 8 * (size.blocksAcross - 1)).contains(fromX),
            (0 ... 8 * (size.blocksDown - 1)).contains(fromY)
        else {
            throw BinkMovieError.malformed("motion to \(fromX), \(fromY) leaves the picture")
        }
        for line in 0 ..< 8 {
            let source = (fromY + line) * stride + fromX
            let target = (row * 8 + line) * stride + column * 8
            for offset in 0 ..< 8 {
                pixels[target + offset] = reference.pixels[source + offset]
            }
        }
    }
}
