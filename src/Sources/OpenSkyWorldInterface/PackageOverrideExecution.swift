public import OpenSkyFormatsESM
public import OpenSkyPhysics
import simd

nonisolated public enum PackageOverrideProgress: Equatable, Sendable {
    case running
    /// The package ended, or none of the packages can run.
    case done
    /// The actor is not simulated, for example because its cell is not loaded.
    case notSimulated
}

/// Whether a package walk started. `busy` means every mover slot is taken.
nonisolated public enum PackageMoveResult: Equatable, Sendable {
    case started
    case busy
    case failed
}

/// One package walk: where the actor goes and how. A `direct` move walks the straight
/// line on the terrain, as a static-pathing patrol does.
nonisolated public struct PackageMove: Equatable, Sendable {
    public var actor: ReferenceKey
    public var point: SIMD3<Float>
    /// Where `point` lies, when it is in another place than the actor.
    public var space: NavigationTargetSpace?
    public var direct: Bool
    /// The points a static-pathing walk passes before `point`.
    public var via: [SIMD3<Float>] = []
    public var gait: LocomotionGait?
    public var walkRunBlend: Float?
    /// How near to the goal counts as there; nil uses the actor's default.
    public var goalRadius: PackageGoalRadius?
    /// The walk ends with a facing that its procedure asks for.
    public var asksFacing = false
    public var limits = WalkLimits()

    public init(
        _ actor: ReferenceKey, to point: SIMD3<Float>, direct: Bool = false,
        via: [SIMD3<Float>] = [], gait: LocomotionGait? = nil, walkRunBlend: Float? = nil
    ) {
        self.actor = actor
        self.point = point
        self.direct = direct
        self.via = via
        self.gait = gait
        self.walkRunBlend = walkRunBlend
    }
}

/// How near to its goal a package walk counts as there.
nonisolated public enum PackageGoalRadius: Equatable, Sendable {
    case units(Float)
    /// This many times the actor's own radius.
    case bodyRadii(Float)
}

/// The furniture seat a sit package uses: the reference and its marker.
nonisolated public struct PackageSeat: Equatable, Sendable {
    public let furniture: ReferenceKey
    public let index: Int
    public let seat: FurnitureSeat

    public init(furniture: ReferenceKey, index: Int, seat: FurnitureSeat) {
        self.furniture = furniture
        self.index = index
        self.seat = seat
    }
}
