// Take, drop, and container tests on a real `WorldStateStore` and
// `InventoryRuntime`, with `FakeWorldReferences` in place of `CellStreamer`.
// `GameSessionScopeFactories.makeInventory` builds the same object the app uses.

import Foundation
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyInventory
@testable import OpenSkyInventoryInterface
@testable import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import simd
import Testing

@MainActor
struct WorldItemRuntimeTests {
    private typealias Fixture = InventoryBaselineFixture

    static let cell = CellSceneLocation.exterior(CellCoordinate(x: 3, y: -4))
    static let looseItem = FormID(0x0000_0700)
    static let chestReference = FormID(0x0000_0710)

    /// A store, an item runtime and the reference index behind it. The index is
    /// returned because `WorldItemRuntime.references` is weak: dropping it
    /// would make every lookup answer nil halfway through a test.
    struct Harness {
        let store: WorldStateStore
        let runtime: WorldItemRuntime
        let references: FakeWorldReferences
    }

    /// One placed reference with no plugin record behind it. The spawn
    /// initializer is reused as a synthetic REFR constructor: it produces
    /// exactly a base, a placement and a stack count, which is all a take
    /// needs, and it keeps the fixture free of hand-assembled record bytes.
    private static func placedReference(
        formID: FormID,
        base: FormID,
        count: Int32 = 1,
        position: SIMD3<Float> = .zero
    ) -> PlacedReference {
        PlacedReference(
            spawn: ReferenceSpawnState(
                base: base,
                location: cell,
                placement: PlacedReference.Placement(position: position, rotation: .zero),
                count: count
            ),
            formID: formID
        )
    }

    static func entry(
        formID: FormID,
        base: FormID,
        count: Int32 = 1
    ) -> RuntimeReferenceEntry {
        RuntimeReferenceEntry(
            key: .plugin(name: "skyrim.esm", objectID: formID.objectID),
            formID: formID,
            isPersistent: false,
            record: .reference(placedReference(formID: formID, base: base, count: count))
        )
    }

    static func interaction(
        reference: FormID,
        base: FormID,
        action: InteractionAction
    ) -> PlacedInteraction {
        PlacedInteraction(
            reference: reference,
            base: base,
            position: .zero,
            name: "Fixture",
            action: action,
            actionLabel: action.defaultLabel,
            sounds: nil
        )
    }

    static func harness(entries: [RuntimeReferenceEntry]) throws -> Harness {
        let store = WorldStateStore()
        let references = FakeWorldReferences(entries: entries, cell: cell)
        return try Harness(
            store: store,
            runtime: WorldItemRuntime(
                inventory: InventoryRuntime(store: store, baselines: Fixture.resolver()),
                references: references
            ),
            references: references
        )
    }

    /// The default fixture: one loose stack of three lockpicks and one chest.
    static func standardHarness() throws -> Harness {
        try harness(entries: [
            entry(formID: looseItem, base: Fixture.lockpick, count: 3),
            entry(formID: chestReference, base: Fixture.chest)
        ])
    }

    @Test func anItemsWeightComesFromItsRecord() throws {
        let harness = try Self.standardHarness()

        #expect(harness.runtime.weight(of: Fixture.lockpick) == 0)
        #expect(harness.runtime.weight(of: FormID(0x00AB_CDEF)) == nil)
    }

    /// The prompt of a load door that stands open still says "Open".
    @Test func onlyAnOrdinaryDoorAsksToBeClosed() throws {
        let entries = try [0x20, 0x21].map { (id: UInt32) in
            let teleport = id == 0x21 ? ESMFixture.field("XTEL", Data(count: 32)) : Data()
            let reference = try PlacedReference(record: ESMFixture.parseRecord(ESMFixture.record(
                "REFR", formID: id,
                data: ESMFixture.field("NAME", Data([0, 7, 0, 0]))
                    + ESMFixture.field("DATA", Data(count: 24)) + teleport
            )))
            return RuntimeReferenceEntry(
                key: .plugin(name: "skyrim.esm", objectID: id), formID: FormID(id),
                isPersistent: false, record: .reference(reference)
            )
        }
        let harness = try Self.harness(entries: entries)
        for entry in entries {
            harness.store.set(ReferenceActivationState(isOpen: true), for: entry.key)
        }
        let open = entries.map { entry in
            harness.runtime.isOpen(Self.interaction(
                reference: entry.formID, base: FormID(0x700), action: .open
            ))
        }
        #expect(open == [true, false])
    }

