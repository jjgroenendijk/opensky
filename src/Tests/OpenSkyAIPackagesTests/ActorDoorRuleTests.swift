// The lock and owner check a path runs on each door and obstacle reference
// (docs/skyrim/ai/navigation.md#search).

@testable import OpenSkyAIPackages
import OpenSkyFormatsESM
import Testing

struct ActorDoorRuleTests {
    private static func passes(
        _ facts: ActorDoorFacts, isSearching: Bool = false, forcesLocks: Bool = false,
        owns: Bool = false, carries: Bool = false
    ) -> Bool {
        ActorDoorRule.mayPass(
            facts, isSearching: isSearching, forcesLocks: forcesLocks,
            owns: { owns }, carries: { _ in carries }
        )
    }

    @Test func anOwnerPassesALockedDoorWithoutItsKey() {
        var door = ActorDoorFacts()
        door.isLocked = true
        door.key = FormID(0x10)
        #expect(!Self.passes(door))
        #expect(Self.passes(door, owns: true))
        #expect(Self.passes(door, carries: true))
    }

    /// A guard on the alarm package opens a master lock, and no lock that needs a key.
    @Test func aGuardThatAnswersAnAlarmForcesLocks() {
        var door = ActorDoorFacts()
        door.isLocked = true
        door.lockLevel = 254
        #expect(!Self.passes(door))
        #expect(Self.passes(door, forcesLocks: true))
        door.lockLevel = 255
        #expect(!Self.passes(door, forcesLocks: true))
    }

    @Test func anInaccessibleDoorAndADisabledReferenceAreRefused() {
        var inaccessible = ActorDoorFacts()
        inaccessible.isInaccessible = true
        #expect(!Self.passes(inaccessible, owns: true))
        var gate = ActorDoorFacts()
        gate.isDoor = false
        gate.isInaccessible = true
        #expect(Self.passes(gate))
        gate.isPresent = false
        #expect(!Self.passes(gate))
    }

    @Test func aSearchForALostTargetRefusesObstaclesAndDoorsClosedInCombat() {
        var gate = ActorDoorFacts()
        gate.isDoor = false
        #expect(Self.passes(gate))
        #expect(!Self.passes(gate, isSearching: true))
        var door = ActorDoorFacts()
        #expect(Self.passes(door, isSearching: true))
        door.isClosedInCombat = true
        #expect(Self.passes(door))
        #expect(!Self.passes(door, isSearching: true, owns: true))
    }
}
