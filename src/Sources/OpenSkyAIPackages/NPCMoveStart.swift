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
    /// A marker walk follows the terrain through rocks and logs, as a static-pathing
    /// patrol keeps to its authored line.
    public var ignoresStatics = false
    /// False for a race that never opens doors: a repath takes no door either.
    public var opensDoors = true
    /// True for a race that avoids roads: a repath avoids them too.
    public var avoidsRoads = false
    /// Which triangles a repath may enter by their water flag (`ActorWaterRule`).
    public var water = NavigationWaterAccess.walksAndSwims
    /// The doors a repath may not use.
    public var doors = NavigationDoorRules()
    /// The gait a package asks for. Nil picks it by the length of each leg.
    public var gait: LocomotionGait?
    /// A follower's walk slows as it arrives, by these settings; nil keeps full speed.
    public var runSlowdown: FollowSettings?
    /// Where the speed sits from walk (0) to run (1); nil uses the gait's own speed.
    public var walkRunBlend: Float?
    /// The end spheres of a long body such as a horse; nil for an upright one.
    public var longBody: LongBodyShape?
    /// The actor's height times its race's height, which its speeds grow with.
    public var heightScale: Float = 1

    public init(
        actor: ReferenceKey,
        formID: FormID,
        placement: PlacedReference.Placement,
        scale: Float,
        capsule: PlayerCapsule,
        configuration: PlayerMovementConfiguration,
        path: NavigationPath,
        ignoresStatics: Bool = false,
        gait: LocomotionGait? = nil
    ) {
        self.actor = actor
        self.formID = formID
        self.placement = placement
        self.scale = scale
        self.capsule = capsule
        self.configuration = configuration
        self.path = path
        self.ignoresStatics = ignoresStatics
        self.gait = gait
    }
}
