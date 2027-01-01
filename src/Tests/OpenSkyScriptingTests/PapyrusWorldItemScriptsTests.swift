// The script instances of items in an inventory: one per numbered copy, moved with the copy
// through the journal of item copies.

@testable import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
import OpenSkyScriptingInterface
import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct PapyrusWorldItemScriptsTests {
    private typealias Fixture = PapyrusNativeReferenceFixture
    private static let ring: UInt32 = 0x0012
    private static let first = ReferenceKey.generated(900)
    private static let second = ReferenceKey.generated(901)
    private static let chest = Fixture.key(Fixture.doorID)
    private static let cell = CellSceneLocation.interior(FormID(0x99))

    /// The holder and every item run one script that notes all the events.
    private static func fixture(waiting: Bool = false) throws -> Fixture {
        let names = [
            "OnItemAdded", "OnItemRemoved", "OnObjectEquipped", "OnObjectUnequipped", "OnInit",
            "OnEquipped", "OnUnequipped", "OnContainerChanged", "OnSell", "OnRead"
        ]
        let fixture = try Fixture.make(events: names.map {
            ($0, PapyrusWorldFixture.probeBody(
                note: $0.lowercased(), waitSeconds: waiting && $0 == "OnEquipped" ? 1 : nil
            ))
        })
        fixture.session.bridge.natives.session.itemScripts = { _ in
            [AttachedScript(name: "Lever", flags: [], properties: [])]
        }
        write(fixture, count: 0, [])
        // The first read only starts what the inventories hold.
        _ = run(fixture)
        return fixture
    }

    private static func run(_ fixture: Fixture) -> [String] {
        let before = fixture.session.dispatch.notes.count
        fixture.session.bridge.inventoryEvents.queueInventoryEvents()
        PapyrusWorldFixture.drain(fixture.session.world)
        return Array(fixture.session.dispatch.notes.dropFirst(before))
    }

    /// Writes as the inventory does: the counts first, and then the copies.
    private static func write(
        _ fixture: Fixture, _ holder: ReferenceKey? = nil, count: Int32, _ copies: [ItemCopy],
        worn: Bool = false
    ) {
        let holder = holder ?? fixture.key
        let ring = FormID(Self.ring)
        let stacks = count > 0 ? [InventoryStack(item: ring, count: count)] : []
        let store = fixture.session.worldState
        store.set(
            ReferenceInventoryState(stacks: stacks, equipped: worn ? [ring] : []),
            for: holder, in: nil
        )
        store.set(ItemCopyState(copies: [ring.rawValue: copies]), for: holder, in: nil)
    }

    private static func copy(_ key: ReferenceKey, from reference: ReferenceKey? = nil) -> ItemCopy {
        var copy = ItemCopy()
        copy.script = key
        copy.reference = reference.map { ItemReference(key: $0, count: 1) }
        return copy
    }

    private static func handles(_ fixture: Fixture, on key: ReferenceKey) -> [PapyrusObjectHandle] {
        let world = fixture.session.world
        return world.instanceKeys(on: key).compactMap { world.instancesByKey[$0] }
    }

    @Test func eachNumberedCopyHasItsOwnInstance() throws {
        let fixture = try Self.fixture()
        Self.write(fixture, count: 3, [Self.copy(Self.first), Self.copy(Self.second)])
        #expect(Self.run(fixture) == ["oninit", "oninit", "onitemadded"])
        let one = Self.handles(fixture, on: Self.first)
        let two = Self.handles(fixture, on: Self.second)
        #expect(one.count == 1 && two.count == 1 && one != two)
    }

    /// `AddItem` makes a ring: the ring hears of its container, and then the container.
    @Test func aMadeItemHearsOfItsFirstContainer() throws {
        let fixture = try Self.fixture()
        fixture.session.bridge.inventoryEvents.makingItems {
            Self.write(fixture, count: 1, [Self.copy(Self.first)])
        }
        #expect(Self.run(fixture) == ["oninit", "oncontainerchanged", "onitemadded"])
    }

    /// The item hears of the move before both containers, and keeps its instance.
    @Test func aMoveTakesTheInstanceAlong() throws {
        let fixture = try Self.fixture()
        Self.write(fixture, Self.chest, count: 0, [])
        Self.write(fixture, count: 1, [Self.copy(Self.first)])
        _ = Self.run(fixture)
        let before = Self.handles(fixture, on: Self.first)
        Self.write(fixture, count: 0, [])
        Self.write(fixture, Self.chest, count: 1, [Self.copy(Self.first)])
        #expect(Self.run(fixture) == ["oncontainerchanged", "onitemremoved"])
        #expect(Self.handles(fixture, on: Self.first) == before)
    }

    @Test func aSaleComesBeforeTheMove() throws {
        let fixture = try Self.fixture()
        Self.write(fixture, Self.chest, count: 0, [])
        Self.write(fixture, count: 1, [Self.copy(Self.first)])
        _ = Self.run(fixture)
        Self.write(fixture, count: 0, [])
        Self.write(fixture, Self.chest, count: 1, [Self.copy(Self.first)])
        fixture.session.bridge.queueItemSold(base: Fixture.key(Self.ring), by: fixture.key)
        #expect(Self.run(fixture) == ["onsell", "oncontainerchanged", "onitemremoved"])
    }

    @Test func aDestroyedItemHearsNothingAndEnds() throws {
        let fixture = try Self.fixture()
        Self.write(fixture, count: 1, [Self.copy(Self.first)])
        _ = Self.run(fixture)
        Self.write(fixture, count: 0, [])
        #expect(Self.run(fixture) == ["onitemremoved"])
        PapyrusWorldFixture.drain(fixture.session.world)
        #expect(Self.handles(fixture, on: Self.first).isEmpty)
    }

    /// The worn copy is the best one, so only its script hears of the equip.
    @Test func onlyTheWornCopyHearsOfTheEquip() throws {
        let fixture = try Self.fixture()
        var chosen = Self.copy(Self.second)
        chosen.isChosen = true
        Self.write(fixture, count: 2, [Self.copy(Self.first), chosen])
        _ = Self.run(fixture)
        Self.write(fixture, count: 2, [Self.copy(Self.first), chosen], worn: true)
        fixture.session.bridge.inventoryEvents.queueInventoryEvents()
        let targets = fixture.session.world.eventQueue
            .filter { $0.functionName == PapyrusEngineEvents.onEquipped }
            .map(\.target.reference)
        #expect(targets == [Self.second])
        #expect(Self.run(fixture) == ["onobjectequipped", "onequipped"])
        Self.write(fixture, count: 0, [])
        #expect(Self.run(fixture) == ["onobjectunequipped", "onunequipped", "onitemremoved"])
    }

    @Test func aPlainWornUnitHasNoScriptToHear() throws {
        let fixture = try Self.fixture()
        Self.write(fixture, count: 1, [], worn: true)
        #expect(Self.run(fixture) == ["onitemadded", "onobjectequipped"])
    }

    /// The new reference takes the key of the copy, so the instance is there already.
    @Test func aDroppedItemKeepsItsInstance() throws {
        let fixture = try Self.fixture()
        Self.write(fixture, count: 1, [Self.copy(Self.first)])
        _ = Self.run(fixture)
        let before = Self.handles(fixture, on: Self.first)
        Self.write(fixture, count: 0, [])
        Self.spawn(fixture, as: Self.first)
        #expect(Self.run(fixture) == ["oncontainerchanged", "onitemremoved"])
        #expect(Self.handles(fixture, on: Self.first) == before)
    }

    /// The reference in the world can need another key. Everything registered goes along.
    @Test func aDropUnderAnotherKeyMovesTheInstance() throws {
        let fixture = try Self.fixture(waiting: true)
        let world = fixture.session.world
        Self.write(fixture, count: 1, [Self.copy(Self.first)], worn: true)
        fixture.session.bridge.inventoryEvents.queueInventoryEvents()
        world.scriptEvents.stepFixed(gameClock: nil)
        let old = PapyrusInstanceKey(reference: Self.first, scriptName: "Lever")
        let new = PapyrusInstanceKey(reference: Self.second, scriptName: "Lever")
        world.updateTimers.register(key: old, slot: .realRepeating, interval: 5)
        world.sleepListeners.insert(old)
        world.animationEventListeners[Self.chest] = ["hit": [old]]
        world.lineOfSight.register(
            old, LineOfSightWatch.Pair(viewer: .player, target: Self.chest), mode: .both
        )
        let handle = world.instancesByKey[old]
        Self.write(fixture, count: 0, [])
        Self.spawn(fixture, as: Self.second)
        fixture.session.worldState.set(
            ItemCopyState(copies: [Self.ring: [Self.copy(Self.first)]]), for: Self.second, in: nil
        )
        #expect(Self.run(fixture).contains("oncontainerchanged"))
        #expect(world.instancesByKey[old] == nil)
        #expect(world.instancesByKey[new] == handle)
        #expect(world.firedOnInit.contains(new) && !world.firedOnInit.contains(old))
        #expect(world.updateTimers.hasTimer(of: Self.second))
        #expect(world.sleepListeners == [new])
        #expect(world.animationEventListeners[Self.chest]?["hit"] == [new])
        #expect(world.lineOfSight.entriesInTurn.map(\.instance) == [new])
        let left = fixture.session.worldState.component(ItemCopyState.self, for: Self.second)
        #expect(left?.copies.isEmpty != false, "the reference itself names the instance now")
    }

    /// A placed item that can come back at a cell reset gives its instance to a new key.
    @Test func aPickUpMovesTheInstanceToTheItem() throws {
        let fixture = try Self.fixture()
        let world = fixture.session.world
        let before = Self.handles(fixture, on: fixture.key)
        Self.write(fixture, .player, count: 1, [Self.copy(Self.first, from: fixture.key)])
        #expect(Self.run(fixture) == ["oncontainerchanged"])
        #expect(Self.handles(fixture, on: Self.first) == before)
        #expect(Self.handles(fixture, on: fixture.key).isEmpty)
        #expect(!world.attachedByCell.values.contains { !$0.isEmpty })
    }

    @Test func onlyTheReadCopyHearsOfIt() throws {
        let fixture = try Self.fixture()
        Self.write(fixture, .player, count: 1, [Self.copy(Self.first)])
        _ = Self.run(fixture)
        fixture.session.bridge.queueItemRead(base: Fixture.key(Self.ring))
        #expect(Self.run(fixture) == ["onread"])
        Self.write(fixture, .player, count: 1, [])
        _ = Self.run(fixture)
        fixture.session.bridge.queueItemRead(base: Fixture.key(Self.ring))
        #expect(Self.run(fixture).isEmpty)
    }

    @Test func aUsedUpItemHearsOfTheEquip() throws {
        let fixture = try Self.fixture()
        Self.write(fixture, count: 1, [Self.copy(Self.first)])
        _ = Self.run(fixture)
        Self.write(fixture, count: 0, [])
        fixture.session.bridge.queueItemEaten(FormID(Self.ring), by: fixture.key)
        #expect(Self.run(fixture) == ["onobjectequipped", "onequipped", "onitemremoved"])
    }

    /// `self` has no reference in an inventory, but the registrations still work.
    @Test func anObjectFunctionFailsOnAnItemInAnInventory() throws {
        let fixture = try Self.fixture()
        Self.write(fixture, count: 1, [Self.copy(Self.first)])
        _ = Self.run(fixture)
        let ring = try #require(Self.handles(fixture, on: Self.first).first)
        let call = { (name: String) in
            fixture.registry.invoke(PapyrusWorldFixture.methodCall(
                "ObjectReference", name, receiver: ring, arguments: [], returnType: .none
            ))
        }
        guard case .failed(.noNativeObject) = call("GetBaseObject") else {
            Issue.record("an item without a reference answered")
            return
        }
        if case .failed(.noNativeObject) = call("RemoveAllInventoryEventFilters") {
            Issue.record("a registration needs no reference")
        }
    }

    @Test func aLoadStartsTheItemsAnInventoryHolds() throws {
        let fixture = try Self.fixture()
        Self.write(fixture, count: 1, [Self.copy(Self.first)])
        fixture.session.bridge.inventoryEvents.skipInventoryJournal()
        #expect(Self.handles(fixture, on: Self.first).isEmpty)
        fixture.session.bridge.itemScripts.startAll()
        #expect(Self.handles(fixture, on: Self.first).count == 1)
    }

    private static func spawn(_ fixture: Fixture, as key: ReferenceKey) {
        fixture.session.worldState.set(
            ReferenceSpawnState(
                base: FormID(ring), location: cell, worldspace: nil,
                placement: PlacedReference.Placement(position: .zero, rotation: .zero), count: 1
            ),
            for: key, in: cell
        )
    }
}

