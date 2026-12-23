// The race menu's gear swap without equipment or records: nothing is taken off or put back.
// No game assets.

import Foundation
import OpenSkyFormatsESM
@testable import OpenSkyMenuAdapters
import OpenSkySessionTesting
import Testing

@MainActor
struct MenuRaceGearTests {
    private let host = MenuHost()

    @Test func withoutEquipmentTheMenuTakesNothingOff() {
        let gear = MenuWorldRaceGearAdapter(game: host)
        #expect(gear.takeOff(race: FormID(0x13746)).isEmpty)
        let menus = MenuWorldAdapter(game: host, now: { Date(timeIntervalSinceReferenceDate: 0) })
        #expect(menus.skillsRace.takeOffForRaceMenu().isEmpty)
        menus.skillsRace.putBackAfterRaceMenu([])
        #expect(host.fakeInventoryWorld.runCallCount == 0)
    }

    @Test func aRaceChangeSwapsTheSpellsOfTheRaces() {
        let itemUse = FakeMagicItemUsePort()
        host.fakeMagic.itemUse = itemUse
        let gear = MenuWorldRaceGearAdapter(game: host)
        gear.changeRace(from: FormID(0x13746), to: FormID(0x13740))
        #expect(itemUse.changePlayerRaceCalls.map(\.old) == [FormID(0x13746)])
        #expect(itemUse.changePlayerRaceCalls.map(\.new) == [FormID(0x13740)])
    }
}
