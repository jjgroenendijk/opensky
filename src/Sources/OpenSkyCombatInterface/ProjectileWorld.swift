import OpenSkyBehavior
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyMagicInterface
import OpenSkyPhysics
import simd

/// Who is shooting, and from where.
nonisolated public struct ProjectileShooter: Equatable, Sendable {
    /// The shooter's reference, so a shot can never hit its own owner.
    public let key: ReferenceKey
    /// Where the shot starts, world space.
    public private(set) var origin: SIMD3<Float>
    /// Where the crosshair ray of the player starts: the camera.
    public let viewOrigin: SIMD3<Float>
    /// The camera's forward direction, before the tilt-up angle is applied.
    public let aim: SIMD3<Float>
    /// Which perspective is active, which picks the tilt GMST.
    public let isFirstPerson: Bool
    /// The cell the shooter is standing in, which is the cell a stuck arrow is
    /// spawned into. Nil outside a streamed world, and then nothing sticks.
    public let location: CellSceneLocation?

    public init(
        key: ReferenceKey,
        origin: SIMD3<Float>,
        aim: SIMD3<Float>,
        isFirstPerson: Bool,
        location: CellSceneLocation?
    ) {
        self.key = key
        self.origin = origin
        viewOrigin = origin
        self.aim = aim
        self.isFirstPerson = isFirstPerson
        self.location = location
    }

    /// The same shooter with its shot leaving from `point`, such as a hand.
    public func launching(from point: SIMD3<Float>) -> Self {
        var shooter = self
        shooter.origin = point
        return shooter
    }

    /// A placed reference fires along its heading (rotation about Z, radians), level.
    /// Dart ports are turned 90 degrees about X, so their full facing points at the
    /// ceiling or the floor; docs/skyrim/physics/traps.md "Firing a weapon".
    public static func headingAim(zRotation: Float) -> SIMD3<Float> {
        SIMD3(sinf(zRotation), cosf(zRotation), 0)
    }
}

/// One projectile in flight: an arrow or a cast spell.
nonisolated public struct LiveProjectile: Equatable, Sendable {
    /// Monotonic id, so the trace can name a projectile that no longer exists.
    public let id: Int
    public let shooter: ReferenceKey
    public let profile: ProjectileProfile
    /// What it carries and what it does when it lands. Fixed at launch, for the
    /// reason a bow's damage is: re-deriving it at impact would let a weapon
    /// swap or a re-ready mid-flight change what is already in the air.
    public var payload: ProjectilePayload
    public let launchPosition: SIMD3<Float>
    public let launchDirection: SIMD3<Float>
    /// The cell it was fired in, which is where a stick lands.
    public let location: CellSceneLocation?
    public var state: ProjectileFlightState
    /// Seconds a cone has counted toward its next look at the ground below it.
    public var coneClock: Float = 0
    /// The actors a cone has already handled; each is hit at most once.
    public var coneHandled: Set<ReferenceKey> = []
    /// How far along its middle line a cone has looked for an object to damage. Nil once
    /// it found the first one.
    public var coneFront: Float? = 0
    /// A crossbow bolt, which sticks less deep than an arrow.
    public var isBolt = false
    /// A cone sends its hit event only for the first actor it meets.
    public var hasSentHitEvent = false
    /// The player shot it in first person, so its weapon plays the `XNAM` fire sound.
    public var firedInFirstPerson = false
    /// A missile or an arrow does not move in its first update.
    public var hasStarted = false
    /// The fuse of an alternate-trigger shot that waits for an actor to come near.
    public var fuse = MineFuse()
    /// A `PGRE` rune a cell placed: it does not move, never expires, and has no shooter.
    public var isPlaced = false
    /// The faction that owns a placed rune; its members never set it off.
    public var ownerFaction: ReferenceKey?
    /// A beam's length, from one ray along the whole range at launch; nil for other kinds.
    public var beamLength: Float?
    /// The destruction damage it has taken, for a profile with `DEST` stages.
    public var destruction = DestructionProgress()

    /// Whether this update is the first of a missile or an arrow.
    public var waitsForItsStart: Bool {
        !hasStarted && (profile.kind == .missile || profile.kind == .arrow)
    }

    /// The trail of a fast arrow shows only once it has flown some way
    /// (docs/skyrim/combat/projectiles.md#the-types).
    public var hidesTrail: Bool {
        profile.kind == .arrow && profile.speed >= Self.trailMinimumSpeed
            && state.travelled < Self.trailStart
    }

    static let trailMinimumSpeed: Float = 1500
    static let trailStart: Float = 300

    /// Where the shot is now, which is what a readout draws.
    public var position: SIMD3<Float> {
        state.position
    }

    /// The placement angles of its model, which faces along the flight. A shot that lies
    /// still keeps the way it was fired.
    public var modelRotation: SIMD3<Float> {
        let isMoving = simd_length_squared(state.velocity) > 1e-6
        return ExplosionObjectPlacement
            .rotation(facing: isMoving ? state.velocity : launchDirection)
    }

    public init(
        id: Int,
        shooter: ReferenceKey,
        profile: ProjectileProfile,
        payload: ProjectilePayload,
        launchPosition: SIMD3<Float>,
        launchDirection: SIMD3<Float>,
        location: CellSceneLocation?,
        state: ProjectileFlightState
    ) {
        self.id = id
        self.shooter = shooter
        self.profile = profile
        self.payload = payload
        self.launchPosition = launchPosition
        self.launchDirection = launchDirection
        self.location = location
        self.state = state
    }
}

/// What one use of a stuck projectile does.
nonisolated public struct StuckProjectileUse: Equatable, Sendable {
    /// False when the use does nothing more, so the AMMO is not taken.
    public let allowsPickUp: Bool
    /// The `PROJ` disable sound to play, on the use that disabled it.
    public let disableSound: FormID?
    public let position: SIMD3<Float>

    public init(allowsPickUp: Bool, disableSound: FormID?, position: SIMD3<Float>) {
        self.allowsPickUp = allowsPickUp
        self.disableSound = disableSound
        self.position = position
    }
}
