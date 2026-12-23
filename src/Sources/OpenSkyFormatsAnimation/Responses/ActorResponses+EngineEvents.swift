// A mod can give an action to an event with a new name. The engine listens for the vanilla
// event names, so an event the graphs send is translated by the action it asks for.
// See docs/skyrim/formats/actor-responses.md.

import Foundation

/// By lowercased event name: the vanilla event the engine acts on in its place, or nil for
/// one that asks for no action any more. An event that is not here keeps its name.
public typealias ResponseEventChanges = [String: String?]

nonisolated extension ActorResponses {
    /// The actions the engine carries out, and the vanilla events that ask for each.
    static let engineEvents: [String: [String]] = [
        "ActionActivateDoneHandler": ["ActivationDone"],
        "AddRagdollHandler": ["AddRagdollToWorld"],
        "AnimationObjectDrawHandler": ["AnimObjDraw"],
        "AnimationObjectLoadHandler": ["AnimObjLoad"],
        "AnticipateAttackHandler": ["preHitFrame"],
        "ArrowAttachHandler": ["arrowAttach"],
        "ArrowDetachHandler": ["arrowDetach", "bowReset"],
        "ArrowReleaseHandler": ["arrowRelease"],
        "AttackStopHandler": ["attackStop", "bashStop"],
        "AttackWinEndHandler": ["AttackWinEnd", "AttackWinEndLeft"],
        "AttackWinStartHandler": ["AttackWinStart", "AttackWinStartLeft"],
        "BedFurnitureExitHandler": ["idleBedGetUp", "idleSleepGetUp"],
        "BowDrawnHandler": ["bowDrawn"],
        "BowReleaseHandler": ["BowRelease"],
        "BowZoomStopHandler": ["bowZoomStop"],
        "CameraShakeHandler": ["CameraShake"],
        "ChairFurnitureExitHandler": ["idleChairGetUp"],
        "DecapitateHandler": ["Decapitate"],
        "DisableCharacterPitchHandler": ["DisableCharacterPitch"],
        "EnableCharacterPitchHandler": ["EnableCharacterPitch"],
        "ExitCartBeginHandler": ["ExitCartBegin"],
        "ExitCartEndHandler": ["ExitCartEnd"],
        "FlightCrashLandStartHandler": ["FlightCrashLandStart"],
        "FlightCruisingHandler": ["FlightCruising"],
        "FlightLandHandler": ["FlightLanded"],
        "FlightPerchingHandler": ["FlightPerching"],
        "GetUpEndHandler": ["GetUpEnd"],
        "GetUpStartHandler": ["GetUpStart"],
        "HeadTrackingOffHandler": ["HeadTrackingOff"],
        "HeadTrackingOnHandler": ["HeadTrackingOn"],
        "HitFrameHandler": ["HitFrame"],
        "KillActorHandler": ["KillActor"],
        "KillMoveEndHandler": ["KillMoveEnd"],
        "LeftHandSpellFireHandler": ["MLh_SpellFire_Event"],
        "PairedStopHandler": ["pairedStop"],
        "PlayerFurnitureExitHandler": ["idleChairGetUp", "idleBedGetUp"],
        "RecoilStopHandler": ["recoilStop"],
        "RightHandSpellFireHandler": ["MRh_SpellFire_Event"],
        "RightHandWeaponDrawHandler": ["weaponDraw"],
        "StaggeredStopHandler": ["staggerStop"],
        "VoiceSpellFireHandler": ["Voice_SpellFire_Event"],
        "WeaponBeginDrawRightHandler": ["BeginWeaponDraw"],
        "WeaponBeginSheatheRightHandler": ["BeginWeaponSheathe"],
        "WeaponLeftSwingHandler": ["weaponLeftSwing"],
        "WeaponRightSwingHandler": ["weaponSwing"],
        "ZeroPitchHandler": ["ZeroOutCameraPitch"]
    ]

    /// The actions only the player's file lists.
    static let playerActions: Set = [
        "BowZoomStopHandler", "PlayerFurnitureExitHandler", "ZeroPitchHandler"
    ]

    /// What these files change against the vanilla ones; empty for the vanilla files, and
    /// for an install without them.
    public func eventChanges(isPlayer: Bool) -> ResponseEventChanges {
        guard !actor.actions.isEmpty, !player.actions.isEmpty else { return [:] }
        let listed = isPlayer
            ? actor.actions.merging(player.actions) { _, own in own } : actor.actions
        let asked = Self.engineEvents.filter { isPlayer || !Self.playerActions.contains($0.key) }
        let vanilla = Set(asked.values.joined().map { $0.lowercased() })
        var changes: ResponseEventChanges = [:]
        for event in vanilla where listed[event] == nil {
            changes.updateValue(nil, forKey: event)
        }
        for (event, action) in listed {
            if let own = Self.engineEvents[action] {
                guard !own.contains(where: { $0.lowercased() == event }) else { continue }
                changes.updateValue(own.first, forKey: event)
            } else if vanilla.contains(event) {
                changes.updateValue(nil, forKey: event)
            }
        }
        return changes
    }
}

nonisolated extension ResponseEventChanges {
    /// The vanilla event `name` stands for, with the payload after its dot kept; nil when
    /// it asks for nothing.
    public func engineEvent(_ name: String) -> String? {
        guard !isEmpty else { return name }
        let parts = name.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
        guard let event = parts.first, let change = self[event.lowercased()] else { return name }
        guard let change else { return nil }
        return parts.count == 1 ? change : "\(change).\(parts[1])"
    }

    /// `engineEvent` of each name, without those that ask for nothing.
    public func engineEvents(_ names: [String]) -> [String] {
        isEmpty ? names : names.compactMap(engineEvent)
    }

    /// The event the files list now for the action of the vanilla event `name`.
    public func listedEvent(for name: String) -> String {
        guard self[name.lowercased()] != nil else { return name }
        return filter { $0.value?.caseInsensitiveCompare(name) == .orderedSame }.keys.min() ?? name
    }
}
