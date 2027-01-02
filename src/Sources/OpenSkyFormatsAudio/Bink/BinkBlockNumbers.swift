// The 64 numbers of a Bink block that are not plain colours: transform coefficients with the
// integer inverse transform, or the residue of a motion block.
// See docs/skyrim/formats/bink-codec.md#4-coefficients-and-residue.

nonisolated struct BinkBlockNumbers {
    /// What one bit means for an entry of the work list.
    private enum Kind {
        /// Four groups of four, then `group`.
        case groups
        /// Three more groups, then `four`.
        case group
        case four, single
        case dead
    }

    private struct Entry {
        var position: Int
        var kind: Kind
    }

    /// No stream can add more entries than this on one side: a position joins only once.
    private static let listStart = 128
    private static let factorShift: Int32 = 11

    /// In raster order.
    private(set) var values = [Int32](repeating: 0, count: 64)
    private var list = [Entry](repeating: Entry(position: 0, kind: .dead), count: 320)
    private var head = 0
    private var tail = 0
    /// The scan positions of the numbers that are set, in the order they came.
    private var found: [Int] = []

    /// Coefficient 0 comes from a bundle; the others are in the stream.
    mutating func readTransform(
        _ reader: inout BinkBitReader, first: Int, quantisers: [[Int32]]
    ) throws {
        try reader.require(4, for: "coefficients")
        start([
            (4, .groups),
            (24, .groups),
            (44, .groups),
            (1, .single),
            (2, .single),
            (3, .single)
        ])
        for level in stride(from: reader.read(4) - 1, through: 0, by: -1) {
            _ = walk(&reader) { block, reader, position in
                let size = Int32(reader.read(level) + 1 << level)
                block.set(position, to: reader.readFlag() ? -size : size)
                return true
            }
        }
        let row = quantisers[reader.read(4)]
        values[0] = (Int32(truncatingIfNeeded: first) &* row[0]) >> Self.factorShift
        for position in found {
            let index = BinkTables.scanOrder[position]
            values[index] = (values[index] &* row[position]) >> Self.factorShift
        }
        inverseTransform()
    }

    /// Changes to the pixels of a motion block. The stream says how many there can be.
    mutating func readResidue(_ reader: inout BinkBitReader) {
        var changesLeft = reader.read(7)
        start([(4, .groups), (24, .groups), (44, .groups), (0, .four)])
        for level in stride(from: reader.read(3), through: 0, by: -1) {
            let mask = Int32(1) << Int32(level)
            for position in found where reader.readFlag() {
                let index = BinkTables.scanOrder[position]
                values[index] += values[index] < 0 ? -mask : mask
                changesLeft -= 1
                if changesLeft < 0 { return }
            }
            let goesOn = walk(&reader) { block, reader, position in
                block.set(position, to: reader.readFlag() ? -mask : mask)
                changesLeft -= 1
                return changesLeft >= 0
            }
            if !goesOn { return }
        }
    }

    private mutating func set(_ position: Int, to value: Int32) {
        values[BinkTables.scanOrder[position]] = value
        found.append(position)
    }

    private mutating func start(_ entries: [(Int, Kind)]) {
        for index in values.indices {
            values[index] = 0
        }
        found.removeAll(keepingCapacity: true)
        head = Self.listStart
        tail = head
        for (position, kind) in entries {
            append(position, kind)
        }
    }

    private mutating func append(_ position: Int, _ kind: Kind) {
        list[tail] = Entry(position: position, kind: kind)
        tail += 1
    }

    /// One pass over the work list. `store` reads the number at a scan position, and returns
    /// false to end the block. An entry that changes its kind is tested again at once.
    private mutating func walk(
        _ reader: inout BinkBitReader,
        store: (inout BinkBlockNumbers, inout BinkBitReader, Int) -> Bool
    ) -> Bool {
        var index = head
        while index < tail {
            let entry = list[index]
            guard entry.kind != .dead, reader.readFlag() else {
                index += 1
                continue
            }
            switch entry.kind {
            case .groups:
                list[index] = Entry(position: entry.position + 4, kind: .group)
                guard readFour(entry.position, &reader, store: store) else { return false }
            case .group:
                list[index].kind = .four
                for step in 1 ... 3 {
                    append(entry.position + 4 * step, .four)
                }
            case .four:
                list[index].kind = .dead
                index += 1
                guard readFour(entry.position, &reader, store: store) else { return false }
            case .single:
                list[index].kind = .dead
                index += 1
                guard store(&self, &reader, entry.position) else { return false }
            case .dead:
                index += 1
            }
        }
        return true
    }

    /// Four neighbours: one that waits for a later pass goes to the front of the list.
    private mutating func readFour(
        _ first: Int, _ reader: inout BinkBitReader,
        store: (inout BinkBlockNumbers, inout BinkBitReader, Int) -> Bool
    ) -> Bool {
        for position in first ..< first + 4 {
            if reader.readFlag() {
                head -= 1
                list[head] = Entry(position: position, kind: .single)
            } else if !store(&self, &reader, position) {
                return false
            }
        }
        return true
    }
}

// MARK: - Inverse transform

nonisolated extension BinkBlockNumbers {
    private mutating func inverseTransform() {
        for column in 0 ..< 8 {
            transform(from: column, step: 8)
        }
        for row in 0 ..< 8 {
            transform(from: 8 * row, step: 1)
        }
        for index in values.indices {
            values[index] = (values[index] &+ 127) >> 8
        }
    }

    /// One line of eight numbers, with factors scaled by 2048.
    @inline(__always)
    private mutating func transform(from start: Int, step: Int) {
        func scaled(_ factor: Int32, _ value: Int32) -> Int32 {
            (factor &* value) >> Self.factorShift
        }
        func input(_ index: Int) -> Int32 {
            values[start + index * step]
        }
        let sum04 = input(0) &+ input(4)
        let difference04 = input(0) &- input(4)
        let sum26 = input(2) &+ input(6)
        let turned26 = scaled(2896, input(2) &- input(6)) &- sum26
        let sum53 = input(5) &+ input(3)
        let difference53 = input(5) &- input(3)
        let sum17 = input(1) &+ input(7)
        let difference17 = input(1) &- input(7)

        let odd0 = sum53 &+ sum17
        let shared = scaled(3784, difference53 &+ difference17)
        let odd1 = scaled(-5352, difference53) &- odd0 &+ shared
        let odd2 = scaled(2896, sum17 &- sum53) &- odd1
        let odd3 = scaled(2217, difference17) &+ odd2 &- shared
        let even0 = sum04 &+ sum26
        let even1 = difference04 &+ turned26
        let even2 = difference04 &- turned26
        let even3 = sum04 &- sum26

        values[start] = even0 &+ odd0
        values[start + step] = even1 &+ odd1
        values[start + 2 * step] = even2 &+ odd2
        values[start + 3 * step] = even3 &- odd3
        values[start + 4 * step] = even3 &+ odd3
        values[start + 5 * step] = even2 &- odd2
        values[start + 6 * step] = even1 &- odd1
        values[start + 7 * step] = even0 &- odd0
    }
}
