// The player, perception, and session families of the Papyrus world bridge. As in
// `PapyrusActorNatives.swift`, a nil member is a session without that runtime.

import OpenSkyConditions
public import OpenSkyFormatsESM
public import OpenSkyPerceptionInterface
import OpenSkyScriptingInterface
public import OpenSkyWorldState

/// The player controls a few natives drive.
public struct PapyrusPlayerNatives {
    /// For `GetPlayersLastRiddenHorse`.
    public var playersLastMount: (() -> ReferenceKey?)?
    /// For `Actor.Dismount`: true when a dismount started.
    public var dismount: ((ReferenceKey) -> Bool)?
    /// For `StartSneaking`.
    public var togglePlayerSneaking: (() -> Void)?
    /// Shows or hides the HUD, for `Debug.ToggleMenus`.
    public var toggleMenus: (() -> Void)?
    /// True while an animation object locks the view, for `IsCamSwitchControlsEnabled`.
    public var isViewLocked: (() -> Bool)?

    public init() {}
}

/// What actors see and where they stand.
public struct PapyrusPerceptionNatives {
    /// What perception knows about pairs of actors, for `IsDetectedBy`.
    public var detection: (() -> DetectionResolution?)?
    /// What `GetLightLevel` returns for an actor, 0 when it is not loaded.
    public var lightLevel: ((ReferenceKey) -> Float?)?
    /// Whether the viewer sees the target now, for `HasLOS` and the `RegisterForLOS` family.
    /// See docs/skyrim/scripting/papyrus-registrations.md#line-of-sight.
    public var lookAtTarget: ((ReferenceKey, ReferenceKey) -> LineOfSightWatch.Answer)?
    /// Where the player or a moving actor stands now, which its record no longer says.
    public var livePosition: ((ReferenceKey) -> SIMD3<Float>?)?
    /// The whole live pose of a moving actor, the player not included.
    public var liveTransform: ((ReferenceKey) -> ReferenceTransformOverride?)?

    public init() {}
}

/// What the session fades for the natives. Nil closures mean a session that draws nothing.
public struct PapyrusObjectFadeNatives {
    /// Starts a fade: the object, whether it fades in, and the call that waits for it.
    public var start: ((ReferenceKey, Bool, UInt64?) -> Void)?
    /// Whether an object fades in, or nil when it does not fade.
    public var fadesIn: ((ReferenceKey) -> Bool?)?
    public var cancel: ((ReferenceKey) -> Void)?
    /// Drops every fade, and goes on with the `Disable(true)` calls of a loaded save.
    public var replace: (([ReferenceKey]) -> Void)?

    public init() {}
}
