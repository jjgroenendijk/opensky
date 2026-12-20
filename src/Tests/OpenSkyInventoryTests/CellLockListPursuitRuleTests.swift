// When a cell's lock list turns active, and whom its listed actors pursue
// (docs/skyrim/world/locks.md#cell-lock-lists).

import OpenSkyInventoryInterface
import Testing

struct CellLockListPursuitRuleTests {
    @Test func theListTurnsActiveOnlyWhenEveryListedActorLeaves() {
        #expect(CellLockListRule.activates(listedLeaving: [true, true]))
        #expect(!CellLockListRule.activates(listedLeaving: [true, false]))
        #expect(!CellLockListRule.activates(listedLeaving: []))
    }

    @Test func anOwnerTheDownAndFriendsAreSpared() {
        var intruder = CellLockListIntruder()
        #expect(CellLockListRule.pursues(intruder))
        intruder.isOwner = true
        #expect(!CellLockListRule.pursues(intruder))
        intruder = CellLockListIntruder()
        intruder.isDown = true
        #expect(!CellLockListRule.pursues(intruder))
        intruder = CellLockListIntruder()
        intruder.isAllyOrFriend = true
        #expect(!CellLockListRule.pursues(intruder))
        intruder.isFrenzied = true
        #expect(CellLockListRule.pursues(intruder))
    }
}
