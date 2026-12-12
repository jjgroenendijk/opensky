public import OpenSkyFormatsESM

/// One shown beam projectile, such as a lightning bolt: its model sits at the caster's hand,
/// stretched along +Y to the hit point, and fades out (docs/engine/lightning-beams.md).
nonisolated public struct LightningBeam: Equatable, Sendable {
    /// A beam older than this is removed, whatever its alpha.
    public static let longestLife: Float = 5
    /// The `BeamEnd` node's Y in the vanilla beam models.
    public static let beamEndY: Float = 512
    /// The `AttachLight` node's Y in the vanilla beam models.
    public static let lightY: Float = 200

    public let model: String
    public let light: ReferenceKey?
    public let caster: ReferenceKey
    /// The caster's casting node, which the beam follows; nil keeps it at `origin`.
    public let node: String?
    public var origin: SIMD3<Float>
    public let direction: SIMD3<Float>
    /// From the hand to the hit point, or the `PROJ` range on a miss.
    public let length: Float
    /// Seconds at full alpha: twice the relaunch interval for a held spell, else 0.
    public let fullTime: Float
    /// The `PROJ` fade duration.
    public let fade: Float
    public var elapsed: Float = 0
    /// Given by the owner when shown, so the model's particles persist across frames.
    public var id = 0

    public init(
        model: String,
        light: ReferenceKey?,
        caster: ReferenceKey,
        node: String?,
        origin: SIMD3<Float>,
        direction: SIMD3<Float>,
        length: Float,
        fullTime: Float,
        fade: Float
    ) {
        self.model = model
        self.light = light
        self.caster = caster
        self.node = node
        self.origin = origin
        self.direction = direction
        self.length = length.isFinite ? max(length, 0) : 0
        self.fullTime = fullTime.isFinite ? max(fullTime, 0) : 0
        self.fade = fade.isFinite ? max(fade, 0) : 0
    }

    /// 1 until `fullTime`, then falling to 0 over the fade.
    public var alpha: Float {
        let fading = elapsed - fullTime
        guard fading > 0 else { return 1 }
        guard fade > 0 else { return 0 }
        return max(0, 1 - fading / fade)
    }

    public var isGone: Bool {
        alpha <= 0 || elapsed >= Self.longestLife
    }

    /// How much the model's +Y is scaled so its `BeamEnd` reaches the hit point.
    public var stretch: Float {
        length / Self.beamEndY
    }

    /// A held spell's beam stays at full alpha for two relaunch intervals.
    public static func heldFullTime(relaunch: Float) -> Float {
        2 * relaunch
    }

    /// The number of beams a held spell has launched after `held` seconds: one at once,
    /// then one each relaunch interval.
    public static func launches(held: Float, relaunch: Float) -> Int {
        guard held.isFinite, held >= 0 else { return 0 }
        guard relaunch.isFinite, relaunch > 0 else { return 1 }
        return Int((held / relaunch).rounded(.down)) + 1
    }
}
