// Cell reset (CK wiki "Cell Reset"): a cell the player left long enough ago returns to
// its plugin state on the next visit, apart from what the wiki lists as kept.

import Foundation
import OpenSkyActorsInterface
@testable import OpenSkyCells
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyInventoryInterface
@testable import OpenSkyRendering
@testable import OpenSkyWorld
import OpenSkyWorldFixtures
@testable import OpenSkyWorldState
import Testing

@MainActor
struct CellResetCoordinatorTests {
    private static let cell = CellSceneLocation.interior(FormID(0x0001_6000))
    private let store = WorldStateStore()

    private func coordinator(
        queries: CellResetQueries = CellResetQueries(), hours: @escaping () -> Double
    ) -> CellResetCoordinator {
        CellResetCoordinator(store: store, queries: queries) {
            GameClock(totalGameSeconds: hours() * GameClock.secondsPerHour)
        }
    }

    @Test func aCellLeftLongEnoughResetsItsReferences() throws {
        var now = 1000.0
        let reset = coordinator { now }
        let scene = try Self.scene([Self.reference(0x10), Self.reference(0x11, noRespawn: true)])
        store.set(ReferenceDeletionState.deleted, for: Self.key(0x10), in: Self.cell)
        store.set(ReferenceDeletionState.deleted, for: Self.key(0x11), in: Self.cell)
        store.set(ReferenceEnableState.disabled, for: Self.key(0x10), in: Self.cell)
        reset.cellDetached(Self.cell)
        now += 240.5
        #expect(reset.cellAttached(scene) == [Self.key(0x10)])
        #expect(store.component(ReferenceDeletionState.self, for: Self.key(0x10)) == nil)
        // The enable state and a No Respawn reference are kept.
        #expect(store.component(ReferenceEnableState.self, for: Self.key(0x10)) == .disabled)
        #expect(store.component(ReferenceDeletionState.self, for: Self.key(0x11)) == .deleted)
        #expect(reset.ledger.departures.isEmpty)
    }

