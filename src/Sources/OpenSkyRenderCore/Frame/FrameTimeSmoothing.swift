// The game's simulation frame time: whole milliseconds, then the mean of the last few
// frames without the largest and the smallest. See docs/skyrim/ui/main-menu.md#the-frame-time.

public import OpenSkyGameData
public import QuartzCore

nonisolated public struct FrameTimeSmoothing: Equatable, Sendable {
    /// `bCompensateUnstableFrameTime:Display`.
    public var compensates: Bool
    /// `iUnstableFrameTimeHistorySize:Display`; a size outside `smoothingSizes` turns
    /// smoothing off.
    public var historySize: Int
    public static let smoothingSizes = 3 ... 254
    /// The time in every slot of a new history, in seconds.
    public static let startingTime: Float = 0.016
    /// The most of the largest time the mean leaves out, in seconds.
    public static let largestLeftOut: Float = 0.05

    private var history: [Float] = []

    public init(compensates: Bool = true, historySize: Int = 8) {
        self.compensates = compensates
        self.historySize = historySize
    }

    /// The time between two clock readings as whole milliseconds of a millisecond
    /// counter, so it can be 0 and the times still add up to the real time.
    public static func wholeMilliseconds(from start: CFTimeInterval, to end: CFTimeInterval)
        -> Float
    {
        let counted = (end * 1000).rounded(.down) - (start * 1000).rounded(.down)
        return Float(max(counted, 0)) / 1000
    }

    /// This frame's time: cut to whole milliseconds, at most `cap`, then smoothed.
    public mutating func frameTime(
        from start: CFTimeInterval, to end: CFTimeInterval, cap: Float
    ) -> Float {
        smooth(min(Self.wholeMilliseconds(from: start, to: end), cap))
    }

    /// The mean of the last `historySize` times without the largest and the smallest.
    /// A new history starts with every slot at `startingTime`.
    public mutating func smooth(_ time: Float) -> Float {
        guard compensates, Self.smoothingSizes.contains(historySize) else { return time }
        if history.count != historySize {
            history = Array(repeating: Self.startingTime, count: historySize)
        }
        history.removeFirst()
        history.append(time)
        let sum = history.reduce(0, +)
        let largest = history.max() ?? time
        let smallest = history.min() ?? time
        return (sum - min(largest, Self.largestLeftOut) - smallest) / Float(historySize - 2)
    }
}

nonisolated extension FrameTimeSmoothing {
    /// The two `Display` settings from the game's INI files; a missing value keeps its
    /// default.
    public init(ini: INISettings) {
        self.init()
        if
            let raw = ini.string(section: "Display", key: "bCompensateUnstableFrameTime")?.value,
            let value = Int(raw)
        {
            compensates = value != 0
        }
        if
            let raw = ini.string(section: "Display", key: "iUnstableFrameTimeHistorySize")?.value,
            let value = Int(raw)
        {
            historySize = value
        }
    }
}
