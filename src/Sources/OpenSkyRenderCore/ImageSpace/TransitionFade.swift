// The engine's own black fade overlay, for sleep, the skills menu, the world map, and fast
// travel. A fade holds, then changes linearly from the current cover; a fade out stays open
// at black, and a fade in closes the overlay at its end. Pure. See docs/skyrim/ui/fade-overlay.md.

import simd

nonisolated public struct TransitionFade: Equatable, Sendable {
    /// How much of the frame the black covers, from 0 to 1.
    public private(set) var cover: Float = 0
    public private(set) var isOpen = false
    private var from: Float = 0
    private var target: Float = 0
    private var hold: Float = 0
    private var length: Float = 0
    private var elapsed: Float = 0

    public init() {}

    /// Opens the overlay and turns it black after `hold` seconds, over `length` seconds.
    public mutating func fadeOut(hold: Float = 0, length: Float) {
        begin(target: 1, hold: hold, length: length)
    }

    /// Clears the overlay after `hold` seconds, over `length` seconds, then closes it. A
    /// closed overlay stays closed.
    public mutating func fadeIn(hold: Float = 0, length: Float) {
        guard isOpen else { return }
        begin(target: 0, hold: hold, length: length)
    }

    /// Opens the overlay fully black at once.
    public mutating func cutToBlack() {
        isOpen = true
        cover = 1
        from = 1
        target = 1
        hold = 0
        length = 0
        elapsed = 0
    }

    public mutating func close() {
        self = TransitionFade()
    }

    public mutating func advance(_ deltaTime: Float) {
        guard isOpen else { return }
        elapsed += Self.seconds(deltaTime)
        let share: Float = if elapsed < hold {
            0
        } else if length > 0 {
            simd_clamp((elapsed - hold) / length, 0, 1)
        } else {
            1
        }
        cover = simd_mix(from, target, share)
        if target == 0, share >= 1 {
            close()
        }
    }

    /// The overlay is open and fully black, so a move under it cannot be seen.
    public var isBlack: Bool {
        isOpen && cover >= 1
    }

    /// Black in RGB and the cover in `w`, as `ImageSpaceParameters.fade` takes it.
    public var fade: SIMD4<Float> {
        SIMD4(0, 0, 0, cover)
    }

    /// A fade that starts while the overlay is part way counts its hold from the start of
    /// the earlier fade.
    private mutating func begin(target: Float, hold: Float, length: Float) {
        let isPartWay = cover > 0 && cover < 1
        let counted = isPartWay ? elapsed : 0
        isOpen = true
        from = cover
        self.target = target
        self.hold = max(0, Self.seconds(hold) - counted)
        self.length = Self.seconds(length)
        elapsed = 0
        advance(0)
    }

    private static func seconds(_ value: Float) -> Float {
        value.isFinite ? max(0, value) : 0
    }
}

/// The game's fade times, in seconds (docs/skyrim/ui/fade-overlay.md#the-cases).
nonisolated public enum FadeOverlayTimes {
    public static let sleep: Float = 0.7
    public static let skillsMenuOpen: Float = 1.0
    public static let skillsMenuOpenLoaded: Float = 0.5
    public static let skillsMenuClose: Float = 0.5
    public static let mapOpenHold: Float = 0.225
    public static let mapOpen: Float = 0.525
    public static let mapCloseOut: Float = 0.375
    public static let mapCloseIn: Float = 0.5625
    public static let fastTravel: Float = 0.5
}