    /// Papyrus `Reset`: only a container gets new contents, and what it dropped goes.
    @Test func aScriptResetRefillsOnlyAContainer() throws {
        let scene = try Self.scene([Self.reference(0x10), Self.reference(0x11)])
        let chest = try #require(scene.references.sortedEntries()
            .first { $0.key == Self.key(0x10) })
        let barrel = try #require(
            scene.references.sortedEntries().first { $0.key == Self.key(0x11) }
        )
        var queries = CellResetQueries()
        queries.isContainer = { $0.key == Self.key(0x10) }
        queries.isQuestItem = { $0 == FormID(0x51) }
        let reset = coordinator(queries: queries) { 0 }
        let held = ReferenceInventoryState(stacks: [InventoryStack(item: FormID(0x50), count: 1)])
        for entry in [chest, barrel] {
            store.set(held, for: entry.key, in: Self.cell)
        }
        for (id, base) in [(UInt64(1), UInt32(0x50)), (2, 0x51), (3, 0x50)] {
            var spawn = ReferenceSpawnState(
                base: FormID(base), location: Self.cell,
                placement: PlacedReference.Placement(position: .zero, rotation: .zero), count: 1
            )
            spawn.dropper = id == 3 ? nil : chest.key
            store.set(spawn, for: .generated(id), in: Self.cell)
        }
        reset.resetContents(of: chest)
        reset.resetContents(of: barrel)
        #expect(store.component(ReferenceInventoryState.self, for: chest.key) == nil)
        #expect(store.component(ReferenceInventoryState.self, for: barrel.key) == held)
        let deleted = [1, 2, 3].map { (id: UInt64) in
            store.component(ReferenceDeletionState.self, for: .generated(id)) == .deleted
        }
        #expect(deleted == [true, false, false], "a quest item and the player's drop stay")
    }

    @Test func exactlyTheSetHoursAwayResetNothing() throws {
        var now = 1000.0
        let reset = coordinator { now }
        let scene = try Self.scene([Self.reference(0x10)])
        store.set(ReferenceDeletionState.deleted, for: Self.key(0x10), in: Self.cell)
        reset.cellDetached(Self.cell)
        now += 240
        #expect(reset.cellAttached(scene).isEmpty)
        #expect(store.component(ReferenceDeletionState.self, for: Self.key(0x10)) == .deleted)
        // The departure is used up, so the next visit counts from the next exit.
        #expect(reset.ledger.departures.isEmpty)
    }

    @Test func aClearedLocationWaitsTheLongerTime() throws {
        var now = 1000.0
        var queries = CellResetQueries()
        queries.isCleared = { _ in true }
        let reset = coordinator(queries: queries) { now }
        let scene = try Self.scene([Self.reference(0x10)])
        store.set(ReferenceDeletionState.deleted, for: Self.key(0x10), in: Self.cell)
        reset.cellDetached(Self.cell)
        now += 300
        #expect(reset.cellAttached(scene).isEmpty)
        reset.cellDetached(Self.cell)
        now += 720.5
        #expect(reset.cellAttached(scene) == [Self.key(0x10)])
    }

    @Test func aContainerWithNoQuestItemLosesWhatWasPutInIt() throws {
        var now = 1000.0
        let reset = coordinator { now }
        let scene = try Self.scene([Self.reference(0x10)])
        let held = ReferenceInventoryState(stacks: [InventoryStack(item: FormID(0x0A), count: 1)])
        store.set(held, for: Self.key(0x10), in: Self.cell)
        store.set(ReferenceDeletionState.deleted, for: Self.key(0x10), in: Self.cell)
        reset.cellDetached(Self.cell)
        now += 240.5
        #expect(reset.cellAttached(scene) == [Self.key(0x10)])
        #expect(store.component(ReferenceInventoryState.self, for: Self.key(0x10)) == nil)
        #expect(store.component(ReferenceDeletionState.self, for: Self.key(0x10)) == nil)
    }

    @Test func aReferenceWithAQuestItemKeepsTheInventoryItIsGiven() throws {
        var now = 1000.0
        let gold = ReferenceInventoryState(stacks: [InventoryStack(item: FormID(0x0F), count: 3)])
        var queries = CellResetQueries()
        queries.inventoryWithQuestItem = { $0.key == Self.key(0x10) ? gold : nil }
        let reset = coordinator(queries: queries) { now }
        let scene = try Self.scene([Self.reference(0x10)])
        store.set(ReferenceInventoryState.empty, for: Self.key(0x10), in: Self.cell)
        store.set(ReferenceDeletionState.deleted, for: Self.key(0x10), in: Self.cell)
        reset.cellDetached(Self.cell)
        now += 241
        #expect(reset.cellAttached(scene) == [Self.key(0x10)])
        #expect(store.component(ReferenceInventoryState.self, for: Self.key(0x10)) == gold)
        #expect(store.component(ReferenceDeletionState.self, for: Self.key(0x10)) == nil)
    }

    @Test func aLoadDoorKeepsItsLockState() throws {
        var now = 1000.0
        let reset = coordinator { now }
        let scene = try Self.scene([
            Self.reference(0x10), Self.reference(0x11, destination: 0x20)
        ])
        for objectID in [UInt32(0x10), 0x11] {
            store.set(
                ReferenceLockState(isLocked: false, level: 25, key: nil),
                for: Self.key(objectID),
                in: Self.cell
            )
        }
        reset.cellDetached(Self.cell)
        now += 241
        #expect(reset.cellAttached(scene) == [Self.key(0x10)])
        #expect(store.component(ReferenceLockState.self, for: Self.key(0x10)) == nil)
        #expect(store.component(ReferenceLockState.self, for: Self.key(0x11)) != nil)
    }

    /// `Cell.Reset` resets on the next load even in a never-resets zone, and leaving the
    /// cell before that load keeps the flag.
    @Test func aScriptedResetWinsOverTheZoneAndTheClock() throws {
        var now = 1000.0
        var queries = CellResetQueries()
        queries.zone = { _ in CellResetZone(key: Self.key(0x900), neverResets: true) }
        let reset = coordinator(queries: queries) { now }
        let scene = try Self.scene([Self.reference(0x10)])
        store.set(ReferenceDeletionState.deleted, for: Self.key(0x10), in: Self.cell)
        reset.flagForReset(FormID(0x0001_6000))
        now += 1
        reset.cellDetached(Self.cell)
        #expect(reset.cellAttached(scene) == [Self.key(0x10)])
        #expect(reset.ledger.departures.isEmpty)
    }

    @Test func aNeverResetsZoneAndANonRespawningBaseKeepTheirState() throws {
        var now = 1000.0
        var neverResets = true
        var queries = CellResetQueries()
        queries.zone = { _ in
            CellResetZone(key: Self.key(0x900), neverResets: neverResets)
        }
        queries.respawns = { _ in neverResets }
        let reset = coordinator(queries: queries) { now }
        let scene = try Self.scene([Self.reference(0x10)])
        store.set(ReferenceDeletionState.deleted, for: Self.key(0x10), in: Self.cell)
        reset.cellDetached(Self.cell)
        now += 1000
        #expect(reset.cellAttached(scene).isEmpty)
        neverResets = false
        reset.cellDetached(Self.cell)
        now += 1000
        #expect(reset.cellAttached(scene).isEmpty)
        #expect(store.component(ReferenceDeletionState.self, for: Self.key(0x10)) == .deleted)
    }

    /// A city cell and the cell outside its wall have the same grid coordinates.
    @Test func cellsOfTwoWorldspacesKeepTheirOwnHours() {
        var now = 1000.0
        let reset = coordinator { now }
        let square = CellSceneLocation.exterior(CellCoordinate(x: 5, y: -3))
        func scene(_ cell: UInt32) -> CellScene {
            var scene = CellStreamerFixture.cellScene(location: square)
            scene.cellFormID = FormID(cell)
            return scene
        }
        reset.cellAttached(scene(0x100))
        reset.cellDetached(square)
        now += 10
        reset.cellAttached(scene(0x200))
        reset.cellDetached(square)
        #expect(reset.ledger.departures == [
            .interior(FormID(0x100)): 1000, .interior(FormID(0x200)): 1010
        ])
    }

    @Test func makingResetsDueResetsOnTheNextVisit() throws {
        let reset = coordinator { 1000 }
        let scene = try Self.scene([Self.reference(0x10)])
        store.set(ReferenceDeletionState.deleted, for: Self.key(0x10), in: Self.cell)
        reset.cellDetached(Self.cell)
        #expect(reset.makeAllDue() == 1)
        #expect(reset.cellAttached(scene) == [Self.key(0x10)])
        #expect(reset.readout.contains("1 references"))
    }

    @Test func aResetRegrowsAPlantAndClearsTemperedCopies() throws {
        var now = 1000.0
        let reset = coordinator { now }
        let scene = try Self.scene([Self.reference(0x10)])
        store.set(ReferenceHarvestState.harvested, for: Self.key(0x10), in: Self.cell)
        store.set(ItemCopyState(levels: [0x100: [10]]), for: Self.key(0x10), in: Self.cell)
        reset.cellDetached(Self.cell)
        now += 240.5
        #expect(reset.cellAttached(scene) == [Self.key(0x10)])
        #expect(store.component(ReferenceHarvestState.self, for: Self.key(0x10)) == nil)
        #expect(store.component(ItemCopyState.self, for: Self.key(0x10)) == nil)
    }

    // MARK: - Fixtures

    static func key(_ objectID: UInt32) -> ReferenceKey {
        .plugin(name: "skyrim.esm", objectID: objectID)
    }

    static func reference(
        _ objectID: UInt32, noRespawn: Bool = false, destination: UInt32? = nil
    ) throws -> RuntimeReferenceEntry {
        var name = Data()
        name.appendUInt32(0x100)
        var teleport = Data()
        if let destination {
            var target = Data()
            target.appendUInt32(destination)
            teleport = ESMFixture.field("XTEL", target + Data(count: 28))
        }
        let bytes = ESMFixture.record(
            "REFR",
            formID: objectID,
            flags: noRespawn ? 0x4000_0000 : 0,
            data: ESMFixture.field("NAME", name) + teleport + ESMFixture.field(
                "DATA",
                Data(count: 24)
            )
        )
        let reference = try PlacedReference(record: ESMFixture.parseRecord(bytes))
        return RuntimeReferenceEntry(
            key: key(objectID), formID: FormID(objectID), isPersistent: false,
            record: .reference(reference)
        )
    }

    static func scene(
        _ entries: [RuntimeReferenceEntry], at location: CellSceneLocation = cell
    ) -> CellScene {
        CellScene(
            renderScene: RenderScene(instances: []),
            summary: CellLoadSummary(
                cellName: "test", gridX: 0, gridY: 0,
                totalRefCount: 0, drawnRefCount: 0,
                unsupportedBaseSkipCount: 0, markerSkipCount: 0,
                modelFailureSkipCount: 0, malformedRefSkipCount: 0,
                modelCount: 0, textureCount: 0, missingTextureCount: 0
            ),
            bounds: nil,
            location: location,
            references: RuntimeReferenceIndex(entries: entries)
        )
    }
}

