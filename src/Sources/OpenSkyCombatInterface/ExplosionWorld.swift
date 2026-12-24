public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyPhysics
import simd

/// What set an explosion off, for the readout.
nonisolated public enum ExplosionCause: String, Equatable, Sendable {
    case projectile, spell, script, debug
}

/// One `EXPL` resolved against the load order.
nonisolated public struct ExplosionSpec: Equatable, Sendable {
    public let name: String
    public let damage: Float
    /// World units; a dual cast scales it.
    public var radius: Float
    public let force: Float
    public let imageSpaceRadius: Float
    public let sounds: [ReferenceKey]
    public let imageSpaceModifier: ReferenceKey?
    public let placement: ExplosionPlacement?
    public let model: String?
    /// `DATA` light, which burns out over the first half of the explosion's life.
    public var light: ReferenceKey?
    /// `DATA` impact data set, played on the surface under the blast.
    public var impactDataSet: ReferenceKey?
    /// Whether the blast knocks down the actors it reaches.
    public var knockdown = ExplosionKnockdown.never
    /// `DATA` flag `0x40`: the fixed swap modifier never plays.
    public var ignoresImageSpaceSwap = false
    /// `DATA` sound level: 0 loud, 1 normal, 2 silent, 3 very loud.
    public var soundLevel: UInt32?
    /// `DATA` flag `0x10`: the blast reaches an actor behind a wall.
    public var ignoresLineOfSight = false
    /// `DATA` vertical offset multiplier: on an actor, the blast sits this share of its
    /// height above the feet.
    public var verticalOffset: Float = 0
    /// `DATA` flag `0x80`: a chain explosion, which a spell's area search skips.
    public var isChain = false
    /// `DATA` flag `0x02`: the explosion has no rotation, whatever made it.
    public var usesWorldOrientation = false
    /// False for the explosion of a magic effect that is not hostile: it does no damage.
    public var isHostile = true
    /// The `EXPL` record, which `OnHit` names as the source without a weapon.
    public var form: FormID?
    /// `EITM`: cast at full strength on each actor the blast reaches.
    public var enchantment: ReferenceKey?

    public init(
        name: String,
        damage: Float = 0,
        radius: Float = 0,
        force: Float = 0,
        imageSpaceRadius: Float = 0,
        sounds: [ReferenceKey] = [],
        imageSpaceModifier: ReferenceKey? = nil,
        placement: ExplosionPlacement? = nil,
        model: String? = nil
    ) {
        self.name = name
        self.damage = damage
        self.radius = radius
        self.force = force
        self.imageSpaceRadius = imageSpaceRadius
        self.sounds = sounds
        self.imageSpaceModifier = imageSpaceModifier
        self.placement = placement
        self.model = model
    }
}

/// Who set an explosion off, and from where, for the damage rules.
nonisolated public struct ExplosionOrigin: Equatable, Sendable {
    /// Never takes the blast's damage.
    public var shooter: ReferenceKey?
    /// The shooter's skill for the weapon that fired it; nil when the source has no skill.
    public var skill: Float?
    /// The blast's direction, the impact normal; the line of sight starts along it.
    public var direction: SIMD3<Float>?
    /// The cell the placed object goes in.
    public var location: CellSceneLocation?
    /// The reference a projectile struck, which takes `fExplosionSourceRefMult` more push.
    public var struck: FormID?
    /// What turned the explosion, as placement angles; its placed object takes it.
    public var rotation: SIMD3<Float>
    /// The cause copied from the reference that made the blast; it is the attacker for the
    /// reactions, and the source of the sounds.
    public var cause: ReferenceKey?
    /// The weapon that fired the projectile, which `OnHit` names as the source.
    public var weapon: FormID?
    /// The explosion as a script holds it, so the script can set a cause on it.
    public var reference: ReferenceKey?

    public init(
        shooter: ReferenceKey? = nil,
        skill: Float? = nil,
        direction: SIMD3<Float>? = nil,
        location: CellSceneLocation? = nil,
        struck: FormID? = nil,
        rotation: SIMD3<Float> = .zero,
        cause: ReferenceKey? = nil
    ) {
        self.rotation = rotation
        self.cause = cause
        self.struck = struck
        self.shooter = shooter
        self.skill = skill
        self.direction = direction
        self.location = location
    }
}

extension ExplosionOrigin {
    /// An NPC is left out of its own blast. The player only takes no damage from one.
    public func spares(_ actor: ReferenceKey) -> Bool {
        actor == shooter && actor != .player
    }
}

