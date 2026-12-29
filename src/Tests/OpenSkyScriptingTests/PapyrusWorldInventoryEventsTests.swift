// Item and equip events read from the world-state journal, and the inventory event
// filters, over a synthetic lever that holds items.

import Foundation
import OpenSkyActorsInterface
import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
import OpenSkyScriptingInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct PapyrusWorldInventoryEventsTests {
    private typealias Fixture = PapyrusNativeReferenceFixture
    private static let ingot: UInt32 = 0x0010
    private static let sword: UInt32 = 0x0011

    private static func fixture() throws -> Fixture {
        try Fixture.make(events: [
            "OnItemAdded", "OnItemRemoved", "OnObjectEquipped", "OnObjectUnequipped"
        ].map { ($0, PapyrusWorldFixture.probeBody(note: $0.lowercased())) })
    }

    private static func write(
        _ fixture: Fixture, _ stacks: [(UInt32, Int32)], equipped: [UInt32] = []
    ) {
        let state = ReferenceInventoryState(
            stacks: stacks.map { InventoryStack(item: FormID($0.0), count: $0.1) },
            equipped: equipped.map { FormID($0) }
        )
        _ = fixture.session.worldState.set(state, for: fixture.key, in: nil)
    }

    private static func run(_ fixture: Fixture) -> [String] {
        let before = fixture.session.dispatch.notes.count
        fixture.session.bridge.inventoryEvents.queueInventoryEvents()
        PapyrusWorldFixture.drain(fixture.session.world)
        return Array(fixture.session.dispatch.notes.dropFirst(before))
    }

    @Test func countAndEquipChangesQueueTheirEvents() throws {
        let fixture = try Self.fixture()
        Self.write(fixture, [(Self.ingot, 2)])
        // The first read only sets the cursor.
        #expect(Self.run(fixture).isEmpty)

        Self.write(fixture, [(Self.ingot, 3), (Self.sword, 1)], equipped: [Self.sword])
        #expect(Self.run(fixture).sorted() == ["onitemadded", "onitemadded", "onobjectequipped"])

        Self.write(fixture, [(Self.sword, 1)])
        #expect(Self.run(fixture) == ["onobjectunequipped", "onitemremoved"])
        #expect(Self.run(fixture).isEmpty)
    }

    /// A spell for both hands sends one event, and a power its own from the voice slot.
    @Test func aSpellAndAPowerSendTheEquipEvents() throws {
        let fixture = try Self.fixture()
        let spell = ReferenceKey.plugin(name: "base.esm", objectID: 0x30)
        let store = fixture.session.worldState
        _ = Self.run(fixture)
        _ = store.set(
            SpellbookState(known: [spell], leftHand: spell, rightHand: spell),
            for: fixture.key, in: nil
        )
        #expect(Self.run(fixture) == ["onobjectequipped"])
        _ = store.set(SpellbookState(known: [spell], leftHand: spell), for: fixture.key, in: nil)
        #expect(Self.run(fixture) == ["onobjectunequipped"])
        _ = store.set(
            SpellbookState(known: [spell, fixture.key], leftHand: spell), for: fixture.key,
            in: nil
        )
        #expect(Self.run(fixture).isEmpty, "a learnt spell is not equipped")
        var state = ScriptedReferenceState()
        state.setForm(ScriptedStateName.equippedPower, spell)
        _ = store.set(state, for: fixture.key, in: nil)
        #expect(Self.run(fixture) == ["onobjectequipped"])
    }

    /// A weapon that leaves the hand for a spell sends its event first.
    @Test func eventsKeepTheOrderOfTheWrites() throws {
        let fixture = try Self.fixture()
        let spell = ReferenceKey.plugin(name: "base.esm", objectID: 0x30)
        Self.write(fixture, [(Self.sword, 1)], equipped: [Self.sword])
        _ = Self.run(fixture)
        _ = fixture.session.worldState.set(
            SpellbookState(known: [spell], rightHand: spell), for: fixture.key, in: nil
        )
        Self.write(fixture, [(Self.sword, 1)])
        #expect(Self.run(fixture) == ["onobjectequipped", "onobjectunequipped"])
    }

    @Test func anEatenItemSendsTheEquipEvent() throws {
        let fixture = try Self.fixture()
        fixture.session.bridge.queueItemEaten(FormID(Self.ingot), by: fixture.key)
        PapyrusWorldFixture.drain(fixture.session.world)
        #expect(fixture.session.dispatch.notes == ["onobjectequipped"])
    }

    @Test func aFilterLetsOnlyItsItemsThrough() throws {
        let fixture = try Self.fixture()
        Self.write(fixture, [])
        _ = Self.run(fixture)
        #expect(fixture.call(
            "AddInventoryEventFilter", arguments: [.object(fixture.handle(Self.sword))]
        ) == .returned(.none))

        Self.write(fixture, [(Self.ingot, 1), (Self.sword, 1)])
        #expect(Self.run(fixture) == ["onitemadded"])

        _ = fixture.call("RemoveAllInventoryEventFilters")
        Self.write(fixture, [(Self.ingot, 2), (Self.sword, 1)])
        #expect(Self.run(fixture) == ["onitemadded"])
        Self.write(fixture, [(Self.ingot, 3), (Self.sword, 2)])
        #expect(Self.run(fixture).count == 2)
    }

    @Test func aCombatStateChangeQueuesOnce() throws {
        let fixture = try Fixture.make(events: [
            ("OnCombatStateChanged", PapyrusWorldFixture.probeBody(note: "combat"))
        ])
        let combat = FakeCombat()
        fixture.session.bridge.natives.actor.combatRuntime = { combat }
        let bridge = fixture.session.bridge
        #expect(bridge.combatEvents.queueCombatStateEvents() == 0)
        combat.activity = .fighting
        #expect(bridge.combatEvents.queueCombatStateEvents() == 1)
        #expect(bridge.combatEvents.queueCombatStateEvents() == 0)
        combat.activity = .notFighting
        #expect(bridge.combatEvents.queueCombatStateEvents() == 1)
        PapyrusWorldFixture.drain(fixture.session.world)
        #expect(fixture.session.dispatch.notes == ["combat", "combat"])
    }

    /// `UnequipItem` writes the same journal entry as any other unequip.
    @Test func anUnequipReachesTheActorAndThenTheItem() throws {
        let fixture = try Self.scriptedItems()
        Self.write(fixture, [(Self.sword, 1)], equipped: [Self.sword])
        _ = Self.run(fixture)
        Self.write(fixture, [(Self.sword, 1)])
        #expect(Self.run(fixture) == ["onobjectunequipped", "onunequipped"])
    }

    /// `AddItem` makes a sword: the sword hears of its container, and then the container.
    /// First contents and later writes send only `OnItemAdded`.
    @Test func aMadeItemHearsOfItsFirstContainer() throws {
        let fixture = try Self.scriptedItems()
        Self.write(fixture, [])
        _ = Self.run(fixture)
        let events = fixture.session.bridge.inventoryEvents
        events.makingItems { Self.write(fixture, [(Self.sword, 1)]) }
        #expect(Self.run(fixture) == ["oncontainerchanged", "onitemadded"])
        Self.write(fixture, [(Self.sword, 2)])
        #expect(Self.run(fixture) == ["onitemadded"])
    }

    @Test func anOutfitsNewPiecesArriveSilently() throws {
        let fixture = try Self.scriptedItems()
        Self.write(fixture, [(Self.ingot, 1)], equipped: [Self.ingot])
        _ = Self.run(fixture)
        fixture.session.bridge.inventoryEvents.dressing {
            Self.write(fixture, [])
            Self.write(fixture, [(Self.sword, 1)], equipped: [Self.sword])
        }
        #expect(Self.run(fixture) == [
            "onobjectunequipped", "onunequipped", "onitemremoved", "onobjectequipped", "onequipped"
        ])
    }

    /// A fur helmet gives way to an iron one: every unequip comes before every equip, the
    /// actor's event before the item's.
    @Test func aPushedOutItemHearsItsEventsBeforeTheNewOne() throws {
        let fixture = try Self.scriptedItems()
        Self.write(fixture, [(Self.ingot, 1), (Self.sword, 1)], equipped: [Self.ingot])
        _ = Self.run(fixture)
        Self.write(fixture, [(Self.ingot, 1), (Self.sword, 1)], equipped: [Self.sword])
        #expect(Self.run(fixture) == [
            "onobjectunequipped", "onunequipped", "onobjectequipped", "onequipped"
        ])
    }

    /// A worn item that leaves comes off first.
    @Test func aWornItemThatIsRemovedComesOffFirst() throws {
        let fixture = try Self.scriptedItems()
        Self.write(fixture, [(Self.sword, 1)], equipped: [Self.sword])
        _ = Self.run(fixture)
        Self.write(fixture, [])
        #expect(Self.run(fixture) == ["onobjectunequipped", "onunequipped", "onitemremoved"])
        Self.write(fixture, [(Self.sword, 1)], equipped: [Self.sword])
        #expect(Self.run(fixture) == ["onitemadded", "onobjectequipped", "onequipped"])
    }

    /// The item hears of the move before both containers; a destroyed item hears nothing.
    @Test func aMoveTellsTheItemThenTheOldAndTheNewHolder() throws {
        let fixture = try Self.scriptedItems()
        let chest = Fixture.key(Fixture.doorID)
        let sword = ReferenceInventoryState(
            stacks: [InventoryStack(item: FormID(Self.sword), count: 1)]
        )
        let state = fixture.session.worldState
        state.set(sword, for: fixture.key, in: nil)
        state.set(ReferenceInventoryState(), for: chest, in: nil)
        _ = Self.run(fixture)
        state.set(ReferenceInventoryState(), for: fixture.key, in: nil)
        state.set(sword, for: chest, in: nil)
        #expect(Self.run(fixture) == ["oncontainerchanged", "onitemremoved"])
        state.set(ReferenceInventoryState(), for: chest, in: nil)
        state.set(sword, for: fixture.key, in: nil)
        #expect(Self.run(fixture) == ["oncontainerchanged", "onitemadded"])
        state.set(ReferenceInventoryState(), for: fixture.key, in: nil)
        #expect(Self.run(fixture) == ["onitemremoved"])
    }

    /// The holder and every item run one script that notes all the events.
    private static func scriptedItems() throws -> Fixture {
        let fixture = try Fixture.make(events: [
            "OnItemAdded", "OnItemRemoved", "OnObjectEquipped", "OnObjectUnequipped",
            "OnEquipped", "OnUnequipped", "OnContainerChanged"
        ].map { ($0, PapyrusWorldFixture.probeBody(note: $0.lowercased())) })
        fixture.session.bridge.natives.session.itemScripts = { _ in
            [AttachedScript(name: "Lever", flags: [], properties: [])]
        }
        return fixture
    }

    @Test func readingAnItemReachesItsScripts() throws {
        let fixture = try Fixture.make(events: [
            ("OnRead", PapyrusWorldFixture.probeBody(note: "read"))
        ])
        fixture.session.bridge.natives.session.itemScripts = { _ in
            [AttachedScript(name: "Lever", flags: [], properties: [])]
        }
        fixture.session.bridge.queueItemRead(base: fixture.key)
        PapyrusWorldFixture.drain(fixture.session.world)
        #expect(fixture.session.dispatch.notes == ["read"])
    }

    @Test func aSoldItemHearsOfItsSale() throws {
        let fixture = try Fixture.make(events: [
            ("OnSell", PapyrusWorldFixture.probeBody(note: "sold"))
        ])
        fixture.session.bridge.natives.session.itemScripts = { _ in
            [AttachedScript(name: "Lever", flags: [], properties: [])]
        }
        fixture.session.bridge.queueItemSold(base: fixture.key, by: .player)
        PapyrusWorldFixture.drain(fixture.session.world)
        #expect(fixture.session.dispatch.notes == ["sold"])
    }

    @Test func aLoadIsNotReadAsItemMoves() throws {
        let fixture = try Self.fixture()
        _ = Self.run(fixture)
        Self.write(fixture, [(Self.ingot, 5)])
        fixture.session.bridge.inventoryEvents.skipInventoryJournal()
        #expect(Self.run(fixture).isEmpty)
    }
}

private final class FakeCombat: CombatControlling {
    var activity = ActorCombatActivity.notFighting

    func combatTarget(of _: ReferenceKey) -> ReferenceKey? {
        nil
    }

    func activity(of _: ReferenceKey) -> ActorCombatActivity {
        activity
    }

    func startCombat(_: ReferenceKey, with _: ReferenceKey) -> Bool {
        false
    }

    func stopCombat(_: ReferenceKey) -> Bool {
        false
    }

    func stopCombatAlarm(_: ReferenceKey) {}
}
