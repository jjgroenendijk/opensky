// A persistent actor wears its far-away model while the camera is far, and loses it
// near. See docs/skyrim/formats/actors.md, the `NPC_` fields.

@testable import OpenSkyActorAdapters
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkySessionTesting
import OpenSkyWorldState
import OpenSkyWorldTesting
import simd
import Testing

@MainActor
struct ActorFarAwayModelStepTests {
    private let host = ActorHost()
    private let step: ActorFarAwayModelStep
    private static let dragon = ReferenceKey.plugin(name: "base.esm", objectID: 0x50)
    private static let armor = FormID(0x30)
    private let actors = [
        CombatActorObservation(key: dragon, feet: SIMD3(0, 2000, 0)),
        CombatActorObservation(key: .player, feet: .zero)
    ]

    init() throws {
        step = ActorFarAwayModelStep(game: host)
        step.models[FormID(0x1000)] = FarAwayModel(armor: Self.armor, distance: 1000)
        let items = host.fakeInventory.scriptItems
        items.scriptEquipItemResult = InventoryResult(true)
        items.scriptRemoveItemResult = InventoryResult(true)
    }

    private func place(persistent: Bool) throws {
        host.fakeStreamer.referenceEntryKeyResult = try RuntimeReferenceEntry(
            key: Self.dragon, formID: FormID(0x50), isPersistent: persistent,
            record: .actor(placedActor())
        )
    }

    @Test func aFarActorPutsTheModelOn() throws {
        try place(persistent: true)
        step.advance(camera: .zero, actors: actors)
        let items = host.fakeInventory.scriptItems
        #expect(items.scriptEquipItemCalls.map(\.item) == [Self.armor])
        #expect(items.scriptEquipItemCalls.map(\.key) == [Self.dragon])
        #expect(items.scriptRemoveItemCalls.isEmpty)
    }

    @Test func aNearActorTakesEveryCopyOut() throws {
        try place(persistent: true)
        let items = host.fakeInventory.scriptItems
        items.scriptItemCountResult = 2
        items.scriptIsEquippedResult = true
        step.advance(camera: SIMD3(0, 1500, 0), actors: actors)
        #expect(items.scriptRemoveItemCalls.count == 1)
        #expect(items.scriptEquipItemCalls.isEmpty)
    }

    @Test func anActorThatIsNotPersistentKeepsItsModel() throws {
        try place(persistent: false)
        step.advance(camera: .zero, actors: actors)
        #expect(host.fakeInventory.scriptItems.scriptEquipItemCalls.isEmpty)
    }

    @Test func aBaseWithoutRecordsHasNoModel() throws {
        try place(persistent: true)
        step.models = [:]
        step.advance(camera: .zero, actors: actors)
        #expect(host.fakeInventory.scriptItems.scriptEquipItemCalls.isEmpty)
        #expect(step.models[FormID(0x1000)] == .some(nil))
    }

    @Test func theAdapterSwitchesNothingWithoutACamera() {
        let adapter = ActorWorldAdapter(game: host)
        adapter.advanceFarAwayModels(camera: nil)
        adapter.advanceFarAwayModels(camera: .zero)
        #expect(host.fakeInventory.scriptItems.scriptEquipItemCalls.isEmpty)
    }
}
