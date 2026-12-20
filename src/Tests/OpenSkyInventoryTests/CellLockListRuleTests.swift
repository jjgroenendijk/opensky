// What a cell's lock list does to its locks (docs/skyrim/world/locks.md#cell-lock-lists).

import OpenSkyFormatsESM
import OpenSkyInventoryInterface
import Testing

struct CellLockListRuleTests {
    private let keeper = FormID(0x500)
    private let guest = FormID(0x501)
    private let faction = FormID(0x700)

    @Test func aLoadedLockIsLockedAtItsLevel() {
        let open = ReferenceLockState(isLocked: false, level: 50, key: FormID(0x42))
        #expect(
            CellLockListRule.locking(open)
                == ReferenceLockState(isLocked: true, level: 50, key: FormID(0x42))
        )
        #expect(CellLockListRule
            .locking(ReferenceLockState(isLocked: true, level: 1, key: nil)) == nil)
    }

    @Test func onlyTheLastListedActorToLeaveRelocks() {
        let listed: Set = [keeper, guest]
        #expect(CellLockListRule.relocks(leaving: keeper, listed: listed, staying: []))
        #expect(CellLockListRule.relocks(leaving: keeper, listed: listed, staying: [FormID(0x9)]))
        #expect(!CellLockListRule.relocks(leaving: keeper, listed: listed, staying: [guest]))
        #expect(!CellLockListRule.relocks(leaving: FormID(0x9), listed: listed, staying: []))
    }

    @Test func aDoorBelongsToItsOwnerOrAFactionAtItsRank() {
        let ranks: [FormID: Int32] = [faction: 2]
        func owns(_ owner: FormID?, rank: Int32? = nil) -> Bool {
            CellLockListRule.owns(owner: owner, rank: rank, base: keeper) { ranks[$0] }
        }
        #expect(owns(keeper))
        #expect(!owns(guest))
        #expect(!owns(nil))
        #expect(owns(faction))
        #expect(owns(faction, rank: 2))
        #expect(!owns(faction, rank: 3))
    }
}