/// The new reference an explosion places: its base, where, in which cell, turned how,
/// and whom it blames.
nonisolated public struct ExplosionObjectPlacement: Equatable, Sendable {
    public var base: ReferenceKey
    public var position: SIMD3<Float>
    public var location: CellSceneLocation?
    /// Euler angles in radians, as a placement stores them.
    public var rotation: SIMD3<Float>
    /// The actor to blame for what the object does; a key that is no actor blames nobody.
    public var cause: ReferenceKey?

    public init(
        base: ReferenceKey, position: SIMD3<Float>, location: CellSceneLocation? = nil,
        rotation: SIMD3<Float> = .zero, cause: ReferenceKey? = nil
    ) {
        self.base = base
        self.position = position
        self.location = location
        self.rotation = rotation
        self.cause = cause
    }

    /// The rotation that turns a placed object to face along `direction`: a heading
    /// clockwise from +Y, and a pitch that tips it up or down.
    public static func rotation(facing direction: SIMD3<Float>?) -> SIMD3<Float> {
        guard let direction, simd_length_squared(direction) > 0 else { return .zero }
        let unit = simd_normalize(direction)
        return SIMD3(-asin(max(-1, min(1, unit.z))), 0, atan2(unit.x, unit.y))
    }

    /// The unit direction `rotation(facing:)` turns toward.
    public static func direction(of rotation: SIMD3<Float>) -> SIMD3<Float> {
        SIMD3(
            sin(rotation.z) * cos(rotation.x), cos(rotation.z) * cos(rotation.x), -sin(rotation.x)
        )
    }
}

/// One explosion, kept for the readout and filled in as it runs.
nonisolated public struct ExplosionReport: Equatable, Sendable {
    public let name: String
    public let cause: ExplosionCause
    public let position: SIMD3<Float>
    /// Counts the explosions of the session, from 1.
    public var serial = 0
    /// Health taken off each actor in the radius, after falloff.
    public var damaged: [ReferenceKey: Float]
    public var soundsPlayed: Int
    /// The modifier strength at the viewer, or nil when none started.
    public var imageSpaceStrength: Float?
    public var hazardPlaced: Bool
    /// Whether the fixed swap modifier started.
    public var swapApplied = false
    /// Actors in the radius a wall kept the blast from.
    public var shielded: [ReferenceKey] = []
    /// Destruction damage dealt to each destructible object in the radius.
    public var objectsDamaged: [ReferenceKey: Float] = [:]
    /// Whether the placed object went into the world as a new reference.
    public var objectPlaced = false
    /// The actors the `EXPL` enchantment was cast on.
    public var enchanted: [ReferenceKey] = []

    public init(
        name: String,
        cause: ExplosionCause,
        position: SIMD3<Float>,
        damaged: [ReferenceKey: Float] = [:],
        soundsPlayed: Int = 0,
        imageSpaceStrength: Float? = nil,
        hazardPlaced: Bool = false
    ) {
        self.name = name
        self.cause = cause
        self.position = position
        self.damaged = damaged
        self.soundsPlayed = soundsPlayed
        self.imageSpaceStrength = imageSpaceStrength
        self.hazardPlaced = hazardPlaced
    }
}

/// The fixed modifier a close blast swaps in, and the power above which it does.
/// See docs/skyrim/combat/explosion-effects.md#the-swap-effect.
nonisolated public struct ExplosionImageSpaceSwap: Equatable, Sendable {
    /// `fExplosionImageSpaceSwapPower`.
    public var threshold: Float = 0.75
    /// The master file's swap modifier; nil plays none.
    public var modifier: ReferenceKey?
    /// The game looks the swap up by this FormID; no shipped master holds it.
    public static let modifierFormID = FormID(0x0000_0166)

    public init(threshold: Float = 0.75, modifier: ReferenceKey? = nil) {
        self.threshold = threshold
        self.modifier = modifier
    }

    /// Whether a blast with `power` at the viewer swaps the modifier in.
    public func applies(power: Float, ignored: Bool) -> Bool {
        !ignored && modifier != nil && power > threshold
    }
}

/// What an explosion leaves behind through its placed-object link.
nonisolated public enum ExplosionPlacement: Equatable, Sendable {
    case hazard(ReferenceKey)
    /// Any other base form, such as a `DEBR`, placed as a plain reference.
    case other(ReferenceKey, type: String)
}
