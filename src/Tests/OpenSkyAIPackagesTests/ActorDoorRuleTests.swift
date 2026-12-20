// The lock and owner check a path runs on each door and obstacle reference
// (docs/skyrim/ai/navigation.md#search).

@testable import OpenSkyAIPackages
import OpenSkyFormatsESM
import Testing

struct ActorDoorRuleTests {
    private static func passes(
        _ facts: ActorDoorFacts, inCombat: Bool = false, owns: Bool = false, carries: Bool = false
    ) -> Bool {
        ActorDoorRule.mayPass(facts, inCombat: inCombat, owns: { owns }, carries: { _ in carries })
    }

    @Test func anOwnerPassesALockedDoorWithoutItsKey() {
        var door = ActorDoorFacts()
        door.isLocked = true
        door.key = FormID(0x10)
        #expect(!Self.passes(door))
        #expect(Self.passes(door, owns: true))
        #expect(Self.passes(door, carries: true))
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

    @Test func aCombatPathRefusesObstaclesAndDoorsClosedInCombat() {
        var gate = ActorDoorFacts()
        gate.isDoor = false
        #expect(Self.passes(gate))
        #expect(!Self.passes(gate, inCombat: true))
        var door = ActorDoorFacts()
        #expect(Self.passes(door, inCombat: true))
        door.isClosedInCombat = true
        #expect(Self.passes(door))
        #expect(!Self.passes(door, inCombat: true, owns: true))
    }
}
