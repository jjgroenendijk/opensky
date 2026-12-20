// The doors a path search meets: a door that stands open over the navmesh, and the doors a
// request may not use. See docs/skyrim/ai/navigation.md#search.

public import OpenSkyFormatsESM
public import simd

/// A door that is not a load door and is open or moving. The triangles under it make a
/// path pay for the door, or refuse it.
nonisolated public struct NavigationDoorObstacle: Equatable, Sendable {
    public let door: FormID
    /// The door's box in its own frame, in game units.
    public let minimum: SIMD3<Float>
    public let maximum: SIMD3<Float>
    /// From the door's frame to the world.
    public let transform: simd_float4x4
    /// `DOOR` `FNAM` `0x08`: crossing it costs `fMinimalUsePathingCost`.
    public let isMinimalUse: Bool

    public init(
        door: FormID, bounds: ObjectBounds, transform: simd_float4x4, isMinimalUse: Bool
    ) {
        self.door = door
        minimum = SIMD3<Float>(bounds.minimum)
        maximum = SIMD3<Float>(bounds.maximum)
        self.transform = transform
        self.isMinimalUse = isMinimalUse
    }
}

/// Which doors one path request may use.
nonisolated public struct NavigationDoorRules: Equatable, Sendable {
    /// Doors the door check refuses: a teleport door, or the triangles under an open door.
    public var refused: Set<FormID> = []
    /// True for a request checked as the player: a Minimal Use door costs 1.
    public var ignoresMinimalUse = false

    public init(refused: Set<FormID> = [], ignoresMinimalUse: Bool = false) {
        self.refused = refused
        self.ignoresMinimalUse = ignoresMinimalUse
    }
}

/// An obstacle reference that cuts the navmesh, and how many triangles it cuts now.
nonisolated public struct NavigationObstacleCut: Equatable, Sendable {
    public let reference: FormID
    public let triangles: Int
    /// True for the piece of an animated part, which is cut again as it moves.
    public let isMoving: Bool

    public init(reference: FormID, triangles: Int, isMoving: Bool) {
        self.reference = reference
        self.triangles = triangles
        self.isMoving = isMoving
    }
}
