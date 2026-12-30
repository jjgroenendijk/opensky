// The clock of an encounter zone, and what a reset takes out of the world
// (docs/skyrim/world/cell-reset.md).

import OpenSkyActorsInterface
import OpenSkyCells
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
@testable import OpenSkyWorld
@testable import OpenSkyWorldState
import Testing

@MainActor
final class CellResetZoneTests {
    private typealias Fixture = CellResetCoordinatorTests
    private static let hall = CellSceneLocation.interior(FormID(0x0001_6000))
    private static let crypt = CellSceneLocation.interior(FormID(0x0001_6001))
    private static let zone = CellResetZone(key: Fixture.key(0x900))
    private static let otherZone = CellResetZone(key: Fixture.key(0x901))

    private let store = WorldStateStore()
    private var hour = 0.0
    private var queries = CellResetQueries()

    private func coordinator() -> CellResetCoordinator {
        CellResetCoordinator(store: store, queries: queries) { [unowned self] in
            GameClock(totalGameSeconds: hour * GameClock.secondsPerHour)
        }
    }

    private func delete(_ objectID: UInt32, in cell: CellSceneLocation) {
        store.set(ReferenceDeletionState.deleted, for: Fixture.key(objectID), in: cell)
    }

    private func kill(_ objectID: UInt32, in cell: CellSceneLocation = hall) {
        store.set(ActorDeathState(isDead: true), for: Fixture.key(objectID), in: cell)
    }

    private func isDeleted(_ objectID: UInt32) -> Bool {
        store.component(ReferenceDeletionState.self, for: Fixture.key(objectID)) == .deleted
    }

    /// The room was left at hour 100 and the dungeon at hour 120.
    @Test(arguments: [(350.0, false), (361.0, true)])
    func theRoomsOfADungeonResetByTheHourOfTheDungeon(back: Double, resets: Bool) throws {
        queries.zone = { _ in Self.zone }
        let reset = coordinator()
        let hall = try Fixture.scene([Fixture.reference(0x10)], at: Self.hall)
        let crypt = try Fixture.scene([Fixture.reference(0x11)], at: Self.crypt)
        reset.cellAttached(hall)
        reset.cellAttached(crypt)
        delete(0x10, in: Self.hall)
        delete(0x11, in: Self.crypt)
        hour = 100
        reset.cellDetached(Self.hall)
        hour = 120
        reset.cellDetached(Self.crypt)
        #expect(reset.ledger.zoneDepartures == [Self.zone.key: 120])
        hour = back
        #expect(reset.cellAttached(crypt) == (resets ? [Fixture.key(0x11)] : []))
        hour = back + 1
        #expect(reset.cellAttached(hall) == (resets ? [Fixture.key(0x10)] : []))
    }

    @Test func aClearedZoneWaitsLongerAndForcingMakesItDue() throws {
        queries.zone = { _ in CellResetZone(key: Self.zone.key, isCleared: true) }
        let reset = coordinator()
        let scene = try Fixture.scene([Fixture.reference(0x10)], at: Self.hall)
        reset.cellAttached(scene)
        delete(0x10, in: Self.hall)
        reset.cellDetached(Self.hall)
        hour = 700
        #expect(reset.cellAttached(scene).isEmpty)
        reset.cellDetached(Self.hall)
        reset.makeAllDue()
        #expect(reset.cellAttached(scene) == [Fixture.key(0x10)])
    }

    @Test func aReferenceFollowsItsOwnZone() throws {
        queries.ownZone = {
            switch $0.key {
            case Fixture.key(0x11): .zone(Self.otherZone)
            case Fixture.key(0x12): .noZone
            default: .sameAsCell
            }
        }
        queries.zone = { _ in CellResetZone(key: Self.zone.key, neverResets: true) }
        let reset = coordinator()
        let ids: [UInt32] = [0x10, 0x11, 0x12]
        let scene = try Fixture.scene(ids.map { try Fixture.reference($0) }, at: Self.hall)
        reset.cellAttached(scene)
        for id in ids {
            delete(id, in: Self.hall)
        }
        reset.cellDetached(Self.hall)
        hour = 241
        #expect(reset.cellAttached(scene) == [Fixture.key(0x12)])
        reset.cellDetached(Self.hall)
        var ledger = reset.ledger
        ledger.zoneResets[Self.otherZone.key] = 242
        store.set(ledger, for: .player)
        hour = 243
        #expect(reset.cellAttached(scene) == [Fixture.key(0x11)])
    }

