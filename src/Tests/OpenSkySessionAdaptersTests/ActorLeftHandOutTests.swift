// What an actor holds out in its left hand for `IsShieldOut` and `IsTorchOut`.

import OpenSkyActorsInterface
import OpenSkyFormatsESM
import OpenSkyInventoryInterface
@testable import OpenSkySessionAdapters
import Testing

struct ActorLeftHandOutTests {
    @Test func aWornShieldIsOutOnlyWithAWeaponInHand() {
        let shield = ActorEquipmentFacts(hasShield: true)
        #expect(ActorConditionReads.leftHandOut(handIsEmpty: false, equipment: shield) == .shield)
        #expect(ActorConditionReads.leftHandOut(handIsEmpty: true, equipment: shield) == .nothing)
        #expect(
            ActorConditionReads.leftHandOut(handIsEmpty: false, equipment: ActorEquipmentFacts())
                == .nothing
        )
        #expect(ActorConditionReads.leftHandOut(handIsEmpty: false, equipment: nil) == nil)
    }

    @Test func aTorchIsOutAndReadsEleven() {
        let torch = ActorEquipmentFacts(hasTorch: true)
        #expect(ActorConditionReads.leftHandOut(handIsEmpty: false, equipment: torch) == .torch)
        #expect(RuntimeStateInventoryFactsAdapter.leftHandType(torch, spell: false) == 11)
    }

    @Test func theLeftHandReadsWeaponThenShieldThenTorchThenSpell() {
        let weapon = EquippedWeaponFacts(
            item: FormID(1),
            animationType: .oneHandSword,
            skill: nil
        )
        let armed = ActorEquipmentFacts(leftWeapon: weapon, hasShield: true, hasTorch: true)
        #expect(RuntimeStateInventoryFactsAdapter.leftHandType(armed, spell: true) == 1)
        let both = ActorEquipmentFacts(hasShield: true, hasTorch: true)
        #expect(RuntimeStateInventoryFactsAdapter.leftHandType(both, spell: true) == 10)
        #expect(RuntimeStateInventoryFactsAdapter
            .leftHandType(ActorEquipmentFacts(), spell: true) == 9)
        #expect(RuntimeStateInventoryFactsAdapter
            .leftHandType(ActorEquipmentFacts(), spell: false) == 0)
    }
}
