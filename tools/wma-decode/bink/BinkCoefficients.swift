// The 64 numbers of a Bink block: transform coefficients, residue, and the integer
// inverse transform.

struct BinkCoefficients {
    /// Kind 0 to 3 of a work list entry; position 0 with kind 0 marks a dead entry.
    private struct Entry {
        var position: Int
        var kind: Int
    }

    private(set) var values = [Int32](repeating: 0, count: 64)
    private var list = [Entry](repeating: Entry(position: 0, kind: 0), count: 320)
    private var head = 0
    private var tail = 0
    private var found: [Int] = []

    private mutating func start(_ entries: [(Int, Int)]) {
        for index in 0 ..< 64 { values[index] = 0 }
        found.removeAll(keepingCapacity: true)
        head = 128
        tail = head
        for (position, kind) in entries {
            list[tail] = Entry(position: position, kind: kind)
            tail += 1
        }
    }

    /// One pass over the work list. `store` reads the number at a scan position and
    /// returns false to end the pass.
    private mutating func walk(
        _ reader: inout BinkBitReader,
        store: (inout BinkCoefficients, inout BinkBitReader, Int) -> Bool
    ) -> Bool {
        var index = head
        while index < tail {
            let entry = list[index]
            if entry.position == 0 && entry.kind == 0 || !reader.readFlag() {
                index += 1
                continue
            }
            let position = entry.position
            switch entry.kind {
            case 1:
                list[index].kind = 2
                for step in 1 ... 3 {
                    list[tail] = Entry(position: position + 4 * step, kind: 2)
                    tail += 1
                }
            case 3:
                list[index] = Entry(position: 0, kind: 0)
                index += 1
                guard store(&self, &reader, position) else { return false }
            default:
                list[index] = entry.kind == 0
                    ? Entry(position: position + 4, kind: 1) : Entry(position: 0, kind: 0)
                if entry.kind == 2 { index += 1 }
                for child in position ..< position + 4 {
                    if reader.readFlag() {
                        head -= 1
                        list[head] = Entry(position: child, kind: 3)
                    } else if !store(&self, &reader, child) {
                        return false
                    }
                }
            }
        }
        return true
    }

    mutating func readTransform(
        _ reader: inout BinkBitReader, first: Int, quantisers: [Int32]
    ) throws {
        guard reader.bitsLeft >= 4 else { throw ToolError(description: "coefficients") }
        start([(4, 0), (24, 0), (44, 0), (1, 3), (2, 3), (3, 3)])
        for level in stride(from: reader.read(4) - 1, through: 0, by: -1) {
            _ = walk(&reader) { block, reader, position in
                let size = Int32(reader.read(level) + 1 << level)
                block.values[BinkTables.scanOrder[position]] = reader.readFlag() ? -size : size
                block.found.append(position)
                return true
            }
        }
        let row = reader.read(4) * 64
        values[0] = (Int32(first) &* quantisers[row]) >> 11
        for position in found {
            let index = BinkTables.scanOrder[position]
            values[index] = (values[index] &* quantisers[row + position]) >> 11
        }
        inverseTransform()
    }

    mutating func readResidue(_ reader: inout BinkBitReader) {
        var limit = reader.read(7)
        start([(4, 0), (24, 0), (44, 0), (0, 2)])
        for level in stride(from: reader.read(3), through: 0, by: -1) {
            let mask = Int32(1) << Int32(level)
            for index in found where reader.readFlag() {
                values[index] += values[index] < 0 ? -mask : mask
                limit -= 1
                if limit < 0 { return }
            }
            let goesOn = walk(&reader) { block, reader, position in
                let index = BinkTables.scanOrder[position]
                block.values[index] = reader.readFlag() ? -mask : mask
                block.found.append(index)
                limit -= 1
                return limit >= 0
            }
            if !goesOn { return }
        }
    }

    private mutating func inverseTransform() {
        for column in 0 ..< 8 { transform(from: column, step: 8) }
        for row in 0 ..< 8 {
            transform(from: 8 * row, step: 1)
            for index in 8 * row ..< 8 * row + 8 { values[index] = (values[index] &+ 127) >> 8 }
        }
    }

    @inline(__always)
    private mutating func transform(from start: Int, step: Int) {
        func scaled(_ factor: Int32, _ value: Int32) -> Int32 { (factor &* value) >> 11 }
        let x0 = values[start], x1 = values[start + step]
        let x2 = values[start + 2 * step], x3 = values[start + 3 * step]
        let x4 = values[start + 4 * step], x5 = values[start + 5 * step]
        let x6 = values[start + 6 * step], x7 = values[start + 7 * step]
        let a0 = x0 &+ x4, a1 = x0 &- x4, a2 = x2 &+ x6, a3 = scaled(2896, x2 &- x6)
        let a4 = x5 &+ x3, a5 = x5 &- x3, a6 = x1 &+ x7, a7 = x1 &- x7
        let b0 = a4 &+ a6
        let b1 = scaled(3784, a5 &+ a7)
        let b2 = scaled(-5352, a5) &- b0 &+ b1
        let b3 = scaled(2896, a6 &- a4) &- b2
        let b4 = scaled(2217, a7) &+ b3 &- b1
        let even = a0 &+ a2, odd = a0 &- a2, sum = a1 &+ a3 &- a2, rest = a1 &- a3 &+ a2
        values[start] = even &+ b0
        values[start + step] = sum &+ b2
        values[start + 2 * step] = rest &+ b3
        values[start + 3 * step] = odd &- b4
        values[start + 4 * step] = odd &+ b4
        values[start + 5 * step] = rest &- b3
        values[start + 6 * step] = sum &- b2
        values[start + 7 * step] = even &- b0
    }
}
