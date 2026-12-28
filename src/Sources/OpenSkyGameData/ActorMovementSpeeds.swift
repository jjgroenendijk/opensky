// The speeds one actor moves at this step: its movement type, the race's override, and the
// adjustments for the speed multiplier, worn weight, and running.
// See docs/skyrim/ai/navigation.md#npc-path-following.

public import OpenSkyFormatsESM

nonisolated public struct ActorMovementSpeeds: Equatable, Sendable {
    /// The movement type's speeds, or the race's override of them; nil keeps the default type.
    public var speeds: MovementType.Speeds?
    /// `|SpeedMult|` over 100.
    public var multiplier: Float = 1
    /// The share of a run speed that worn weight leaves; a run never drops below the walk.
    public var runShare: Float = 1
    /// False turns a run into a walk.
    public var canRun = true
    /// The race's speed and turn ramps; nil changes speed and turns at once.
    public var ramp: MovementRamp?
    /// The ramps of a fighter that slows down at its target, or nil outside a fight.
    public var brakingRamp: MovementRamp?
    /// The actor is in combat, so it turns at the combat turn rate.
    public var isFighting = false
    /// The race's tilt flags `0x8` (front and back) and `0x10` (left and right).
    public var tiltsFrontBack = false
    public var tiltsLeftRight = false
    /// `WaterWalking` is not 0: the actor stands on water and never swims.
    public var walksOnWater = false
    /// The horse keyword: a swimmer never moves down, so it never dives.
    public var holdsSwimDepth = false

    public init(
        speeds: MovementType.Speeds? = nil,
        multiplier: Float = 1,
        runShare: Float = 1,
        canRun: Bool = true
    ) {
        self.speeds = speeds
        self.multiplier = multiplier
        self.runShare = runShare
        self.canRun = canRun
    }

    /// `|SpeedMult|` over 100. A value of 0 counts as 100, so an actor without one still moves.
    public static func multiplier(speedMult: Float) -> Float {
        guard speedMult.isFinite, speedMult != 0 else { return 1 }
        return abs(speedMult) / 100
    }

    /// The speeds a race uses for `type`: its override pair when it has one for that type.
    public static func speeds(of type: MovementType, race: RaceDetails?) -> MovementType.Speeds? {
        race?.movementOverride(forType: type.formID) ?? type.speeds
    }

    /// A run speed after worn weight: its share of the run, but never slower than the walk.
    /// Without the right to run, it is the walk.
    public func run(_ run: Float, walk: Float) -> Float {
        guard canRun else { return walk }
        return runShare >= 0 ? max(runShare * run, walk) : run
    }

    /// Where `velocity`, x to the right and y forward, lies from walk (0) to run (1) along the
    /// nearest of the four directions. Nil without speeds. See
    /// docs/skyrim/audio/footstep-sounds.md#the-gait-list.
    public func walkRunPlace(
        of velocity: SIMD2<Float>, scale: Float = 1, defaultType: MovementType.Speeds? = nil
    ) -> Float? {
        guard let speeds = speeds ?? defaultType else { return nil }
        let isSideways = abs(velocity.x) > abs(velocity.y)
        let along = isSideways ? SIMD2(velocity.x, 0) : SIMD2(0, velocity.y)
        let speed = isSideways ? abs(velocity.x) : abs(velocity.y)
        let factor = scale * multiplier
        let walk = speeds.speed(along: along, running: false) * factor
        let run = run(speeds.speed(along: along, running: true) * factor, walk: walk)
        guard run > walk else { return 0.5 }
        return speed > run ? speed / run : max(speed - walk, 0) / (run - walk)
    }
}
