// What the enchanter shows before the player makes the item: the effect text, the uses,
// the charge left after one use, and the gold the enchantment adds.

import Foundation
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyMagic
@testable import OpenSkyMagicInterface
import Testing

extension EnchantingTests {
    /// Before a gem is chosen the preview counts the largest carried soul, so it agrees with
    /// the item that this soul makes.
    @Test func theWeaponPreviewAgreesWithTheMadeItem() throws {
        let trial = try session(carrying: [Records.ironSword, Gems.grandFilled])
        trial.knowing([Records.fireBase])
        let enchanter = trial.coordinator.enchanter
        var selection = EnchanterSelection()
        #expect(enchanter.preview(of: selection) == EnchanterPreview(), "nothing is chosen")
        selection.bases = [trial.key(Records.fireBase)]
        let preview = enchanter.preview(of: selection)
        // 3 * 100^1.1 * (1 - sqrt(100 / 200)) = 139.26 of a charge of 3000.
        #expect(preview.uses == 21)
        #expect(abs(preview.chargePercent - 95.36) < 0.01)
        #expect(preview.isAffordable)
        // 0.12 * 3000 + 8 * 139.
        #expect(preview.addedValue == 1472)
        #expect(preview.effects.contains("EnchFireDamage"))
        selection.item = Records.ironSword
        selection.gem = enchanter.enchanterChoices.gems.first
        #expect(enchanter.preview(of: selection).uses == 21)
        selection.magnitude = 1
        let weak = enchanter.preview(of: selection)
        #expect(weak.uses > 21)
        #expect(weak.effects != preview.effects)
    }

    @Test func apparelHasNoUsesAndNoChargeToRunOut() throws {
        let trial = try session(carrying: [Records.ring, Gems.grandFilled])
        trial.knowing([Records.healthBase])
        var selection = EnchanterSelection()
        selection.item = Records.ring
        selection.bases = [trial.key(Records.healthBase)]
        let preview = trial.coordinator.enchanter.preview(of: selection)
        #expect(preview.uses == 0)
        #expect(preview.chargePercent == 0)
        #expect(preview.isAffordable)
        #expect(preview.effects.contains("EnchFortifyHealth"))
        selection.bases = [trial.key(FormID(0x999))]
        #expect(trial.coordinator.enchanter.preview(of: selection) == EnchanterPreview())
    }

    @Test func theChoicesCarryTheRecordsTextAndTheSoulsName() throws {
        let trial = try session(carrying: [Records.ironSword, Gems.grandFilled])
        trial.knowing([Records.fireBase])
        let choices = trial.coordinator.enchanter.enchanterChoices
        #expect(choices.enchantments.first?.effects.contains("10") == true)
        #expect(choices.gems.first?.soulName == "Grand")
        #expect(choices.allowedEnchantments == 1)
    }

    /// See docs/skyrim/ui/item-preview.md#which-model.
    @Test func aChoiceCarriesTheDisplayObjectOfItsCostliestEffect() throws {
        let trial = try session(carrying: [Records.ironSword])
        trial.knowing([Records.twoEffectBase])
        let choice = try #require(trial.coordinator.enchanter.enchanterChoices.enchantments.first)
        #expect(choice.displayObject?.objectID == Records.fireDisplayObject.rawValue)
    }

    @Test func aUseThatCostsMoreThanTheChargeIsNotAffordable() {
        var input = EnchantingInput(
            skill: 0, soul: .petty, bases: [EnchantingBase(cost: 100)]
        )
        let small = EnchantingRules.weapon(input)
        #expect(!small.isAffordable, "one use costs 475 of a charge of 250")
        #expect(small.uses == 0)
        input.charge = 0
        #expect(EnchantingRules.weapon(input).chargePercent == 0)
    }
}