extension CellResetCoordinatorTests {
    static func actor(
        _ objectID: UInt32, startsDead: Bool = false, startsDisabled: Bool = false
    ) throws -> RuntimeReferenceEntry {
        var name = Data()
        name.appendUInt32(0x100)
        let bytes = ESMFixture.record(
            "ACHR", formID: objectID,
            flags: (startsDead ? 0x200 : 0) | (startsDisabled ? 0x800 : 0),
            data: ESMFixture.field("NAME", name) + ESMFixture.field("DATA", Data(count: 24))
        )
        return try RuntimeReferenceEntry(
            key: key(objectID), formID: FormID(objectID), isPersistent: false,
            record: .actor(PlacedActor(record: ESMFixture.parseRecord(bytes)))
        )
    }

    /// A living respawning actor is resurrected too, even with nothing to reset.
    @Test func aResetTellsWhichActorsItResurrected() throws {
        var now = 1000.0
        var queries = CellResetQueries()
        queries.respawns = { $0.key != Self.key(0x12) }
        let reset = coordinator(queries: queries) { now }
        let scene = try Self.scene([
            Self.actor(0x10), Self.actor(0x11), Self.actor(0x12),
            Self.actor(0x13, startsDead: true), Self.reference(0x14)
        ])
        for objectID in [UInt32(0x11), 0x12] {
            store.set(ActorDeathState(isDead: true), for: Self.key(objectID), in: Self.cell)
        }
        reset.cellDetached(Self.cell)
        #expect(reset.cellAttached(scene).isEmpty)
        #expect(reset.takeResurrected().isEmpty, "the cell was not due")
        reset.cellDetached(Self.cell)
        now += 241
        #expect(reset.cellAttached(scene) == [Self.key(0x11)])
        #expect(reset.takeResurrected() == [
            ResurrectedActor(key: Self.key(0x10), wasDead: false),
            ResurrectedActor(key: Self.key(0x11), wasDead: true)
        ])
        #expect(reset.takeResurrected().isEmpty)
    }
}

