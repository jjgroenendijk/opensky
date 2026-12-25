import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyInventoryInterface
public import OpenSkyMagicInterface

extension MagicCoordinator.MenuLines {
    public func readBookLine(_ item: FormID) -> String? {
        coordinator.spellTomes.readBook(item)?.text
    }

    public func readTomeLine(_ item: FormID, from holder: InventoryHolder) -> String? {
        guard
            let inventory = coordinator.world.inventory,
            let spell = inventory.baselines.items.teachesSpell(item)
        else { return nil }
        let outcome = coordinator.controlPanels.readSpellTome(item, spell: spell)
        guard case let .readTome(reading, _) = outcome, reading.taught else {
            return outcome.text
        }
        attempt { try inventory.remove(item, count: 1, from: holder) }
        return ""
    }

    public func readyKnownSpellLine(at index: Int, in hand: SpellHand) -> String {
        coordinator.magicMenu.readyKnownSpell(at: index, in: hand).text
    }
}
