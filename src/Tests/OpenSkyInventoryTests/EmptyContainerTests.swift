// When the prompt of a container or a corpse says Empty
// (docs/skyrim/ui/hud.md#an-empty-container).

import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyInventory
@testable import OpenSkyInventoryInterface
@testable import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct EmptyContainerTests {
    private typealias Fixture = InventoryBaselineFixture
    private typealias Items = WorldItemRuntimeTests
    private static let place = FormID(0x0000_0720)

    /// One reference of `base` under the crosshair, in its own session.
    @MainActor
    private struct Rig {
        let coordinator: InventoryCoordinator
        let references: FakeWorldReferences
        let interaction: PlacedInteraction
        let entry: RuntimeReferenceEntry

        var detail: String? {
            coordinator.craftingBench.labelled(interaction).promptDetail
        }
    }

    private static func rig(_ base: FormID, isCorpse: Bool = false) throws -> Rig {
        let entry = Items.entry(formID: place, base: base)
        let items = try Items.harness(entries: [entry])
        var interaction = Items.interaction(reference: place, base: base, action: .search)
        interaction.isCorpse = isCorpse
        return Rig(
            coordinator: InventoryCoordinator(
                world: InventoryCoordinatorTests.FakeWorld(), lockWorld: FakeLockWorld(),
                data: InventorySessionData(items: items.runtime)
            ),
            references: items.references, interaction: interaction, entry: entry
        )
    }

    /// The prompt rolls no levelled list: a chest with only a list is not empty.
    @Test func anUntouchedContainerAnswersFromItsRecord() throws {
        #expect(try Self.rig(Fixture.emptyChest).detail == "Empty")
        #expect(try Self.rig(Fixture.chest).detail == nil)
        #expect(try Self.rig(Fixture.leveledChest).detail == nil)
    }

    /// An item without a name is one the player could not see.
    @Test func aTouchedContainerCountsOnlyItemsWithAName() throws {
        let rig = try Self.rig(Fixture.emptyChest)
        let inventory = try #require(rig.coordinator.runtime?.inventory)
        let holder = try #require(rig.coordinator.containerTrade.containerHolder(
            for: rig.interaction
        ))
        try inventory.add(Fixture.lockpick, count: 1, to: holder)
        #expect(rig.detail == "Empty")
        try inventory.add(Fixture.namedGem, count: 1, to: holder)
        #expect(rig.detail == nil)
        try inventory.remove(Fixture.namedGem, count: 1, from: holder)
        #expect(rig.detail == "Empty")
        withExtendedLifetime(rig) {}
    }

    /// The weapon that fell from its hand counts as the body's while it lies in the world.
    @Test func aCorpseIsNotEmptyWhileItsWeaponLiesThere() throws {
        let rig = try Self.rig(Fixture.outfitlessActor, isCorpse: true)
        #expect(rig.detail == "Empty")
        rig.coordinator.droppedWeapons[rig.entry.key] = rig.entry.key
        #expect(rig.detail == nil)
        rig.coordinator.droppedWeapons[rig.entry.key] = .generated(77)
        #expect(rig.detail == "Empty", "someone took the weapon")
    }
}