/// What a leveled roll keeps until its cell resets.
extension CellResetCoordinatorTests {
    /// A leveled roll freezes its level once, and a reset clears it so the next attach
    /// freezes the level of that moment (docs/skyrim/items/leveled-lists.md).
    @Test func aLeveledRollStaysFrozenUntilTheCellResets() throws {
        var now = 1000.0
        let reset = coordinator { now }
        let scene = try Self.scene([Self.reference(0x10), Self.reference(0x11)])
        #expect(freeze(scene, level: 4) == [Self.key(0x10)])
        let base = store.temporaryBase(of: Self.key(0x10), in: Self.cell)
        #expect(store.temporaryBase(of: Self.key(0x10), in: Self.cell) == base)
        #expect(store.actor(withTemporaryBase: base) == Self.key(0x10))
        #expect(freeze(scene, level: 9).isEmpty)
        #expect(store.frozenLeveledRoll(of: Self.key(0x10)) == Self.roll(level: 4))
        #expect(store.frozenLeveledRoll(of: Self.key(0x11)) == nil)
        reset.cellDetached(Self.cell)
        now += 240.5
        #expect(reset.cellAttached(scene) == [Self.key(0x10)])
        #expect(store.actor(withTemporaryBase: base) == nil)
        #expect(store.temporaryBase(of: Self.key(0x10), in: Self.cell) != base)
        #expect(freeze(scene, level: 9) == [Self.key(0x10)])
        #expect(store.frozenLeveledRoll(of: Self.key(0x10)) == Self.roll(level: 9))
    }

    /// A save without the picks gives only the level. The lists then pick at that level, and
    /// the cell does not rebuild for it.
    @Test func aSavedLevelWithoutPicksPicksAtThatLevel() throws {
        let scene = try Self.scene([Self.reference(0x10)])
        store.set(LeveledRollState(playerLevel: 3), for: Self.key(0x10), in: Self.cell)
        #expect(freeze(scene, level: 9).isEmpty)
        #expect(store.frozenLeveledRoll(of: Self.key(0x10)) == Self.roll(level: 3))
    }

    private func freeze(_ scene: CellScene, level: Int) -> [ReferenceKey] {
        LeveledRollFreeze.freeze(scene, in: store) { entry, saved in
            entry.key == Self.key(0x10) ? Self.roll(level: saved ?? level) : nil
        }
    }

    private static func roll(level: Int) -> FrozenLeveledRoll {
        var picks = KeptLeveledPicks()
        picks.keep([], of: FormID(0x200), count: 1)
        return FrozenLeveledRoll(playerLevel: level, picks: picks)
    }
}