@MainActor
extension PapyrusWorldItemScriptsTests {
    /// 3 plain rings and 2 numbered ones go in three sets, the plain ones first.
    @Test func aMoveOfSeveralUnitsComesInSets() throws {
        let fixture = try Self.fixture()
        Self.write(fixture, Self.chest, count: 0, [])
        Self.write(fixture, count: 5, [Self.copy(Self.first), Self.copy(Self.second)])
        _ = Self.run(fixture)
        let world = fixture.session.world
        let store = fixture.session.worldState
        let ring = FormID(Self.ring)
        store.set(ReferenceInventoryState(stacks: []), for: fixture.key, in: nil)
        store.set(
            ReferenceInventoryState(stacks: [InventoryStack(item: ring, count: 5)]),
            for: Self.chest, in: nil
        )
        store.set(ItemCopyState(), for: fixture.key, in: nil)
        store.set(
            ItemCopyState(copies: [ring.rawValue: [Self.copy(Self.second), Self.copy(Self.first)]]),
            for: Self.chest, in: nil
        )
        fixture.session.bridge.inventoryEvents.queueInventoryEvents()
        let events = world.eventQueue.map { "\($0.functionName) \($0.target.reference)" }
        let counts = world.eventQueue.filter { $0.functionName == "OnItemRemoved" }
            .map { $0.arguments[1] }
        #expect(counts == [.integer(3), .integer(1), .integer(1)])
        #expect(events.first == "OnItemRemoved \(fixture.key)")
        #expect(world.eventQueue.filter { $0.functionName == "OnContainerChanged" }
            .map(\.target.reference) == [Self.second, Self.first])
    }

    /// A drop names the new reference in the world.
    @Test func aDropNamesTheNewReference() throws {
        let fixture = try Self.fixture()
        Self.write(fixture, count: 1, [])
        _ = Self.run(fixture)
        fixture.session.worldState.set(
            ReferenceInventoryState(stacks: []), for: fixture.key, in: nil
        )
        Self.spawn(fixture, as: Self.second)
        fixture.session.bridge.inventoryEvents.queueInventoryEvents()
        let event = try #require(fixture.session.world.eventQueue
            .first { $0.functionName == "OnItemRemoved" })
        #expect(event.arguments[2] == .object(
            fixture.session.world.objectHandle(for: Self.second)
        ))
    }
}
