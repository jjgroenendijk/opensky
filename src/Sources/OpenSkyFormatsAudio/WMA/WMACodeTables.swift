// Builds the prefix codes of WMA version 2 from their text tables, once per process.

nonisolated struct WMACoefficientCode: Sendable {
    static let escapeSymbol = 0
    static let endSymbol = 1

    let code: WMAPrefixCode
    /// The zeros before the coefficient, by symbol.
    let runs: [Int]
    /// The size of the coefficient, by symbol.
    let levels: [Float]

    init(table: String, runCounts: [Int]) {
        code = WMACodeTables.parse(table)
        var runs = [0, 0]
        var levels: [Float] = [0, 0]
        for (index, count) in runCounts.enumerated() {
            runs.append(contentsOf: 0 ..< count)
            levels.append(contentsOf: repeatElement(Float(index + 1), count: count))
        }
        self.runs = runs
        self.levels = levels
    }
}

nonisolated enum WMACodeTables {
    static let exponentSteps = parse(WMAScaleCodes.exponentSteps)
    static let highBandGainSteps = parse(WMAScaleCodes.highBandGainSteps)

    private static let lowRate = [
        WMACoefficientCode(table: WMALowRateCodes.first, runCounts: WMALowRateCodes.firstRunCounts),
        WMACoefficientCode(table: WMALowRateCodes.side, runCounts: WMALowRateCodes.sideRunCounts)
    ]
    private static let middleRate = [
        WMACoefficientCode(
            table: WMAMiddleRateCodes.first, runCounts: WMAMiddleRateCodes.firstRunCounts
        ),
        WMACoefficientCode(
            table: WMAMiddleRateCodes.side, runCounts: WMAMiddleRateCodes.sideRunCounts
        )
    ]
    private static let highRate = [
        WMACoefficientCode(
            table: WMAHighRateCodes.first, runCounts: WMAHighRateCodes.firstRunCounts
        ),
        WMACoefficientCode(table: WMAHighRateCodes.side, runCounts: WMAHighRateCodes.sideRunCounts)
    ]

    /// The code for a normal channel, then the one for a side channel.
    static func coefficientCodes(sampleRate: Int, scaledBitsPerSample: Float)
        -> [WMACoefficientCode]
    {
        guard sampleRate >= 32000 else { return highRate }
        if scaledBitsPerSample < 0.72 { return lowRate }
        return scaledBitsPerSample < 1.16 ? middleRate : highRate
    }

    static func parse(_ text: String) -> WMAPrefixCode {
        var lengths: [Int] = []
        var symbols: [Int] = []
        var length = 0
        for word in text.split(whereSeparator: \.isWhitespace) {
            if word.hasSuffix(":") {
                length = Int(word.dropLast()) ?? 0
            } else if let symbol = Int(word) {
                lengths.append(length)
                symbols.append(symbol)
            }
        }
        return WMAPrefixCode(lengths: lengths, symbols: symbols)
    }
}
