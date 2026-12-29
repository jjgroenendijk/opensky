// The weapons that lie near a fighter, what it may open, and how it takes one
// (docs/skyrim/combat/weapon-pickup.md).

import OpenSkyActorPresentation
import OpenSkyBehavior
@testable import OpenSkyCombat
@testable import OpenSkyCombatAdapters
import OpenSkyCombatInterface
import OpenSkyCrimeInterface
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import Testing

@MainActor
struct CombatPickupAdapterTests {
    private typealias Fixture = InventoryBaselineFixture
    private static let fighter = ReferenceKey.generated(1)
    private static let swordID = FormID(0x700)
    private static let chestID = FormID(0x710)
    private static let owner = ReferenceOwner.actor(.plugin(name: "skyrim.esm", objectID: 0x777))

    private let host = CombatHost()
    private let inventory = FakeInventoryRuntimePort()
    private let residents = FakeCellStreamerResidentsPort()
    private let bridge = FakePapyrusWorldStateBridgePort()

    init() throws {
        inventory.baselinesValue = try Fixture.resolver()
        inventory.inventoryResult = .empty
        let items = FakeWorldItemRuntimePort()
        items.inventory = inventory
        host.fakeInventory.runtime = items
        host.fakeStreamer.residents = residents
        host.fakeStreamer.placedRecords = try PlacedRecordLookup(index: LoadOrderRecordIndex(
            plugins: [("skyrim.esm", ESMFile(data: Fixture.pluginBytes()))]
        ))
        residents.inventoryHolderResult = .player
        host.fakeScripts.bridge = bridge
        host.fakeCrime.crimeActorResult = CrimeActor()
        let takes = FakeInventoryFollowerTakesPort()
        takes.fighterTakeResult = InventoryResult(true)
        host.fakeInventory.followerTakes = takes
        host.fakeInventoryWorld.runResult = true
        place(Self.entry(Self.swordID, Fixture.sword))
    }

    private static func entry(_ id: FormID, _ base: FormID) -> RuntimeReferenceEntry {
        RuntimeReferenceEntry(
            key: .plugin(name: "skyrim.esm", objectID: id.objectID), formID: id,
            isPersistent: false,
            record: .reference(PlacedReference(
                spawn: ReferenceSpawnState(
                    base: base, location: .interior(FormID(1)),
                    placement: PlacedReference.Placement(
                        position: SIMD3(100, 0, 0), rotation: .zero
                    ),
                    count: 1
                ),
                formID: id
            ))
        )
    }

    private func place(_ entry: RuntimeReferenceEntry) {
        residents.residentReferenceIndexResult = RuntimeReferenceIndex(entries: [entry])
        host.fakeStreamer.referenceEntryKeyResult = entry
        host.fakeWorldState.resolvedStateResult = ReferenceState(baseline: entry)
    }

    /// A chest with one sword in it.
    private func placeChest() throws {
        place(Self.entry(Self.chestID, Fixture.chest))
        inventory.inventoryResult = try ReferenceInventoryState.empty
            .adding(Fixture.sword, count: 1, owner: Self.fighter)
    }

    private func adapter(race: Race.Flags? = .canPickUpItems) -> CombatPickupAdapter {
        CombatPickupAdapter(game: host, raceFlags: { _ in race }, weaponRule: { _ in .any })
    }

    private func found(within reach: Float = 200) -> [CombatWeaponPlace] {
        adapter().weapons(near: .zero, within: reach, for: Self.fighter)
    }

