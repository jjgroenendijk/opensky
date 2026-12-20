// The clock that moves tree leaves and bones. See docs/skyrim/world/trees.md#bones.

/// Trees move only on frames that leave them a time budget, so on a long frame they stand
/// still and never make the time up: they can lag, but never run fast.
nonisolated public struct TreeClock: Equatable, Sendable {
    /// The budget is this frame length minus the frame time, plus what the trees cost.
    static let budgetFrame: Float = 0.035
    static let maximumBudget: Float = 0.0015

    public private(set) var seconds: Float = 0

    public init(seconds: Float = 0) {
        self.seconds = seconds
    }

    /// The trees' time budget for a frame of `frameTime` seconds, when they cost `treeCost`
    /// seconds last frame.
    static func budget(frameTime: Float, treeCost: Float) -> Float {
        min(max(budgetFrame - (frameTime - treeCost), 0), maximumBudget)
    }

    /// Moves the clock by `worldTime` when the frame of `frameTime` real seconds leaves a budget.
    /// OpenSky turns tree bones on the GPU, so the trees cost no CPU time.
    public mutating func advance(worldTime: Float, frameTime: Float, treeCost: Float = 0) {
        guard worldTime > 0, Self.budget(frameTime: frameTime, treeCost: treeCost) > 0 else {
            return
        }
        seconds += worldTime
    }
}
