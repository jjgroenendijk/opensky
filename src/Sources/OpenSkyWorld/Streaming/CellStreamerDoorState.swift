// Door, trigger, and actor prop state of the resident cells.

import OpenSkyAudio
import OpenSkyCells
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyTerrain
public import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// Door, trigger, and actor prop state of the resident cells.
public final class CellStreamerDoorState {
    /// Source door of the transition that produced the current interior, so a
    /// mutation inside it can be rebuilt through the door-transition path.
    public var interiorSourceDoor: FormID?
    public internal(set) var doorTransitionFailureCount = 0
    /// Where the last finished door put the player. The walk controller takes the
    /// place a frame later, so the door's own followers read it here.
    public internal(set) var lastArrival: SIMD3<Float>?
    /// Source placement retained across an asynchronous door build. Runtime
    /// state rebuilds have no player interaction and leave this nil.
    public var doorMotionInteraction: PlacedInteraction?
    /// Who stands in each loaded trigger volume, and the events each volume still sends.
    public var triggerOccupancy = TriggerOccupancy()
    /// The trigger volumes the player stands in.
    public var occupiedTriggers: Set<ReferenceKey> {
        triggerOccupancy.volumes(holding: .player)
    }

    /// Feet position of the previous walk-mode trigger test, so a frame that
    /// moved further than a capsule radius can be swept rather than sampled
    /// only at its destination. Nil outside walk mode.
    var lastTriggerFeetPosition: SIMD3<Float>?
    /// Last frame's distance from the player to each automatic door. A door with no
    /// entry is new this frame, so arriving near it does not send the player back.
    public var automaticDoorDistances: [FormID: Float] = [:]
    /// The automatic door whose To line shows.
    public var shownAutomaticDoor: FormID?
    /// True while automatic doors may not react to the player: Activate locked and
    /// fighting free. The app sets it each frame from the player's control locks.
    public var automaticDoorsLocked = false
    /// The feet of a player on a mount, whose capsule is out of the world; nil on foot.
    /// An automatic door refuses a rider.
    public var riderFeet: SIMD3<Float>?
    /// Automatic door distances and the teleport delay; the app sets the install's values.
    public var doors = DoorSettings.vanilla
    /// Seconds a used load door still waits before its finished build is shown.
    var doorTransitionHold: Float = 0
    /// The used load door whose graph has not reported "Open" yet, and the fade that follows.
    var fadeAtOpen: (door: FormID, fade: DoorFade)?
    /// The fade of a used random door whose search is not done. The view darkens only once
    /// a target is known (docs/skyrim/world/random-doors.md).
    var randomDoorFade: DoorFade?
    /// Finished door builds held back by `doorTransitionHold`.
    var heldDoorTransitions: [DoorTransitionBuildResult] = []
    /// Seconds the transition in flight has waited for its build.
    var doorTransitionWait: Float = 0
    /// Doors whose build took too long; a result that still arrives is dropped.
    var abandonedDoors: Set<FormID> = []
    /// Recent trigger edges, filled by a subscriber
    /// registered in `init`.
    public let triggerLog = TriggerEventLog()
    /// Idle props by actor, drawn outside the cell scenes (CellStreamerActorProps).
    public var actorProps: [FormID: ActorPropDraw] = [:]

    public init() {}
}