    // MARK: - Bodies

    /// 0x11 is a quest object, 0x12 starts dead, 0x13 starts disabled, and 0x14 lives.
    @Test(arguments: [24.0, 25, 241])
    func aBodyThatDoesNotRespawnIsRemoved(hoursAway: Double) throws {
        queries.respawns = { _ in false }
        queries.isKeptByQuest = { $0.key == Fixture.key(0x11) }
        let reset = coordinator()
        let scene = try Fixture.scene([
            Fixture.actor(0x10), Fixture.actor(0x11), Fixture.actor(0x12, startsDead: true),
            Fixture.actor(0x13, startsDisabled: true), Fixture.actor(0x14)
        ], at: Self.hall)
        reset.cellAttached(scene)
        for id in [UInt32(0x10), 0x11, 0x12, 0x13] {
            kill(id)
        }
        reset.cellDetached(Self.hall)
        hour = hoursAway
        #expect(reset.cellAttached(scene).isEmpty)
        let goes = hoursAway > 24
        #expect(reset.takeRemoved() == (goes ? [Fixture.key(0x10)] : []))
        #expect(isDeleted(0x10) == goes)
        #expect(![0x11, 0x12, 0x13, 0x14].contains(where: isDeleted))
        #expect(reset.takeRemoved().isEmpty)
    }

    /// Its body goes after a day, and it is back once the cell is due.
    @Test func aRespawningActorLosesItsBodyFirst() throws {
        let reset = coordinator()
        let scene = try Fixture.scene([Fixture.actor(0x10)], at: Self.hall)
        reset.cellAttached(scene)
        kill(0x10)
        reset.cellDetached(Self.hall)
        hour = 25
        #expect(reset.cellAttached(scene).isEmpty)
        #expect(isDeleted(0x10))
        reset.cellDetached(Self.hall)
        hour = 300
        #expect(reset.cellAttached(scene) == [Fixture.key(0x10)])
        #expect(!isDeleted(0x10))
        #expect(store.component(ActorDeathState.self, for: Fixture.key(0x10)) == nil)
    }

    /// The actor of the hall lies dead in the crypt, where the player still is or left later.
    @Test func aBodyInAnotherCellCountsByThatCell() throws {
        queries.respawns = { _ in false }
        let reset = coordinator()
        let hall = try Fixture.scene([Fixture.actor(0x10)], at: Self.hall)
        reset.cellAttached(hall)
        reset.cellAttached(Fixture.scene([], at: Self.crypt))
        kill(0x10, in: Self.crypt)
        store.set(ReferenceRelocation(location: Self.crypt), for: Fixture.key(0x10), in: Self.crypt)
        reset.cellDetached(Self.hall)
        hour = 30
        reset.cellAttached(hall)
        #expect(!isDeleted(0x10))
        reset.cellDetached(Self.crypt)
        reset.cellDetached(Self.hall)
        hour = 50
        reset.cellAttached(hall)
        #expect(!isDeleted(0x10))
        reset.cellDetached(Self.hall)
        hour = 55
        reset.cellAttached(hall)
        #expect(isDeleted(0x10))
    }

    // MARK: - References made at runtime

    @Test func onlyAScriptResetDeletesWhatWasMadeAtRuntime() throws {
        queries.isKeptByQuest = { $0.key == Fixture.key(0x11) }
        let reset = coordinator()
        let scene = try Fixture.scene(
            [Fixture.reference(0x10), Fixture.reference(0x11)], at: Self.hall
        )
        reset.cellAttached(scene)
        for id in [UInt32(0x10), 0x11] {
            store.set(ReferenceSpawnState(
                base: FormID(0x0F), location: Self.hall,
                placement: PlacedReference.Placement(position: .zero, rotation: .zero)
            ), for: Fixture.key(id), in: Self.hall)
        }
        reset.cellDetached(Self.hall)
        hour = 1000
        reset.cellAttached(scene)
        #expect(reset.takeRemoved().isEmpty)
        reset.cellDetached(Self.hall)
        reset.flagForReset(FormID(0x0001_6000))
        #expect(reset.cellAttached(scene).isEmpty)
        #expect(reset.takeRemoved() == [Fixture.key(0x10)])
        #expect(store.delta(for: Fixture.key(0x10)) == nil)
        #expect(store.delta(for: Fixture.key(0x11)) != nil)
    }
}
