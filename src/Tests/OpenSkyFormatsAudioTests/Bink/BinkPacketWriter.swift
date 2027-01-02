// Writes Bink 1 picture packets for tests, from block types and values the test chooses.
// Every value list uses prefix code 0, which is four plain bits.

import Foundation
@testable import OpenSkyFormatsAudio

/// Bits in the order Bink reads them: the lowest bit of each byte first.
struct BinkBitWriter {
    private(set) var bytes: [UInt8] = []
    private var used = 0

    mutating func put(_ value: Int, _ width: Int) {
        for bit in 0 ..< width {
            if used & 7 == 0 { bytes.append(0) }
            bytes[used >> 3] |= UInt8(value >> bit & 1) << (used & 7)
            used += 1
        }
    }

    /// The size, then the sign when the size is not 0.
    mutating func putSigned(_ value: Int, _ width: Int) {
        put(abs(value), width)
        if value != 0 { put(value < 0 ? 1 : 0, 1) }
    }

    mutating func alignToWord() {
        while used & 31 != 0 {
            put(0, 1)
        }
    }

    var data: Data {
        Data(bytes)
    }
}

/// One block: the values it takes from the lists, and the bits it has in the stream.
struct BinkTestBlock {
    var type: Int
    var values: [BinkBundleKind: [Int]] = [:]
    /// Each pair is a value and its width.
    var bits: [SIMD2<Int>] = []

    /// A block of one colour.
    static func fill(_ colour: Int) -> BinkTestBlock {
        BinkTestBlock(type: 6, values: [.colours: [colour]])
    }

    static let skip = BinkTestBlock(type: 0)
}

struct BinkPlaneWriter {
    let size: BinkPlaneSize
    let revision: BinkRevision

    /// `rows` holds the blocks of each block row. The second column of a 16 x 16 block has
    /// no entry.
    func write(_ rows: [[BinkTestBlock]], to writer: inout BinkBitWriter) {
        if revision == .letterK { writer.put(0, 1) }
        for kind in BinkBundleKind.allCases {
            let codes = kind == .colours ? 17 : kind == .intraDC || kind == .interDC ? 0 : 1
            for _ in 0 ..< codes {
                writer.put(0, 4)
            }
        }
        // A list with no value for a row sends the values of the next row that needs some.
        var sentRows: [BinkBundleKind: Int] = [:]
        for (index, row) in rows.enumerated() {
            for kind in BinkBundleKind.allCases where sentRows[kind, default: -1] < index {
                let source = rows.indices.dropFirst(index).first { !values(kind, rows[$0]).isEmpty }
                writeList(kind, source.map { values(kind, rows[$0]) } ?? [], to: &writer)
                sentRows[kind] = source ?? .max
            }
            for pair in row.flatMap(\.bits) {
                writer.put(pair.x, pair.y)
            }
        }
        writer.alignToWord()
    }

    private func values(_ kind: BinkBundleKind, _ row: [BinkTestBlock]) -> [Int] {
        kind == .blockTypes ? row.map(\.type) : row.flatMap { $0.values[kind] ?? [] }
    }

    private func countWidth(_ kind: BinkBundleKind) -> Int {
        let most = switch kind {
        case .blockTypes, .motionX, .motionY, .intraDC, .interDC: size.countedWidth / 8
        case .subBlockTypes: size.countedWidth / 16
        case .colours: size.blocksAcross * 64
        case .patterns: size.blocksAcross * 8
        case .runs: size.blocksAcross * 48
        }
        return Int.bitWidth - (most + 511).leadingZeroBitCount
    }

    private func writeList(
        _ kind: BinkBundleKind,
        _ values: [Int],
        to writer: inout BinkBitWriter
    ) {
        let isType = kind == .blockTypes || kind == .subBlockTypes
        let hidden = revision == .letterK && isType && !values.isEmpty ? 187 : 0
        writer.put(values.count ^ hidden, countWidth(kind))
        guard let first = values.first else { return }
        switch kind {
        case .intraDC, .interDC:
            if kind == .intraDC {
                writer.put(first, 11)
            } else {
                writer.putSigned(first, 10)
            }
            writeChanges(values, to: &writer)
        case .patterns:
            for value in values {
                writer.put(value, 8)
            }
        case .colours:
            writer.put(0, 1)
            for value in values {
                writer.put(value >> 4, 4)
                writer.put(value & 15, 4)
            }
        case .motionX, .motionY:
            writer.put(0, 1)
            for value in values {
                writer.putSigned(value, 4)
            }
        case .blockTypes, .subBlockTypes, .runs:
            writer.put(0, 1)
            for value in values {
                writer.put(value, 4)
            }
        }
    }

    /// The differences between neighbours, in groups of eight that are 12 bits wide.
    private func writeChanges(_ values: [Int], to writer: inout BinkBitWriter) {
        for start in stride(from: 1, to: values.count, by: 8) {
            writer.put(12, 4)
            for index in start ..< min(start + 8, values.count) {
                writer.putSigned(values[index] - values[index - 1], 12)
            }
        }
    }
}
