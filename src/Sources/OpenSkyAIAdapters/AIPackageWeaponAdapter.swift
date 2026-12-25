// One attack of a UseWeapon package: the actor gets up, takes the weapon its package names,
// and attacks the target outside a fight (docs/skyrim/ai/use-weapon-procedure.md).

import OpenSkyAIPackages
import OpenSkyCombatInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState

/// What `AIPackageWeaponAdapter` reads from the session.
@MainActor
public protocol AIPackageWeaponHost: AnyObject, SendableMetatype {
    var combat: any CombatPort { get }
    var furniture: any FurniturePort { get }
    var headTracking: any HeadTrackingPort { get }
    var inventory: any InventoryPort { get }
    var inventoryWorld: any InventoryWorldPort { get }
    var streamer: any CellStreamerPort { get }
}

struct AIPackageWeaponAdapter {
    /// `PTDA` object type 18: no weapon.
    static let unarmedType: UInt32 = 18

    let game: any AIPackageWeaponHost
    let references: AIPackageActsAdapter.References

    func use(_ use: PackageWeaponUse, by actor: ReferenceKey) -> PackageActionResult {
        guard
            let loop = game.combat.loop, let target = use.target,
            let aim = references.shoutAimPoint(of: target)
        else { return .failed }
        guard game.furniture.occupancies[actor] == nil else {
            game.furniture.stand(actor)
            return .retry(afterSeconds: 0)
        }
        switch takeWeapon(use.weapon, actor: actor) {
        case .none: return .failed
        case .notAWeapon: return .retry(afterSeconds: 0)
        case .inHand: break
        }
        if use.headtracks {
            game.headTracking.setLook(target, in: .exact, for: actor)
        }
        let progress = loop.useWeapon(
            WeaponUse(target: target, aim: aim, options: use.options), by: actor
        )
        guard progress == .counted else { return .retry(afterSeconds: 0) }
        if use.isLast {
            putStaffAway(of: actor)
        }
        return .done
    }

    func end(_ use: PackageWeaponUse, by actor: ReferenceKey) {
        game.combat.loop?.endWeaponUse(by: actor)
        if use.headtracks {
            game.headTracking.clearLook(.exact, for: actor)
        }
    }

    // MARK: - The weapon

    /// A staff leaves the hand when the last barrage is counted. Any other weapon stays.
    private func putStaffAway(of actor: ReferenceKey) {
        guard
            let held = items.scriptEquippedWeapon(on: actor, leftHand: false).flatMap(\.self),
            game.inventory.itemDefinitions?.weapon(held)?.animationType == .staff
        else { return }
        _ = game.inventoryWorld.run(items.scriptUnequipItem(held, on: actor))
    }

    private enum Hand {
        case inHand
        /// The input names something that is no weapon, so the procedure does nothing.
        case notAWeapon
        case none
    }

    private var items: any InventoryScriptItemsPort {
        game.inventory.scriptItems
    }

    private func takeWeapon(_ selector: Package.Target?, actor: ReferenceKey) -> Hand {
        guard let selector else { return .none }
        let held = items.scriptEquippedWeapon(on: actor, leftHand: false).flatMap(\.self)
        if selector.kind == .objectType, selector.value == Self.unarmedType {
            if let held {
                _ = game.inventoryWorld.run(items.scriptUnequipItem(held, on: actor))
            }
            return .inHand
        }
        guard let weapon = weapon(selector, held: held, of: actor) else { return .none }
        return weapon == held ? .inHand : equip(weapon, on: actor)
    }

    private func equip(_ weapon: FormID, on actor: ReferenceKey) -> Hand {
        guard isWeapon(weapon) else { return .notAWeapon }
        guard items.scriptItemCount(weapon, in: actor) ?? 0 > 0 else { return .none }
        let equipped = game.inventoryWorld.run(
            items.scriptEquipItem(weapon, on: actor, preventRemoval: false)
        )
        return equipped ? .inHand : .none
    }

    /// An exact form, the item in the hand, or for an object type the item in the hand when
    /// it fits and else the first item of the inventory that fits.
    private func weapon(
        _ selector: Package.Target, held: FormID?, of actor: ReferenceKey
    ) -> FormID? {
        switch selector.kind {
        case .actor:
            return held
        case .objectType:
            if let held, matches(selector.value, held) {
                return held
            }
            return carried(by: actor).first { matches(selector.value, $0) }
        default:
            return FormID(selector.value)
        }
    }

    private func carried(by actor: ReferenceKey) -> [FormID] {
        guard
            let inventory = game.inventory.runtime?.inventory,
            let holder = game.streamer.inventoryHolder(of: actor)
        else { return [] }
        return inventory.inventory(of: holder).stacks.map(\.item)
    }

    private func matches(_ type: UInt32, _ item: FormID) -> Bool {
        guard let items = game.inventory.runtime?.inventory.baselines.items else { return false }
        return PackageObjectType.matches(type, PackageObjectFacts(
            item: item, items: items,
            recordType: game.streamer.placedRecords?.recordType(ofBase: item)
        ))
    }

    private func isWeapon(_ item: FormID) -> Bool {
        game.streamer.placedRecords?.recordType(ofBase: item) == "WEAP"
    }
}
