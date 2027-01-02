// The frame schedules and callbacks through which the streamer reports what changed.

public import OpenSkyAudio
public import OpenSkyCells
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyPhysics
public import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyTerrain
public import OpenSkyWorldInterface
public import OpenSkyWorldState
public import simd

/// The frame schedules and callbacks through which the streamer reports what changed.
public final class CellStreamerEvents {
    /// Fires with the new worldspace after the exterior switched to it.
    public let onWorldspaceChanged = FrameSchedule<WorldspaceChangeStep, String>()
    /// Fires with the center cell's REGN FormIDs when they change, for region weather.
    /// The app wires it to `GameSession.weather.setRegions`.
    public var onCenterRegionsChanged: (([FormID]) -> Void)?
    /// Last region set pushed through `onCenterRegionsChanged`; nil = never
    /// emitted. Guards against re-firing an unchanged set every frame.
    var lastEmittedRegions: [FormID]?
    /// Fires with the current cell's ambience identity when it changes.
    public var onAmbienceContextChanged: ((AmbienceContext) -> Void)?
    /// Last ambience key pushed; nil = never emitted. Guards against re-firing.
    /// Internal for the CellStreamerAmbience satellite to read/write.
    public var lastEmittedAmbienceKey: AmbienceKey?
    /// Where the player was when the region list was made, and for which cell.
    var ambiencePlace: (cell: AmbienceKey, place: AmbiencePlace?)?
    /// The base of the placed acoustic space box that holds the player, if any.
    public var placedAcousticSpace: FormID?
    /// Whether a base FormID is an `ASPC`, so its placed references are acoustic spaces.
    public var isAcousticSpaceBase: ((UInt32) -> Bool)?
    var acousticBoxes = AcousticSpaceBoxes()
    var acousticOccupancy = AcousticSpaceOccupancy()
    /// Fires with the current cell's music identity when it changes.
    public var onMusicContextChanged: ((MusicContext) -> Void)?
    public var musicFeed = MusicFeed()
    /// Fires when view-ray target identity, text, or hit details change.
    public var onInteractionTargetChanged: ((InteractionTarget?) -> Void)?
    /// Use-key event, delivered in `InteractionStep` order. No handler owns the
    /// raycast or door behavior.
    public let onInteraction = FrameSchedule<InteractionStep, InteractionEvent>()
    /// Player-driven door motion boundaries. World audio consumes these to
    /// start the authored movement loop, retire it, and play the close sound.
    public var onInteractionAnimation: ((InteractionAnimationEvent) -> Void)?
    /// The player used a load door, which swings open. True when the fade waits for the end of
    /// its `Open` sequence.
    public var onLoadDoorUsed: ((FormID) -> Bool)?
    /// Whether a load door still opens or closes, so that using it does nothing.
    public var isLoadDoorMoving: ((FormID) -> Bool)?
    /// Whether a load door stands open, so that using it only closes it.
    public var isLoadDoorOpen: ((FormID) -> Bool)?
    /// The `GetOpenState` code of a door: 1 open, 2 opening, 3 closed, 4 closing.
    public var doorOpenState: ((FormID) -> Int32?)?
    /// A cell joined the live world. Emitted in CellStreamerPapyrus.
    public let onCellAttached = FrameSchedule<CellAttachStep, CellAttachment>()
    /// A cell left the live world: unloaded off the grid, dropped by a
    /// coverage transition, or replaced by a door transition.
    public let onCellDetached = FrameSchedule<CellDetachStep, CellSceneLocation>()
    /// The fade of a door transition starts. The loading screen fades the view out from here.
    public var onDoorTransitionStarted: ((DoorFade) -> Void)?
    /// A door transition ended: the destination scene, or nil when it failed.
    public var onDoorTransitionFinished: ((CellScene?) -> Void)?
    /// A random door linked itself to another door; both sides, to store.
    public var onDoorsLinked: (([(key: ReferenceKey, link: ReferenceDoorLink)]) -> Void)?
    /// A random door searched its destinations, also in vain; the last one tried, to store.
    public var onRandomDoorSearched: ((RandomDoorSearch) -> Void)?
    /// A random door found no door to lead to, so the player stays.
    public var onRandomDoorLeadsNowhere: (() -> Void)?
    /// A live cell's placed hazards changed: attached, rebuilt, or detached.
    public let cellHazards = FrameSchedule<CellHazardStep, CellHazardEvent>()
    /// The player entered or left a trigger volume. Emitted in CellStreamerTriggers.
    public let onTriggerTransition = FrameSchedule<TriggerTransitionStep, TriggerTransitionEvent>()
    /// A body came to rest and its transform should be persisted under the
    /// reference's `.transform` component. `bind(to:)` wires it to the store.
    public var onBodySettled: SettledBodyHandler?
    /// A moved object with several bodies leaves memory or goes into a save.
    public var onObjectBodiesKept: ((ReferenceKey, SavedObjectBodies, CellSceneLocation) -> Void)?
    /// Takes the kept bodies of an object that loads out of the store.
    public var takeObjectBodies: ((ReferenceKey) -> SavedObjectBodies?)?
    /// Where simulated bodies have moved, published each physics tick. The app wires it to
    /// `GameSession.instancePoses.dynamicDeltas`.
    public var onDynamicPosesChanged: (([UInt32: float4x4]) -> Void)?
    /// The models of the animation objects the player shows now.
    public var onPlayerPropsChanged: ((PlayerHeldModels) -> Void)?
    /// Whether the player looks through the first-person camera now.
    public var isFirstPersonView: (() -> Bool)?

    public init() {}
}
