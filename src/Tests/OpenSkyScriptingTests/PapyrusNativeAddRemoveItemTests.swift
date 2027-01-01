// What `AddItem` and `RemoveItem` ask of the inventory for each kind of first argument.

import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyInventoryInterface
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
@testable import OpenSkyScriptingInterface
import OpenSkyWorldInterface
import OpenSkyWorldState
import Testing

@MainActor
struct PapyrusNativeAddRemoveItemTests {
    private typealias Fixture = PapyrusNativeReferenceFixture
    private static let listID: UInt32 = 0x0000_0EEE

    @MainActor
    private struct Harness {
        let fixture: Fixture
        let inventory = FakeScriptInventory()
        let menus = FakeMenuBridge()
        let presenter = FakePresenter()

        init() throws {
            fixture = try Fixture.make()
            let bridge = fixture.session.bridge
            bridge.ports.inventory = inventory
            bridge.ports.menus = menus
            bridge.ports.presenter = presenter
            bridge.stores.itemNotices.added = "Added"
            bridge.stores.itemNotices.removed = "Removed"
            menus.names = [Fixture.doorID: "Door Key"]
        }

        func call(_ name: String, _ arguments: [PapyrusValue]) -> PapyrusNativeResult {
            fixture.registry.invoke(PapyrusWorldFixture.methodCall(
                "ObjectReference", name,
                receiver: fixture.session.world.objectHandle(for: .player), arguments: arguments
            ))
        }
    }

    @Test func aBaseFormGoesInWithItsCount() throws {
        let harness = try Harness()
        let door = PapyrusValue.object(harness.fixture.handle(Fixture.doorID))
        harness.inventory.stacks = [InventoryStack(item: FormID(Fixture.doorID), count: 3)]

        #expect(harness.call("AddItem", [door, .integer(3)]) == .returned(.none))
        #expect(harness.call("RemoveItem", [door, .integer(2), .boolean(true)])
            == .returned(.none))
        let form = ScriptItemSource.form(FormID(Fixture.doorID))
        #expect(harness.inventory.calls == [
            .init(source: form, count: 3, holder: .player, other: nil),
            .init(source: form, count: 2, holder: .player, other: nil)
        ])
        // The second call is silent.
        #expect(harness.presenter.notifications == ["Door Key (3) Added"])
    }

    @Test func aPlacedReferenceIsNamedAsOne() throws {
        let harness = try Harness()
        let lever = PapyrusValue.object(harness.fixture.receiver)
        let source = ScriptItemSource.reference(harness.fixture.key)
        harness.inventory.stacks = [InventoryStack(item: FormID(Fixture.doorID), count: 5)]

        #expect(harness.call("AddItem", [lever, .integer(3)]) == .returned(.none))
        #expect(harness.call("RemoveItem", [lever, .integer(1), .boolean(false), lever])
            == .returned(.none))
        #expect(harness.inventory.calls.map(\.source) == [source, source])
        #expect(harness.inventory.calls.last?.other == harness.fixture.key)
        #expect(harness.presenter.notifications == ["Door Key (5) Added", "Door Key (5) Removed"])
    }

    /// A reference made in play counts too, and so does one whose cell is not loaded.
    @Test func generatedAndUnloadedReferencesAreReferences() throws {
        let harness = try Harness()
        let session = harness.fixture.session
        let far = Fixture.key(Fixture.doorID)
        #expect(session.bridge.isPlacedReference(.generated(4)))
        #expect(!session.bridge.isPlacedReference(far))
        let entry = try PapyrusWorldFixture.referenceEntry(objectID: Fixture.doorID, scripts: [])
        session.references.pluginPlacements[far] = PluginPlacement(
            entry: entry, home: PapyrusWorldFixture.cell
        )
        #expect(session.bridge.isPlacedReference(far))
    }

    /// The null entry is left out.
    @Test func aFormListGoesInAsItsForms() throws {
        let harness = try Harness()
        let file = try KeywordFixture.plugin(formLists: [FormListFixture.recordBytes(
            formID: Self.listID, entries: [Fixture.doorID, 0, Fixture.keywordID]
        )])
        harness.fixture.session.bridge.stores.formListStore = FormListStore(
            plugins: [("Skyrim.esm", file)]
        )
        let list = PapyrusValue.object(harness.fixture.handle(Self.listID))
        #expect(harness.call("AddItem", [list, .integer(2)]) == .returned(.none))
        #expect(harness.inventory.calls.map(\.source) == [
            .list([FormID(Fixture.doorID), FormID(Fixture.keywordID)])
        ])
    }

    @Test func noneAndARefusalFail() throws {
        let harness = try Harness()
        let door = PapyrusValue.object(harness.fixture.handle(Fixture.doorID))
        for name in ["AddItem", "RemoveItem"] {
            #expect(PapyrusWorldFixture.isInvalidArguments(harness.call(name, [.none])))
            #expect(harness.inventory.calls.isEmpty)
        }
        harness.inventory.stacks = nil
        #expect(PapyrusWorldFixture.isInvalidArguments(harness.call("AddItem", [door])))
        #expect(PapyrusWorldFixture.isInvalidArguments(harness.call("RemoveItem", [door])))
        #expect(harness.presenter.notifications.isEmpty)
    }
}