    private func goal() throws -> CombatPickupGoal {
        try CombatPickupGoal(#require(found().first))
    }

    @Test func onlyARaceThatPicksUpItemsMayLook() {
        #expect(adapter().mayPickUp(Self.fighter))
        #expect(!adapter(race: []).mayPickUp(Self.fighter))
        #expect(!adapter(race: nil).mayPickUp(Self.fighter))
    }

    // MARK: - The search

    @Test func aSwordOnTheGroundIsFoundInReach() throws {
        let place = try #require(found().first)
        #expect(place.item == Fixture.sword)
        #expect(place.isOnGround)
        #expect(place.point == SIMD3(100, 0, 0))
        #expect(place.charge == nil)
        #expect(found(within: 99).isEmpty)
    }

    @Test func aDisabledSwordIsNotThere() {
        host.fakeWorldState.resolvedStateResult?.enableState.isEnabled = false
        #expect(found().isEmpty)
    }

    @Test func anOpenChestShowsItsWeapons() throws {
        try placeChest()
        let place = try #require(found().first)
        #expect(place.item == Fixture.sword)
        #expect(!place.isOnGround)
        inventory.inventoryResult = .empty
        #expect(found().isEmpty)
    }

    /// The lock names the sword as its key, and the fighter's own inventory is the same fake
    /// one, so it holds that key.
    @Test func aLockedChestOpensOnlyForItsOwnerOrAKey() throws {
        try placeChest()
        bridge.lockStateResult = ReferenceLockState(isLocked: true, level: 50, key: nil)
        #expect(found().isEmpty)
        bridge.lockStateResult = ReferenceLockState(isLocked: true, level: 50, key: Fixture.sword)
        #expect(found().count == 1)
        bridge.lockStateResult = ReferenceLockState(isLocked: false, level: 50, key: nil)
        #expect(found().count == 1)
    }

    // MARK: - The take

    @Test func aTakeNeedsTheThingToBeThere() throws {
        let goal = try goal()
        #expect(adapter().isThere(goal))
        #expect(adapter().take(goal, by: Self.fighter, asTeammate: false) == .taken)
        let calls = host.fakeInventory.followerTakes.fighterTakeCalls
        #expect(calls.map(\.item) == [Fixture.sword])
        #expect(calls.map(\.fighter) == [Self.fighter])
        host.fakeStreamer.referenceEntryKeyResult = nil
        #expect(!adapter().isThere(goal))
        #expect(adapter().take(goal, by: Self.fighter, asTeammate: false) == .gone)
    }

    @Test func aLockedChestOfSomebodyElseIsRefused() throws {
        try placeChest()
        let goal = try goal()
        inventory.countResult = 1
        bridge.lockStateResult = ReferenceLockState(isLocked: true, level: 50, key: nil)
        #expect(adapter().take(goal, by: Self.fighter, asTeammate: false) == .taken)
        host.fakeCrime.crimeOwnerResult = Self.owner
        #expect(adapter().take(goal, by: Self.fighter, asTeammate: false) == .refused)
    }

    // MARK: - The clip

    private func report(_ plan: IdlePlaybackPlan?, failure: String? = nil) -> IdleReport {
        IdleReport(
            actor: Self.fighter, source: "fired", trace: [], chosen: nil, plan: plan,
            seconds: 2, failure: failure
        )
    }

    @Test func theClipSaysWhenTheHandCloses() throws {
        let idles = FakeIdlePort()
        host.fakeIdleWorld.idles = idles
        let goal = try goal()
        #expect(adapter().play(goal, by: Self.fighter) == .none)
        var plan = IdlePlaybackPlan(
            event: "PickUpItem", path: .namedClip, clipPath: "pickup.hkx", prop: .none
        )
        idles.fireActionResult = report(plan)
        #expect(adapter().play(goal, by: Self.fighter) == .playing(takesAt: nil, seconds: 2))
        plan.triggers = [BehaviorClipTriggerEvent(name: "PickUp", time: 0.5, fromEnd: false)]
        idles.fireActionResult = report(plan)
        #expect(adapter().play(goal, by: Self.fighter) == .playing(takesAt: 0.5, seconds: 2))
        idles.fireActionResult = report(nil, failure: "loading")
        #expect(adapter().play(goal, by: Self.fighter) == .loading)
        idles.fireActionResult = report(nil, failure: "no idle")
        #expect(adapter().play(goal, by: Self.fighter) == .none)
    }

    @Test func aChestPlaysNoClipButItsOpenSound() throws {
        try placeChest()
        let goal = try goal()
        let director = FakeWorldAudioSoundDirectorPort()
        host.fakeAudio.soundDirector = director
        residents.residentInteractionResult = PlacedInteraction(
            reference: Self.chestID, base: Fixture.chest, position: .zero, name: "Chest",
            action: .search, actionLabel: "Search",
            sounds: ModelBase.Sounds(activation: FormID(0x98), close: nil)
        )
        #expect(adapter().play(goal, by: Self.fighter) == .none)
        #expect(director.playSoundCalls.map(\.formID) == [FormID(0x98)])
    }
}