    // MARK: - Take

    @Test func takeMovesTheWholeStackAndDeletesTheReference() throws {
        let harness = try Self.standardHarness()
        let target = Self.interaction(
            reference: Self.looseItem, base: Fixture.lockpick, action: .take
        )
        let outcome = try harness.runtime.take(target)

        #expect(outcome.count == 3)
        #expect(outcome.item == Fixture.lockpick)
        #expect(harness.runtime.inventory.count(of: Fixture.lockpick, in: .player) == 3)
        let key = ReferenceKey.plugin(name: "skyrim.esm", objectID: Self.looseItem.objectID)
        #expect(harness.store.component(ReferenceDeletionState.self, for: key)?.isDeleted == true)
        // The deletion is attributed to the cell the reference was resident in,
        // so exactly that cell rebuilds rather than every resident one.
        #expect(harness.store.dirtyCount(in: Self.cell) == 1)
    }

    /// A reference with no XCNT is one item, not zero and not nil.
    @Test func takeWithoutAnExplicitCountMovesOne() throws {
        let harness = try Self.harness(entries: [
            RuntimeReferenceEntry(
                key: .plugin(name: "skyrim.esm", objectID: Self.looseItem.objectID),
                formID: Self.looseItem,
                isPersistent: false,
                record: .reference(Self.placedReference(
                    formID: Self.looseItem, base: Fixture.sword
                ))
            )
        ])
        let outcome = try harness.runtime.take(
            Self.interaction(reference: Self.looseItem, base: Fixture.sword, action: .take)
        )
        #expect(outcome.count == 1)
    }

