public import OpenSkyFormatsESM
import simd

/// Everything a projectile needs to know about the record that launched it.
///
/// A flattened, validated view of one `Projectile` rather than the record
/// itself: the runtime holds one of these per live projectile and must never
/// re-derive a number mid-flight, and every field here has already had its
/// non-finite and negative cases resolved.
nonisolated public struct ProjectileProfile: Equatable, Sendable {
    /// The PROJ this came from, for the readout. Nil in a synthetic profile.
    public let projectile: FormID?
    /// Launch speed, world units per second.
    public let speed: Float
    /// PROJ `gravity`, a dimensionless multiplier over world gravity.
    public var gravityFactor: Float
    /// PROJ `range`, world units. Zero means the record bounds nothing and only
    /// the caller's own cap applies.
    public let range: Float
    /// PROJ `lifetime`, seconds. Zero means the record bounds nothing.
    public let lifetime: Float
    /// PROJ `collisionRadius`, world units. The radius the impact sweep uses;
    /// zero flies as a point and is a supported case, not a degraded one.
    public let collisionRadius: Float
    /// PROJ `explosion`, spelled in the item plugin. Nil on a projectile that does not explode.
    public var explosion: FormID?
    /// The spell's own choice of explosion, which wins over `explosion`.
    public var explosionRecord: ReferenceKey?
    /// The radius a spell's area sets, world units before `explosionScale`; nil keeps the
    /// record's.
    public var explosionRadius: Float?
    /// False for the explosion of a spell that is not hostile, which does no damage.
    public var isExplosionHostile = true
    /// With the alternate trigger: an actor this close detonates it. Zero is off.
    public var explosionProximity: Float = 0
    /// With the alternate trigger: seconds of flight that detonate it. Zero is off.
    public var explosionTimer: Float = 0
    /// PROJ DATA impact force, in Havok units: how hard a hit pushes a loose body.
    public var impactForce: Float = 0
    /// Travels at once along a line, which no body has the time to dodge.
    public var isHitscan = false
    /// A cone PROJ: a growing sphere that tests the ground below it on a timer.
    public var isCone = false
    /// PROJ cone spread, degrees: how fast a cone's sphere grows with the distance flown.
    public var coneSpread: Float = 0
    /// PROJ DATA type, which the kill cam paths test; nil in a synthetic profile.
    public var kind: Projectile.Kind?
    /// What the player sees of it (docs/skyrim/magic/spell-delivery.md#what-a-projectile-shows).
    public var visuals = ProjectileVisuals()
    /// What the explosion's radius is multiplied by: above 1 for a dual cast.
    public var explosionScale: Float = 1
    /// `DATA` flag 0x400 clear: an NPC's shot turns toward its combat aim point.
    public var correctsCombatAim = true
    /// What using the projectile does once it stands in the world.
    public var activation = ProjectileActivation()
    /// Its `COLL` layer has the trigger flag, as `L_SPELLTRIGGER` for runes: a cone or a
    /// spell projectile that touches it detonates it.
    public var isOnTriggerLayer = false
    /// The Havok layers that stop it, from its `COLL` record. Nil without such data: every
    /// solid shape does.
    public var solidLayers: Set<UInt8>?
    /// The PROJ `DEST` stages, when it declares any: an explosion can break it in flight.
    public var destruction: Destructible?
    /// The PROJ default weapon, which `OnHit` names as the source.
    public var defaultWeapon: FormID?

    public init(
        projectile: FormID? = nil,
        speed: Float,
        gravityFactor: Float,
        range: Float = 0,
        lifetime: Float = 0,
        collisionRadius: Float = 0
    ) {
        self.projectile = projectile
        self.speed = Self.clean(speed)
        self.gravityFactor = Self.clean(gravityFactor)
        self.range = Self.clean(range)
        self.lifetime = Self.clean(lifetime)
        self.collisionRadius = Self.clean(collisionRadius)
    }

    /// One decoded PROJ as a flight profile.
    public init(record: Projectile) {
        self.init(
            projectile: record.formID,
            speed: record.speed,
            gravityFactor: record.gravityFactor,
            range: record.range,
            lifetime: record.lifetime,
            collisionRadius: record.collisionRadius
        )
        impactForce = Self.clean(record.impactForce)
        isHitscan = record.flags.contains(.hitscan)
        isCone = record.kind == .cone
        coneSpread = Self.clean(record.coneSpread)
        kind = record.kind
        defaultWeapon = record.defaultWeapon
        correctsCombatAim = !record.flags.contains(.disableCombatAimCorrection)
        activation = ProjectileActivation(record: record)
        visuals = ProjectileVisuals(record: record)
        // A trap dart names `FireBallExp01` but leaves the explosion flag off.
        explosion = record.flags.contains(.explosion) ? record.explosion : nil
        destruction = record.details.destructible.flatMap {
            $0.makesReferenceDestructible ? $0 : nil
        }
        if record.flags.contains(.alternateTrigger) {
            explosionProximity = Self.clean(record.explosionProximity)
            explosionTimer = Self.clean(record.explosionTimer)
        }
    }

    /// A cone's radius after flying `travelled` units: the collision radius plus
    /// travelled × tan(cone spread). See docs/skyrim/magic/spell-delivery.md.
    public func coneRadius(travelled: Float) -> Float {
        let spread = min(max(coneSpread, 0) * .pi / 180, Self.widestConeSpread)
        let grown = max(travelled, 0) * tan(spread)
        return collisionRadius + (grown.isFinite ? grown : 0)
    }

    /// Just under 90 degrees, where the tangent would run off to infinity.
    static let widestConeSpread: Float = .pi / 2 - 0.01

    /// The gravity factor a shot flies, and an NPC aims, with: a lobber always uses 1.
    public var effectiveGravityFactor: Float {
        kind == .lobber ? 1 : gravityFactor
    }

    /// Whether this profile describes something the flight model can integrate.
    public var isFlyable: Bool {
        speed > 0
    }

    /// Non-finite and negative values become zero. A record that carries a NaN
    /// speed must produce a projectile that goes nowhere, never one whose
    /// position becomes NaN and poisons every query it touches.
    private static func clean(_ value: Float) -> Float {
        value.isFinite ? max(0, value) : 0
    }
}

