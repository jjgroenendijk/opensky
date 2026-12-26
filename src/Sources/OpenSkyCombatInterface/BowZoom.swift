import Foundation

/// What the zoom reads on one frame.
nonisolated public struct BowZoomInput: Equatable, Sendable {
    public var blockHeld = false
    /// A shot is nocked, drawing, or drawn.
    public var aiming = false
    /// `Mod Bow Zoom` over a base of 0: the full weight of the zoom layer; 0 means no perk.
    public var amount: Float = 0
    /// The player has stamina left to spend.
    public var hasStamina = true
    /// A Slow Time effect runs.
    public var timeIsSlowed = false

    public init(
        blockHeld: Bool = false, aiming: Bool = false, amount: Float = 0,
        hasStamina: Bool = true, timeIsSlowed: Bool = false
    ) {
        self.blockHeld = blockHeld
        self.aiming = aiming
        self.amount = amount
        self.hasStamina = hasStamina
        self.timeIsSlowed = timeIsSlowed
    }
}

/// The bow zoom's rule and the weight of its graph layer
/// (docs/skyrim/camera/field-of-view.md#the-bow-zoom).
nonisolated public struct BowZoom: Equatable, Sendable {
    /// How fast the weight goes to its target, per second and per unit of ease.
    static let rate: Float = 40
    static let easeAngle: Float = 1.57
    static let minimumEase: Float = 0.1

    public private(set) var isZoomed = false
    /// The layer's weight, 0 to 1. At 1 the layer takes 50 degrees off the field of view.
    public private(set) var weight: Float = 0
    /// `bowZoomStop` holds the zoom off until the block key comes up.
    public private(set) var isStopped = false

    public init() {}

    public mutating func update(_ input: BowZoomInput, dt: Float) {
        if !input.blockHeld {
            isStopped = false
        }
        let amount = input.amount.isFinite ? input.amount : 0
        let keeps = isZoomed || !input.timeIsSlowed
        isZoomed = input.blockHeld && input.aiming && amount > 0 && input.hasStamina
            && keeps && !isStopped
        guard input.aiming else {
            weight = 0
            return
        }
        let ease = min(max(1 - cosf(Self.easeAngle * weight), Self.minimumEase), 1)
        let step = min(Self.rate * ease * max(dt, 0), 1)
        weight = min(max(weight + ((isZoomed ? amount : 0) - weight) * step, 0), 1)
    }

    /// The clip's `bowZoomStop`, after a crossbow bolt leaves.
    public mutating func stop() {
        isStopped = true
        isZoomed = false
    }
}
