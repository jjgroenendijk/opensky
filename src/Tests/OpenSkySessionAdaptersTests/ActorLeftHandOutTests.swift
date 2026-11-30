// What an actor holds out in its left hand for `IsShieldOut` and `IsTorchOut`.

import OpenSkyActorsInterface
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
}
