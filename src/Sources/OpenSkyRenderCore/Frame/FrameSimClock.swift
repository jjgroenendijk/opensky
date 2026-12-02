// Wall-clock frame delta with a pause gate. Menu mode freezes the simulation advance
// without a time jump on resume. See docs/engine/menu-mode.md.

public import QuartzCore

/// Per-frame delta-time source. `advance` returns the seconds elapsed since the
/// previous tick, clamped to `maxDelta` so a long stall never dumps a huge step
/// into the simulation. While paused it returns zero yet still moves its
/// reference mark to the current time, so resuming after any pause length yields
/// a single frame of delta, never the whole paused span. Value type: each timed
/// subsystem owns its own clock.
nonisolated public struct FrameSimClock: Sendable {
    /// Hard cap on a single delta, in seconds. A breakpoint, the first frame
    /// after resume, or an app-nap wake must not advance the sim by the whole
    /// elapsed gap.
    public var maxDelta: Float

    /// The game's longest simulation frame: a slower frame counts as 1/6 s
    /// (docs/engine/main-menu.md#title-timing).
    public static let simulationFrameCap: Float = 1.0 / 6

    private var lastTick: CFTimeInterval?

    public init(maxDelta: Float = 0.1) {
        self.maxDelta = maxDelta
    }

    /// Records `now` as the newest tick and returns the delta to feed the sim.
    /// The first tick (no prior mark) and any paused tick return zero, but both
    /// still advance the mark so the next unpaused tick measures one frame.
    public mutating func advance(to now: CFTimeInterval, paused: Bool) -> Float {
        defer { lastTick = now }
        guard let lastTick, !paused else { return 0 }
        return Float(min(now - lastTick, TimeInterval(maxDelta)))
    }

    /// Forgets the reference mark so the next `advance` returns zero. Used when a
    /// scene swap or camera reseed should not carry a stale delta forward.
    mutating func reset() {
        lastTick = nil
    }
}
