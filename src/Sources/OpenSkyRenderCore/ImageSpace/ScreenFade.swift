// The fader `Game.FadeOutGame` drives: wait, then fade the frame to black or white, or
// back. The overlay is open from the start to the end of the fade, and a fade out does not
// hold; a fade with no duration never ends. Pure. See
// docs/skyrim/scripting/papyrus-session-natives.md.

import simd

nonisolated public struct ScreenFade: Equatable, Sendable {
    public private(set) var colour = SIMD3<Float>.zero
    /// How much of the frame the colour covers, from 0 to 1.
    public private(set) var cover: Float = 0
    private var from: Float = 0
    private var target: Float = 0
    private var delay: Float = 0
    private var duration: Float = 0
    /// Seconds since the first of the fades that ran into each other.
    private var elapsed: Float = 0
    /// Where `elapsed` stood when the wait ended.
    private var rampStart: Float = 0
    /// A fade with no duration never runs, so its overlay stays open at its start until a
    /// later fade ends.
    private var holdsOpen = false

    public init() {}

    /// A fade in starts covered, so its wait shows the colour, as the wiki example says. A
    /// fade started while one is part way goes on from the current cover, and its wait counts
    /// from the start of the earlier fade. It takes only the share of `duration` that is
    /// left to cover. At clear or covered it starts anew (docs/skyrim/ui/fade-overlay.md).
    public mutating func start(fadingOut: Bool, black: Bool, delay: Float, duration: Float) {
        colour = black ? .zero : SIMD3(repeating: 1)
        let isPartWay = isRunning && cover > 0 && cover < 1
        self.delay = Self.seconds(delay)
        self.duration = Self.seconds(duration)
        elapsed = isPartWay ? elapsed : 0
        rampStart = max(elapsed, self.delay)
        holdsOpen = self.duration == 0
        let start: Float = fadingOut ? 0 : 1
        from = isPartWay && !holdsOpen ? cover : start
        target = holdsOpen ? start : 1 - start
        self.duration *= abs(target - from)
        cover = from
        advance(0)
    }

    public mutating func advance(_ deltaTime: Float) {
        guard !holdsOpen else { return }
        elapsed += Self.seconds(deltaTime)
        if !isOpen {
            cover = 0
        } else if elapsed < delay {
            cover = 1 - target
        } else {
            cover = simd_mix(from, target, simd_clamp((elapsed - rampStart) / duration, 0, 1))
        }
    }

    /// Whether the fade still changes the cover.
    public var isRunning: Bool {
        !holdsOpen && elapsed < rampStart + duration
    }

    /// Whether the fade overlay is open: from the start, the wait included, to the end of the
    /// fade, or for good after a fade with no duration. Player input is dropped while it is open.
    public var isOpen: Bool {
        holdsOpen || isRunning
    }

    /// The colour in RGB and the cover in `w`, as `ImageSpaceParameters.fade` takes it.
    public var fade: SIMD4<Float> {
        SIMD4(colour, cover)
    }

    private static func seconds(_ value: Float) -> Float {
        value.isFinite ? max(0, value) : 0
    }
}
