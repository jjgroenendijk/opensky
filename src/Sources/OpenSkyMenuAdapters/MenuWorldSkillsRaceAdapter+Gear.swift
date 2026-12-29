// The race menu takes off what would hide the head while it is open
// (docs/skyrim/formats/race-data.md, the head and hair biped objects), and the player gets
// the spells of the race.

import OpenSkyActorsInterface
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
public import OpenSkySessionInterface

/// What `MenuWorldRaceGearAdapter` reads from the session. `GameViewController` conforms.
@MainActor
public protocol MenuWorldRaceGearHost: AnyObject, SendableMetatype {
    var inventory: any InventoryPort { get }
    var inventoryWorld: any InventoryWorldPort { get }
    var magic: any MagicPort { get }
    var mapWorld: any MapWorldPort { get }
}

/// Takes the player's gear off for the race menu and back on after it, and gives the player
/// the spells of the race.
struct MenuWorldRaceGearAdapter {
    let game: any MenuWorldRaceGearHost

    /// The armour over the race's head or hair slot and everything held in a hand.
    func takeOff(race: FormID) -> [FormID] {
        guard
            let equipment = game.inventory.equipment,
            let properties = game.mapWorld.records?.playableRaces
                .first(where: { $0.formID == race })?.details.properties
        else { return [] }
        let covered = (properties.headSlots ?? []).union(properties.hairSlots ?? [])
        let items = equipment.equipped(on: .player).filter { item in
            let occupancy = equipment.occupancy(of: item)
            return !occupancy.hands.isEmpty || !occupancy.slots.isDisjoint(with: covered)
        }
        for item in items {
            game.inventoryWorld.run(game.inventory.equipmentChanges.unequipItem(item, on: .player))
        }
        return items
    }

    /// The menu closes: the gear goes back on, and the player's body is built again.
    func putBack(_ items: [FormID]) {
        game.magic.carriedSpells.startRecordSpells(on: .player)
        for item in items {
            game.inventoryWorld.run(game.inventory.equipmentChanges.equipItem(item, on: .player))
        }
    }

    func grantSpells() {
        game.magic.itemUse.grantPlayerSpells()
    }

    func changeRace(from old: FormID, to new: FormID) {
        game.magic.itemUse.changeRace(of: .player, from: old, to: new)
    }
}

extension MenuWorldSkillsRaceAdapter {
    /// Returns what it took off, to put back on when the menu closes.
    public func takeOffForRaceMenu() -> [FormID] {
        playerIdentity.map { gear.takeOff(race: $0.race) } ?? []
    }

    public func putBackAfterRaceMenu(_ items: [FormID]) {
        gear.putBack(items)
    }
}