/// Records the item calls and answers them with `stacks`.
final class FakeScriptInventory: PapyrusInventoryBridge {
    struct Call: Equatable {
        let source: ScriptItemSource
        let count: Int32
        let holder: ReferenceKey
        let other: ReferenceKey?
    }

    var stacks: [InventoryStack]? = []
    var held: Int32?
    var calls: [Call] = []

    func addItem(
        _ source: ScriptItemSource, count: Int32, to holder: ReferenceKey
    ) -> [InventoryStack]? {
        calls.append(Call(source: source, count: count, holder: holder, other: nil))
        return stacks
    }

    func removeItem(
        _ source: ScriptItemSource, count: Int32, from holder: ReferenceKey,
        to other: ReferenceKey?
    ) -> [InventoryStack]? {
        calls.append(Call(source: source, count: count, holder: holder, other: other))
        return stacks
    }

    func removeAllItems(
        from _: ReferenceKey, to _: ReferenceKey?, keepOwnership _: Bool
    ) -> Bool {
        false
    }

    func dropItem(_: FormID, count _: Int32, from _: ReferenceKey) -> ReferenceKey? {
        nil
    }

    func itemCount(_: FormID, in _: ReferenceKey) -> Int32? {
        held
    }

    func equipItem(_: FormID, on _: ReferenceKey, preventRemoval _: Bool) -> Bool {
        false
    }

    func unequipItem(_: FormID, on _: ReferenceKey) -> Bool {
        false
    }

    func setOutfit(_: FormID, on _: ReferenceKey) -> Bool {
        false
    }

    func setSleepOutfit(_: FormID, on _: ReferenceKey) -> Bool {
        false
    }

    func isEquipped(_: FormID, on _: ReferenceKey) -> Bool? {
        nil
    }

    func equippedWeapon(on _: ReferenceKey, leftHand _: Bool) -> FormID?? {
        nil
    }

    func equippedShield(on _: ReferenceKey) -> FormID?? {
        nil
    }

    func unequipAll(on _: ReferenceKey) -> Bool {
        false
    }

    func unequipSlot(_: Int32, on _: ReferenceKey) -> Bool {
        false
    }

    func goldValue(of _: FormID) -> Int32? {
        nil
    }

    func apparatusQuality(of _: FormID) -> Int32? {
        nil
    }

    func setApparatusQuality(_: Int32, of _: FormID) -> Bool {
        false
    }

    func baselineInventory(of _: ReferenceKey) -> ReferenceInventoryState? {
        nil
    }

    func addScriptsToItems(of _: ReferenceKey) -> Bool {
        false
    }
}
