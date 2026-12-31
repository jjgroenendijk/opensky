// The item actions refused with a notice: drops, quest items, gear that is locked on,
// and favourites.

@testable import OpenSkyInventory
import Testing

struct ItemRefusalRuleTests {
    @Test func aSecondBoundWeaponEnchantmentStaysOff() {
        var facts = ItemRequestFacts()
        facts.isSecondBoundEnchantment = true
        #expect(ItemRefusalRule.refusal(.equip, facts) == .cannotEquipWornEnchantment)
        #expect(ItemRefusalRule.refusal(.unequip, facts) == nil)
        #expect(ItemRefusalText.cannotEquipWornEnchantment.fallback
            == "You cannot equip this item right now.")
    }

    @Test func aDropRefusesKeysQuestItemsAndTheAir() {
        var facts = ItemRequestFacts()
        #expect(ItemRefusalRule.refusal(.drop, facts) == nil)
        facts.playerIsAirborne = true
        #expect(ItemRefusalRule.refusal(.drop, facts) == .dropInAir)
        facts.isKey = true
        #expect(ItemRefusalRule.refusal(.drop, facts) == .dropKey)
        facts.isQuestItem = true
        #expect(ItemRefusalRule.refusal(.drop, facts) == .dropQuestItem)
        #expect(ItemRefusalRule.refusal(.consume, facts) == .eatQuestItem)
    }

    @Test func anAttackHoldsBackOnlyADropOfWornGear() {
        var facts = ItemRequestFacts()
        facts.playerIsAttacking = true
        #expect(ItemRefusalRule.refusal(.equip, facts) == nil)
        #expect(ItemRefusalRule.refusal(.unequip, facts) == nil)
        facts.isEquipped = true
        #expect(ItemRefusalRule.refusal(.drop, facts) == .dropWhileActing)
    }

    @Test func aMarkRefusesEveryPress() {
        var facts = ItemRequestFacts()
        facts.isLockedOn = true
        facts.isQuestItem = true
        for request in [ItemRequest.equip, .readyScroll, .unequip] {
            facts.isEquipped = true
            #expect(ItemRefusalRule.refusal(request, facts) == .cannotUnequip)
            facts.isEquipped = false
            #expect(ItemRefusalRule.refusal(request, facts) == .cannotEquip)
        }
    }

    @Test func aQuestHoldsBackAScrollButNoWeapon() {
        var facts = ItemRequestFacts()
        facts.isQuestItem = true
        #expect(ItemRefusalRule.refusal(.readyScroll, facts) == .eatQuestItem)
        #expect(ItemRefusalRule.refusal(.equip, facts) == nil)
        #expect(ItemRefusalRule.refusal(.unequip, facts) == nil)
    }

    @Test func aKeyCannotBePutOn() {
        var facts = ItemRequestFacts()
        facts.cannotBeWorn = true
        #expect(ItemRefusalRule.refusal(.equip, facts) == .cannotEquip)
    }

    @Test func onlySomeFamiliesBecomeFavourites() {
        var facts = ItemRequestFacts()
        #expect(ItemRefusalRule.refusal(.favourite, facts) == nil)
        facts.canBeFavourite = false
        #expect(ItemRefusalRule.refusal(.favourite, facts) == .cannotFavourite)
    }
}
