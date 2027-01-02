// Exponent band widths of WMA version 2. Source: docs/skyrim/formats/wma.md.

nonisolated enum WMABandTables {
    /// Band widths for blocks of 128, 256, and 512, or nil below 22050 Hz.
    static func fixedWidths(sampleRate: Int) -> [[Int]]? {
        switch sampleRate {
        case 44100...:
            [
                [4, 4, 4, 4, 4, 8, 8, 8, 12, 16, 20, 36],
                [4, 8, 4, 8, 8, 4, 8, 8, 12, 12, 12, 24, 28, 40, 76],
                [4, 8, 8, 4, 12, 12, 8, 8, 24, 16, 20, 24, 32, 40, 60, 80, 152]
            ]
        case 32000...:
            [
                [4, 4, 8, 4, 4, 12, 16, 24, 20, 28, 4],
                [4, 8, 4, 4, 8, 8, 16, 20, 12, 20, 20, 28, 40, 56, 8],
                [8, 4, 8, 8, 12, 16, 20, 24, 40, 32, 32, 44, 56, 80, 112, 16]
            ]
        case 22050...:
            [
                [4, 8, 4, 8, 8, 12, 20, 24, 24, 16],
                [4, 8, 8, 4, 12, 12, 16, 24, 16, 20, 24, 32, 40, 36],
                [4, 4, 4, 8, 4, 4, 8, 8, 8, 8, 8, 12, 12, 16, 16, 24, 24, 32, 44, 48, 60, 84, 72]
            ]
        default:
            nil
        }
    }
}
