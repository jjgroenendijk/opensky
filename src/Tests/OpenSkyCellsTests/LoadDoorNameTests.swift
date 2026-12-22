import OpenSkyCells
import Testing

struct LoadDoorNameTests {
    @Test func theTransitionTitleWinsUnlessItIsEmpty() {
        let house = LoadDoorName.FarDoor.interior(name: "Breezehome")
        #expect(LoadDoorName.resolve(transitionTitle: "Cellar", farDoor: house) == "Cellar")
        #expect(LoadDoorName.resolve(transitionTitle: "", farDoor: house) == "Breezehome")
        #expect(LoadDoorName.resolve(transitionTitle: nil, farDoor: house) == "Breezehome")
    }

    @Test func aPlaceWithoutANameStaysEmpty() {
        #expect(LoadDoorName.resolve(transitionTitle: nil, farDoor: .interior(name: nil)).isEmpty)
        #expect(LoadDoorName.resolve(transitionTitle: nil, farDoor: .missing).isEmpty)
        #expect(LoadDoorName.resolve(
            transitionTitle: nil, farDoor: .exterior(place: "Riverwood")
        ) == "Riverwood")
    }
}
