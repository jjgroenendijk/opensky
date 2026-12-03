import OpenSkyActorPresentation
public import OpenSkyWorldInterface
public import simd

/// One sequence door a cell drew, posed through its buffer.
nonisolated public struct CellSequenceDoor: Sendable {
    public enum Kind: Equatable, Sendable {
        /// Follows its saved open state.
        case door
        /// Swings open while the transition holds, and is never saved open.
        case loadDoor
        /// A container lid: open while the container menu shows this container.
        case containerLid
    }

    public let reference: UInt32
    public let rig: SequenceDoorRig
    public let pose: SkinnedPoseBuffer
    /// The leaves plus the billboards and lag bones of the mesh, when it has any.
    public let nodes: EffectPoseRig?
    /// Where the door stands, so its billboards can turn to the camera.
    public let placement: float4x4
    public let kind: Kind
    /// What the door flags on the navmesh while it is not closed.
    public var obstacle: NavigationDoorObstacle?

    public init(
        reference: UInt32, rig: SequenceDoorRig, pose: SkinnedPoseBuffer,
        nodes: EffectPoseRig? = nil, placement: float4x4 = matrix_identity_float4x4,
        kind: Kind = .door
    ) {
        self.kind = kind
        self.reference = reference
        self.rig = rig
        self.pose = pose
        self.nodes = nodes
        self.placement = placement
    }
}

nonisolated extension CellSequenceDoor {
    /// The navmesh obstacles of `doors`: a door flags the navmesh from the moment it starts
    /// to open until it is closed. `openState` gives a door's `GetOpenState` code.
    public static func openObstacles(
        of doors: [CellSequenceDoor], openState: (UInt32) -> Int32?
    ) -> [NavigationDoorObstacle] {
        doors.compactMap { door in
            guard
                let obstacle = door.obstacle, let code = openState(door.reference),
                code != SequenceDoorMotion.Phase.closed.openStateCode
            else { return nil }
            return obstacle
        }
    }
}