    @Test func takeRefusesAnInteractionThatIsNotAnItem() throws {
        let harness = try Self.standardHarness()
        #expect(throws: WorldItemError.notTakeable(Self.chestReference)) {
            try harness.runtime.take(
                Self.interaction(
                    reference: Self.chestReference, base: Fixture.chest, action: .search
                )
            )
        }
        #expect(harness.store.dirtyCount == 0)
    }

    /// A reference no resident cell knows about has no identity to record
    /// against, so the take fails and the player gains nothing.
    @Test func takeOfAnUnknownReferenceWritesNothing() throws {
        let harness = try Self.standardHarness()
        let ghost = FormID(0x0000_09FF)
        #expect(throws: WorldItemError.unknownReference(ghost)) {
            try harness.runtime.take(
                Self.interaction(reference: ghost, base: Fixture.lockpick, action: .take)
            )
        }
        #expect(harness.store.dirtyCount == 0)
        #expect(harness.runtime.inventory.inventory(of: .player).isEmpty)
    }

    // MARK: - Drop

    @Test func dropRemovesFromTheInventoryAndSpawnsAReference() throws {
        let harness = try Self.standardHarness()
        try harness.runtime.take(
            Self.interaction(reference: Self.looseItem, base: Fixture.lockpick, action: .take)
        )
        let key = try harness.runtime.drop(
            Fixture.lockpick,
            count: 2,
            at: DropPlacement(location: Self.cell, position: SIMD3(10, 20, 30))
        )

        #expect(harness.runtime.inventory.count(of: Fixture.lockpick, in: .player) == 1)
        let spawn = try #require(harness.store.component(ReferenceSpawnState.self, for: key))
        #expect(spawn.base == Fixture.lockpick)
        #expect(spawn.count == 2)
        #expect(spawn.location == Self.cell)
        #expect(spawn.placement.position == SIMD3(10, 20, 30))
        // Generated identity, addressable by a synthesized 0xFF-prefixed
        // FormID, which is what lets a cell build place it.
        #expect(key == .generated(1))
        #expect(SpawnedReferenceIdentity.formID(for: key) == FormID(0xFF00_0001))
    }

    /// Dropping more than the player carries is all-or-nothing: no state is
    /// written and no generated key is burned, so the allocator does not drift.
    @Test func dropOfMoreThanCarriedWritesNothingAndAllocatesNoKey() throws {
        let harness = try Self.standardHarness()
        #expect(throws: (any Error).self) {
            try harness.runtime.drop(
                Fixture.lockpick,
                count: 1,
                at: DropPlacement(location: Self.cell, position: .zero)
            )
        }
        #expect(harness.store.dirtyCount == 0)
        #expect(harness.store.nextGeneratedSequence == 1)
    }

    /// Taking a dropped item back resets its whole delta rather than marking it
    /// deleted, so the store — and every save after it — stops carrying an
    /// object that no longer exists.
    @Test func takingASpawnedReferenceLeavesNoStateBehind() throws {
        let harness = try Self.standardHarness()
        try harness.runtime.take(
            Self.interaction(reference: Self.looseItem, base: Fixture.lockpick, action: .take)
        )
        let key = try harness.runtime.drop(
            Fixture.lockpick,
            count: 3,
            at: DropPlacement(location: Self.cell, position: SIMD3(1, 2, 3))
        )
        let spawnedFormID = try #require(SpawnedReferenceIdentity.formID(for: key))
        harness.references.index = try RuntimeReferenceIndex(entries: [
            RuntimeReferenceEntry(
                key: key,
                formID: spawnedFormID,
                isPersistent: true,
                record: .reference(PlacedReference(
                    spawn: #require(harness.store.component(
                        ReferenceSpawnState.self, for: key
                    )),
                    formID: spawnedFormID
                ))
            )
        ])

        try harness.runtime.take(
            Self.interaction(
                reference: spawnedFormID, base: Fixture.lockpick, action: .take
            )
        )
        #expect(harness.runtime.inventory.count(of: Fixture.lockpick, in: .player) == 3)
        #expect(harness.store.delta(for: key) == nil)
        #expect(harness.store.isDirty(key) == false)
    }

    /// Only the player's drops keep an angle for the next one.
    @Test func onlyThePlayersDropsTurnTheFan() throws {
        let harness = try Self.standardHarness()
        try harness.runtime.take(
            Self.interaction(reference: Self.looseItem, base: Fixture.lockpick, action: .take)
        )
        var placement = DropPlacement(location: Self.cell, position: .zero)
        #expect(harness.runtime.keptDropTurn == nil)
        placement.keptTurn = 0.5
        try harness.runtime.drop(Fixture.lockpick, at: placement)
        #expect(harness.runtime.keptDropTurn == 0.5)
        let other = InventoryHolder(key: .generated(9), owner: .generated)
        try harness.runtime.inventory.add(Fixture.lockpick, count: 1, to: other)
        placement.keptTurn = 0.9
        try harness.runtime.drop(Fixture.lockpick, from: other, at: placement)
        #expect(harness.runtime.keptDropTurn == 0.5)
    }

    /// A stack counts its pieces, and its value is that of one piece.
    @Test func aPlacedStackTellsItsCountAndThePieceValue() throws {
        let harness = try Self.standardHarness()
        let stack = Self.interaction(
            reference: Self.looseItem, base: Fixture.lockpick, action: .take
        )
        #expect(harness.runtime.stackCount(of: stack) == 3)
        #expect(harness.runtime.value(of: stack) == 5)
        let gone = Self.interaction(
            reference: FormID(0x0000_0799), base: Fixture.lockpick, action: .take
        )
        #expect(harness.runtime.stackCount(of: gone) == 1)
        #expect(harness.runtime.value(of: gone) == nil)
    }
}