/// The PROJ model, its light in flight, and its muzzle flash. Links are spelled in the
/// item plugin, as `ProjectileProfile.explosion` is.
nonisolated public struct ProjectileVisuals: Equatable, Sendable {
    /// MODL, drawn along the flight.
    public var model: String?
    public var light: FormID?
    /// The `DATA` sound, which plays along the flight.
    public var flightSound: FormID?
    /// NAM1, shown at the launch point; nil without the muzzle flash flag.
    public var muzzleFlashModel: String?
    public var muzzleFlashLight: FormID?
    /// Seconds the muzzle flash shows.
    public var muzzleFlashDuration: Float = 0
    /// The model's size: above 1 for a dual cast.
    public var scale: Float = 1
    /// A beam's fade-out seconds and the seconds between a held beam's launches.
    public var fadeDuration: Float = 0
    public var relaunchInterval: Float = 0

    public init() {}

    public init(record: Projectile) {
        model = Self.path(record.modelPath)
        light = record.light
        flightSound = record.sound
        fadeDuration = record.fadeDuration.isFinite ? max(record.fadeDuration, 0) : 0
        relaunchInterval = record.relaunchInterval.isFinite ? max(record.relaunchInterval, 0) : 0
        guard record.flags.contains(.muzzleFlash) else { return }
        muzzleFlashModel = Self.path(record.details.muzzleFlashModelPath)
        muzzleFlashLight = record.muzzleFlashLight
        let duration = record.muzzleFlashDuration
        muzzleFlashDuration = duration.isFinite ? max(duration, 0) : 0
    }

    /// Whether launching shows anything at the muzzle.
    public var hasMuzzleFlash: Bool {
        muzzleFlashDuration > 0 && muzzleFlashModel != nil
    }

    private static func path(_ path: String?) -> String? {
        guard let path, !path.isEmpty else { return nil }
        return path
    }
}

/// The `PROJ` flags Can Be Disabled and Can Be Picked Up, and the disable sound.
/// See docs/skyrim/combat/projectiles.md, "Pick-up, bounce, and stick in the game".
nonisolated public struct ProjectileActivation: Equatable, Sendable {
    public var canBePickedUp: Bool
    public var canBeDisabled: Bool
    public var disableSound: FormID?
    /// `FULL`: the name the prompt shows. Nil shows an empty name, never the ammunition's.
    public var name: LString?

    /// A shot without a record, such as a dev shot, can be picked up.
    public init(
        canBePickedUp: Bool = true,
        canBeDisabled: Bool = false,
        disableSound: FormID? = nil,
        name: LString? = nil
    ) {
        self.canBePickedUp = canBePickedUp
        self.canBeDisabled = canBeDisabled
        self.disableSound = disableSound
        self.name = name
    }

    public init(record: Projectile) {
        self.init(
            canBePickedUp: record.flags.contains(.canBePickedUp),
            canBeDisabled: record.flags.contains(.canBeDisabled),
            disableSound: record.disableSound,
            name: record.details.name
        )
    }
}
