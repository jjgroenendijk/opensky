// What a new mover starts from: the actor, its body, its path, and its options.

public import OpenSkyFormatsESM
public import OpenSkyPhysics
public import OpenSkyPlayer
public import OpenSkyWorldInterface

public struct NPCMoveStart {
    public let actor: ReferenceKey
    public let formID: FormID
    public let placement: PlacedReference.Placement
    public let scale: Float
    public let capsule: PlayerCapsule
    public let configuration: PlayerMovementConfiguration
    public let path: NavigationPath
    /// A static-pathing walk: it never plans a navmesh path, has no stuck or actor
    /// avoidance rules, and pushes on until the way is free
    /// (docs/skyrim/ai/static-pathing-patrols.md).
    public var followsStaticPath = false
    /// False for a race that never opens doors: a repath takes no door either.
    public var opensDoors = true
    /// True when the session plays the trips through load doors (`NPCDoorTrips`).
    public var waitsAtLoadDoors = false
    /// True for a race that avoids roads: a repath avoids them too.
    public var avoidsRoads = false
    /// Which triangles a repath may enter by their water flag (`ActorWaterRule`).
    public var water = NavigationWaterAccess.walksAndSwims
    /// The doors a repath may not use.
    public var doors = NavigationDoorRules()
    /// The interior cell of the goal, when the walk may lead through load doors.
    public var targetSpace: NavigationTargetSpace?
    /// The point the walk was asked for; nil when the path's own target is that point.
    public var goal: SIMD3<Float>?
    /// How near to the goal counts as there.
    public var goalRadius = NavigationPathQuery.actorGoalRadius
    /// The goal asks for a facing.
    public var asksFacing = false
    /// The gait a package asks for. Nil picks it by the length of each leg.
    public var gait: LocomotionGait?
    /// A follower's walk slows as it arrives, by these settings; nil keeps full speed.
    public var runSlowdown: FollowSettings?
    /// Where the speed sits from walk (0) to run (1); nil uses the gait's own speed.
    public var walkRunBlend: Float?
    /// The end spheres of a long body such as a horse; nil for an upright one.
    public var longBody: LongBodyShape?
    /// Half the x and y sizes of the actor's box, scaled; nil without a skeleton's box.
    public var halfSize: SIMD2<Float>?
    /// The height of the actor's box, scaled.
    public var boxHeight: Float = 128
    /// The actor's height times its race's height, which its speeds grow with.
    public var heightScale: Float = 1
    /// A fighter's move: when every mover slot is taken, it takes the slot of a walker
    /// that is not fighting, because the engaged cap matches the mover cap.
    public var isCombat = false
    /// The ground tilt, pitch then roll, apart from the stored angles in `placement`.
    public var tilt: SIMD2<Float> = .zero

    public init(
        actor: ReferenceKey,
        formID: FormID,
        placement: PlacedReference.Placement,
        scale: Float,
        capsule: PlayerCapsule,
        configuration: PlayerMovementConfiguration,
        path: NavigationPath,
        followsStaticPath: Bool = false,
        gait: LocomotionGait? = nil
    ) {
        self.actor = actor
        self.formID = formID
        self.placement = placement
        self.scale = scale
        self.capsule = capsule
        self.configuration = configuration
        self.path = path
        self.followsStaticPath = followsStaticPath
        self.gait = gait
    }
}
