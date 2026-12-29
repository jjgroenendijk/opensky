// A fighter takes a weapon it walked to: what happens to the owner of the weapon, and when the
// player is blamed (docs/skyrim/combat/weapon-pickup.md#owned-weapons).

import Foundation
@testable import OpenSkyCrimeInterface
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyInventory
@testable import OpenSkyInventoryInterface
@testable import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct InventoryFighterTakeTests {
    private typealias Fixture = InventoryBaselineFixture
    private typealias Items = WorldItemRuntimeTests

    private static let fighterID = FormID(0x720)
    private static let fighter = key(fighterID)
    private static let sword = key(Items.looseItem)
    private static let chest = key(Items.chestReference)
    private static let owner = ReferenceOwner.actor(.plugin(name: "skyrim.esm", objectID: 0x777))
    private static let mark = ItemOwner(form: FormID(0x777), rank: nil)

    private let crime = FakeCopyCrime(owners: [:])
    private let store = WorldStateStore()
    private let references: FakeWorldReferences
    private let inventory: InventoryRuntime
    private let coordinator: InventoryCoordinator

    /// A loose sword, a chest with another one, and a fighter that carries nothing.
    init() throws {
        var base = Data()
        base.appendUInt32(Fixture.outfitlessActor.rawValue)
        let actor = try PlacedActor(record: ESMFixture.parseRecord(ESMFixture.record(
            "ACHR", formID: Self.fighterID.rawValue,
            data: ESMFixture.field("NAME", base) + ESMFixture.field("DATA", Data(count: 24))
        )))
        references = FakeWorldReferences(
            entries: [
                Items.entry(formID: Items.looseItem, base: Fixture.sword),
                Items.entry(formID: Items.chestReference, base: Fixture.emptyChest),
                RuntimeReferenceEntry(
                    key: Self.fighter, formID: Self.fighterID, isPersistent: true,
                    record: .actor(actor)
                )
            ],
            cell: Items.cell
        )
        inventory = try InventoryRuntime(store: store, baselines: Fixture.resolver())
        coordinator = InventoryCoordinator(
            world: InventoryCoordinatorTests.FakeWorld(), lockWorld: FakeLockWorld(),
            data: InventorySessionData(items: WorldItemRuntime(
                inventory: inventory, references: references, crime: crime
            ))
        )
        try inventory.add(Fixture.greatsword, count: 1, to: #require(holder(Self.chest)))
    }

    private static func key(_ id: FormID) -> ReferenceKey {
        .plugin(name: "skyrim.esm", objectID: id.objectID)
    }

    private func holder(_ key: ReferenceKey) -> InventoryHolder? {
        coordinator.scriptItems.scriptHolder(key)
    }

    private func take(
        _ item: FormID, from reference: ReferenceKey, asTeammate: Bool = false
    ) -> Bool {
        coordinator.followerTakes.fighterTake(
            item, from: reference, by: Self.fighter, asTeammate: asTeammate
        ).value
    }

    private func owners(of item: FormID) throws -> [ItemOwner] {
        try inventory.copies(of: item, in: #require(holder(Self.fighter))).compactMap(\.owner)
    }

    private func count(of item: FormID, in key: ReferenceKey) throws -> Int32 {
        try inventory.count(of: item, in: #require(holder(key)))
    }

    @Test func aLooseWeaponLeavesTheWorld() throws {
        #expect(take(Fixture.sword, from: Self.sword))
        #expect(try count(of: Fixture.sword, in: Self.fighter) == 1)
        #expect(store.component(ReferenceDeletionState.self, for: Self.sword)?.isDeleted == true)
        #expect(try owners(of: Fixture.sword).isEmpty)
        #expect(crime.thefts.isEmpty)
    }

    /// Nobody reports the fighter, and the weapon still belongs to its owner.
    @Test func anOwnedWeaponKeepsItsOwner() throws {
        crime.placeOwner = Self.owner
        #expect(take(Fixture.sword, from: Self.sword))
        #expect(try owners(of: Fixture.sword) == [Self.mark])
        #expect(take(Fixture.greatsword, from: Self.chest))
        #expect(try owners(of: Fixture.greatsword) == [Self.mark])
        #expect(crime.thefts.isEmpty)
    }

    @Test func aWeaponInAFreeChestHasNoOwnerAfterwards() throws {
        let result = coordinator.followerTakes.fighterTake(
            Fixture.greatsword, from: Self.chest, by: Self.fighter, asTeammate: false
        )
        #expect(result.value)
        #expect(try result.commands == [.equipmentChanged(#require(holder(Self.chest)))])
        #expect(try count(of: Fixture.greatsword, in: Self.chest) == 0)
        #expect(try count(of: Fixture.greatsword, in: Self.fighter) == 1)
        #expect(try owners(of: Fixture.greatsword).isEmpty)
    }

    /// The player gave no order, but a teammate steals in the player's name.
    @Test func aTeammateStealsForThePlayer() throws {
        crime.placeOwner = Self.owner
        #expect(take(Fixture.greatsword, from: Self.chest, asTeammate: true))
        #expect(crime.thefts.map(\.item) == [Fixture.greatsword])
        #expect(try owners(of: Fixture.greatsword).isEmpty)
        #expect(take(Fixture.sword, from: Self.sword, asTeammate: true))
        #expect(try count(of: Fixture.sword, in: Self.fighter) == 1)
    }

    @Test func whatIsNotThereCannotBeTaken() {
        #expect(!take(Fixture.helmet, from: Self.chest))
        #expect(!take(Fixture.sword, from: .generated(0x99)))
        let stranger = coordinator.followerTakes.fighterTake(
            Fixture.sword, from: Self.sword, by: .generated(0x99), asTeammate: false
        )
        #expect(!stranger.value)
        #expect(stranger.commands.isEmpty)
    }
}
