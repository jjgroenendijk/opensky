// A cell's lock list at work on the world state (docs/skyrim/world/locks.md#cell-lock-lists).

import Foundation
@testable import OpenSkyAIAdapters
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyScriptingInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import Testing

@MainActor
struct CellLockListsTests {
    private static let shop = FormID(0x1234)
    private static let street = FormID(0x1235)
    private static let keeper = FormID(0x500)
    private static let guild = FormID(0x700)
    private static let actor = ReferenceKey.plugin(name: "test.esm", objectID: 0x900)

    private let worldState = FakeWorldStateStorePort()
    private let streamer = FakeCellStreamerPort()
    private let bridge = FakePapyrusWorldStateBridgePort()

    private static func key(_ objectID: UInt32) -> ReferenceKey {
        .plugin(name: "test.esm", objectID: objectID)
    }

    private static func u32(_ value: UInt32) -> Data {
        Data((0 ..< 4).map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) })
    }

    /// A 20-byte `XLOC` at `level`, with no key.
    private static func lock(_ level: UInt8) -> Data {
        ESMFixture.field("XLOC", Data([level, 0, 0, 0]) + u32(0) + Data(repeating: 0, count: 12))
    }

    private static func door(
        _ formID: UInt32, owner: FormID? = nil, rank: UInt32? = nil,
        teleport: TeleportFixture? = nil, fixtures: CellSceneFixture
    ) -> Data {
        var fields = lock(25)
        if let owner {
            fields += ESMFixture.field("XOWN", u32(owner.rawValue))
        }
        if let rank {
            fields += ESMFixture.field("XRNK", u32(rank))
        }
        return fixtures.refrRecord(
            formID: formID, base: 0x100, teleport: teleport, extraFields: fields
        )
    }

    private func installLookup() throws {
        let fixtures = try CellSceneFixture()
        let shopRefs = Self.door(
            0x210, owner: Self.keeper,
            teleport: TeleportFixture(door: 0x211, position: .zero, rotation: .zero),
            fixtures: fixtures
        )
            + Self.door(0x212, owner: Self.guild, rank: 2, fixtures: fixtures)
            + Self.door(0x213, fixtures: fixtures)
        let cells = fixtures.interiorCellGroup(
            formID: Self.shop.rawValue, refs: shopRefs,
            cellFields: ESMFixture.field("XILL", Self.u32(Self.keeper.rawValue))
        ) + fixtures.interiorCellGroup(
            formID: Self.street.rawValue, refs: Self.door(0x211, fixtures: fixtures)
        )
        let file = try ESMFile(
            data: ESMFixture.tes4(masters: [])
                + ESMFixture.topGroup(
                    "NPC_", contents: ESMFixture.record("NPC_", formID: 0x500, data: Data())
                )
                + ESMFixture.topGroup("CELL", contents: cells)
        )
        streamer.placedRecords = PlacedRecordLookup(
            index: LoadOrderRecordIndex(plugins: [("Test.esm", file)])
        )
        worldState.componentResult = ReferenceLockState(isLocked: false, level: 25, key: nil)
    }

    private var lists: CellLockLists {
        CellLockLists(worldState: worldState, streamer: streamer, bridge: bridge)
    }

    private var lockedKeys: [ReferenceKey] {
        worldState.setCalls.compactMap { call in
            (call.component as? ReferenceLockState)?.isLocked == true ? call.key : nil
        }
    }

    @Test func theKeeperLeavingLocksItsDoorAndTheLinkedDoor() throws {
        try installLookup()
        bridge.referenceKeyResult = Self.key(0x211)
        bridge.gameNativesValue = PapyrusGameNatives()
        streamer.cellLocationResult = .interior(Self.street)
        lists.actorLeft(
            (Self.actor, Self.keeper), cell: Self.shop,
            doors: [Self.key(0x210), Self.key(0x213)], staying: []
        )
        #expect(lockedKeys == [Self.key(0x210), Self.key(0x211)])
        #expect(bridge.gameNativesValue?.ownerLocks == [
            PapyrusOwnerLock(reference: Self.key(0x210), isLocked: true)
        ], "the owner's lock closes the shop")
        #expect(worldState.setCalls.map(\.cell) == [.interior(Self.shop), .interior(Self.street)])
    }

    @Test func aListedActorWhoStaysKeepsTheDoorsOpen() throws {
        try installLookup()
        lists.actorLeft(
            (Self.actor, Self.keeper), cell: Self.shop, doors: [Self.key(0x210)],
            staying: [Self.keeper]
        )
        #expect(worldState.setCalls.isEmpty)
    }

    @Test func aFactionDoorLocksOnlyAtTheRankItAsks() throws {
        try installLookup()
        bridge.referenceKeyResult = Self.key(0x700)
        bridge.factionRankResult = .some(1)
        lists.actorLeft(
            (Self.actor, Self.keeper), cell: Self.shop, doors: [Self.key(0x212)], staying: []
        )
        #expect(worldState.setCalls.isEmpty, "rank 1 is below the door's rank 2")
        bridge.factionRankResult = .some(2)
        lists.actorLeft(
            (Self.actor, Self.keeper), cell: Self.shop, doors: [Self.key(0x212)], staying: []
        )
        #expect(lockedKeys == [Self.key(0x212)])
    }

    @Test func noLookupLocksNothing() {
        lists.actorLeft(
            (Self.actor, Self.keeper), cell: Self.shop, doors: [Self.key(0x210)], staying: []
        )
        #expect(worldState.setCalls.isEmpty)
    }

    @Test func anInteriorWithAListLocksItsLocksWhenItLoads() throws {
        try installLookup()
        let record = try ESMFixture.parseRecord(
            Self.door(0x213, fixtures: CellSceneFixture())
        )
        let entry = try RuntimeReferenceEntry(
            key: Self.key(0x213), formID: FormID(0x213), isPersistent: false,
            record: .reference(PlacedReference(record: record))
        )
        let scene = FakeCellScenePort()
        scene.location = .interior(Self.shop)
        scene.referencesValue = RuntimeReferenceIndex(entries: [entry])
        scene.interactions = [
            FormID(0x213): PlacedInteraction(
                reference: FormID(0x213), base: FormID(0x100), position: .zero, name: "Door",
                action: .open, actionLabel: "Open", sounds: nil,
                lock: LockData(level: .novice, key: nil)
            )
        ]
        lists.lockOnLoad(scene)
        #expect(lockedKeys == [Self.key(0x213)])
        worldState.setCalls.removeAll()
        scene.location = .interior(Self.street)
        lists.lockOnLoad(scene)
        #expect(worldState.setCalls.isEmpty, "a cell with no list keeps its locks")
    }
}
