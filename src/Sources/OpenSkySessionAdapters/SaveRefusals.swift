// What the player does, or which menu is open, that forbids a save or a load.
// See docs/skyrim/ui/system-menu.md#which-rows-can-be-chosen.

import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyMenusInterface
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

/// What `SaveRefusals` reads from the session. `GameViewController` conforms.
@MainActor
public protocol SaveRefusalHost: AnyObject, SendableMetatype {
    var actorWorld: any ActorWorldPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var idleWorld: any IdleWorldPort { get }
    var menuMode: any MenuModePort { get }
    var mounts: any MountPort { get }
    var ragdoll: any RagdollPort { get }
    var scripts: any ScriptPort { get }
    var streamer: any CellStreamerPort { get }
    var vehicleWorld: any VehicleWorldPort { get }
}

@MainActor
struct SaveRefusals {
    /// The `KYWD` `FurnitureForce3rdPerson` and `FurnitureForce1stPerson`.
    static let forcesThirdPerson = keyword(thirdPersonKeyword)
    static let forcesFirstPerson = keyword(firstPersonKeyword)
    private static let thirdPersonKeyword: UInt32 = 0xA56D8
    private static let firstPersonKeyword: UInt32 = 0xA56D7
    /// xEdit's furniture animation enum: 2 lay, the one of a bed.
    private static let lay: UInt32 = 2

    let game: any SaveRefusalHost

    private static func keyword(_ id: UInt32) -> ReferenceKey {
        .plugin(name: "skyrim.esm", objectID: id)
    }

    var forbidSaving: Bool {
        game.ragdoll.playerDeath.phase.isDead
            || game.scripts.bridge?.playerControlLocks.savingDisabled ?? false
            || game.idleWorld.idles.pairedAnimation(of: .player) != nil
            || game.mounts.phase.isChangingSeat
            || game.gameSession?.motion.isRideViewBlending == true
            || game.menuMode.stack.forbidsSaving
            || isFurnitureCameraOn
    }

    var forbidLoading: Bool {
        game.menuMode.stack.forbidsLoading || isInVehicle
    }

    /// Only `SetVehicle` seats the player at a fixed pose, and an actor as the vehicle does
    /// not count.
    private var isInVehicle: Bool {
        guard
            let link = game.vehicleWorld.vehicles.core.links[.player],
            case .fixed = link.seat
        else { return false }
        return game.actorWorld.actorValueHolder(for: link.carrier) == nil
    }

    /// See docs/skyrim/camera/vehicle-camera.md#on-a-chair-or-a-bed.
    private var isFurnitureCameraOn: Bool {
        guard
            let use = game.idleWorld.idles.furnitureResolution.uses[.player],
            use.sitState != .notSitting, let furniture = use.furniture,
            !isWorkbench(furniture), !carries(Self.forcesFirstPerson, furniture)
        else { return false }
        return Self.furnitureCameraIsOn(
            use, forcesThirdPerson: carries(Self.forcesThirdPerson, furniture)
        )
    }

    /// Common furniture gives the view back once the player sits. A bed has no such camera.
    static func furnitureCameraIsOn(_ use: FurnitureUse, forcesThirdPerson: Bool) -> Bool {
        forcesThirdPerson || use.animationType != lay
            && (use.sitState == .loading || use.sitState == .readyToSit)
    }

    private func carries(_ keyword: ReferenceKey, _ furniture: ReferenceKey) -> Bool {
        game.scripts.bridge?.formHasKeyword(furniture, keyword: keyword) == true
    }

    private func isWorkbench(_ furniture: ReferenceKey) -> Bool {
        guard let formID = game.streamer.referenceEntry(key: furniture)?.formID else {
            return false
        }
        let station = game.streamer.residentInteraction(reference: formID)?.station
        return (station?.workbench.benchType ?? WorkbenchType.none) != WorkbenchType.none
    }
}
