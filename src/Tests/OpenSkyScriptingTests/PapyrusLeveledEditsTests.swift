// The bridge hands the leveled-list changes scripts made to the roller its session gives it.

import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkyScripting
import OpenSkyScriptingInterface
import OpenSkyWorldState
import Testing

@MainActor
struct PapyrusLeveledEditsTests {
    @Test func publishingReplacesTheEditsTheSessionHandsOver() {
        let edits = LeveledScriptEdits()
        edits.setAddedEntries([FormID(0x10): []])
        let before = edits.revision
        let bridge = PapyrusWorldStateBridge(worldState: WorldStateStore())
        bridge.natives.session.leveledEdits = { edits }

        bridge.publishLeveledEdits()

        #expect(edits.revision == before + 1)
    }

    /// The race belongs to the base, so an actor that no script touched has it too.
    @Test func aChangedBaseGivesItsRaceToEachOfItsActors() {
        let store = WorldStateStore()
        let edits = LeveledScriptEdits()
        let roller = LeveledListRoller(scriptEdits: edits)
        let bridge = PapyrusWorldStateBridge(worldState: store)
        bridge.natives.session.leveledEdits = { edits }
        let (changed, leveled) = (ReferenceKey.generated(1), ReferenceKey.generated(2))
        store.set(ActorRaceState(race: FormID(0x70), base: FormID(0x10)), for: changed)
        store.set(ActorRaceState(race: FormID(0x71)), for: leveled)
        bridge.publishLeveledEdits()

        func race(_ key: ReferenceKey, _ base: UInt32) -> FormID? {
            store.leveledRoll(of: key, base: FormID(base), with: roller).race
        }
        #expect(race(.generated(3), 0x10) == FormID(0x70))
        #expect(race(leveled, 0x11) == FormID(0x71))
        #expect(race(.generated(4), 0x11) == nil)
        #expect(roller.roll(forActor: FormID(0x10)).race == FormID(0x70))

        store.endLeveledRoll(of: changed)
        store.endLeveledRoll(of: leveled)
        bridge.publishLeveledEdits()
        #expect(race(changed, 0x10) == FormID(0x70), "a reset keeps the race of a base")
        #expect(race(leveled, 0x11) == nil, "a new roll has its own race")
    }

    @Test func aSessionWithoutLeveledListsPublishesNothing() {
        let bridge = PapyrusWorldStateBridge(worldState: WorldStateStore())
        bridge.publishLeveledEdits()
        #expect(bridge.natives.session.leveledEdits == nil)
    }
}
