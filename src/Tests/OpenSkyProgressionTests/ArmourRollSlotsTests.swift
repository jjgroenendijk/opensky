// The armour skill roll counts each rated piece once, the race's body piece twice, and
// the race's shield never.

import OpenSkyFormatsESM
import OpenSkyProgressionInterface
import Testing

struct ArmourRollSlotsTests {
    @Test func theBodyPieceCountsTwiceAndTheShieldNever() {
        let slots = ArmourRollSlots.standard
        #expect(slots.parts(covering: [.body, .forearms], rating: 2000) == 2)
        #expect(slots.parts(covering: .feet, rating: 600) == 1)
        #expect(slots.parts(covering: .shield, rating: 2000) == 0)
        #expect(slots.parts(covering: .body, rating: 0) == 0)
    }

    @Test func aRaceMovesOrRemovesItsSlots() {
        let odd = ArmourRollSlots(shield: nil, body: .tail)
        #expect(odd.parts(covering: .shield, rating: 100) == 1)
        #expect(odd.parts(covering: .tail, rating: 100) == 2)
        #expect(odd.parts(covering: .body, rating: 100) == 1)
    }
}
