public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyWorldState
import simd

/// One actor the player steers. Its packages, walks, and turns wait until it is released.
nonisolated public struct NPCRiddenHold: Equatable, Sendable {
    public let actor: ReferenceKey
    public let formID: FormID
    /// Where the current cell build draws the actor, which the draw delta starts from.
    public package(set) var authoredPlacement: PlacedReference.Placement
    public let scale: Float
    public private(set) var feetPosition: SIMD3<Float>
    /// Walk yaw, counter-clockwise from +X.
    public private(set) var yaw: Float
    public private(set) var cell: CellSceneLocation?
    /// Stored X and Y angles that the actor also takes as its tilt, as a flying actor does
    /// (docs/skyrim/actors/actor-tilt.md#the-stored-angles-of-an-actor). Once set, they
    /// stay until the next move that sets them; nil keeps the held tilt.
    public private(set) var flightAngles: SIMD2<Float>?

    /// The lean of a mount that walks: its pitch and roll. Nil keeps the tilt it was drawn
    /// with.
    public var groundTilt: SIMD2<Float>?

    public init(
        actor: ReferenceKey, formID: FormID, placement: PlacedReference.Placement,
        scale: Float, feetPosition: SIMD3<Float>, yaw: Float
    ) {
        self.actor = actor
        self.formID = formID
        authoredPlacement = placement
        self.scale = scale
        self.feetPosition = feetPosition
        self.yaw = yaw
    }

    /// Moves the mount. Returns true when it crossed into another cell.
    public mutating func move(
        to feet: SIMD3<Float>, yaw: Float, cell: CellSceneLocation?,
        flightAngles: SIMD2<Float>? = nil
    ) -> Bool {
        feetPosition = feet
        self.yaw = yaw
        if let flightAngles {
            self.flightAngles = flightAngles
        }
        let previous = self.cell
        self.cell = cell
        return previous != nil && cell != nil && previous != cell
    }

    public var readout: NPCMovementReadout {
        NPCMovementReadout(
            actor: actor, state: .ridden, feetPosition: feetPosition, yaw: yaw,
            waypointIndex: 0, waypointCount: 0, gait: .walk, repathCount: 0
        )
    }
}
