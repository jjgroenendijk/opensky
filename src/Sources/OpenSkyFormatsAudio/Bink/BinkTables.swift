// The small number tables of the Bink 1 format, in the order the stream uses them.
// Meaning and origin: docs/skyrim/formats/bink-codec.md and bink-audio.md.

nonisolated enum BinkTables {
    /// The raster index of each scan position. The scan goes through cells of 2 x 2 numbers.
    static let scanOrder: [Int] = [
        0, 2, 4, 6, 20, 22, 16, 32, 34, 48, 50, 18, 36, 38, 52, 54
    ].flatMap { [$0, $0 + 1, $0 + 8, $0 + 9] }

    /// The bit lengths of the 16 leaves of each prefix code.
    static let codeLengths = rows("""
    4 4 4 4 4 4 4 4 4 4 4 4 4 4 4 4
    1 4 5 5 5 5 5 5 5 5 5 5 5 5 5 5
    2 2 4 4 5 5 5 5 5 5 5 5 5 5 5 5
    2 3 3 4 4 4 5 5 5 5 5 5 5 5 5 5
    3 3 3 3 4 4 4 4 5 5 5 5 5 5 5 5
    3 3 4 4 4 4 4 4 4 4 4 4 5 5 5 5
    2 4 4 4 4 4 4 4 4 4 5 5 5 5 5 5
    1 3 3 5 5 5 6 6 6 6 6 6 6 6 6 6
    1 2 5 5 6 6 6 6 6 6 6 6 6 6 6 6
    1 3 4 4 5 5 5 5 6 6 6 6 6 6 6 6
    2 2 3 4 4 5 5 5 5 5 6 6 6 6 6 6
    1 4 4 4 4 5 5 5 5 5 6 6 6 6 6 6
    2 2 2 5 5 5 6 6 6 6 6 6 6 6 6 6
    1 3 3 3 6 6 6 6 7 7 7 7 7 7 7 7
    1 3 3 3 5 6 7 7 7 7 7 7 7 7 7 7
    2 2 3 3 3 6 6 6 6 6 7 7 7 7 7 7
    """)

    /// The repeats that block type symbols 12 to 15 stand for.
    static let typeRepeats = [4, 8, 12, 32]

    /// The length of a group of sound coefficients, divided by 8.
    static let soundGroupLengths = [2, 3, 4, 5, 6, 8, 9, 10, 11, 12, 13, 14, 15, 16, 32, 64]

    /// One list of numbers per line of `text`.
    static func rows(_ text: String) -> [[Int]] {
        text.split(separator: "\n").map { $0.split(separator: " ").compactMap { Int($0) } }
    }
}
