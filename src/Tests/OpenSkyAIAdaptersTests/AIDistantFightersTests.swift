// Which pairs of a fight detection gets for fighters that are not loaded, and what an ambush
// place at a trigger volume holds (docs/skyrim/ai/detection.md).

import OpenSkyActorsInterface
import OpenSkyAIAdapters
import OpenSkyCombatInterface
import OpenSkyEngineTesting
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPerception
import OpenSkyPerceptionInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import simd
import Testing

@MainActor
struct AIDistantFightersTests {
    private static let far = PackageRuntimeFixture.key(0x500)
    private static let near = PackageRuntimeFixture.key(0x501)
    private static let trigger = PackageRuntimeFixture.key(0x210)
    private static let house = CellSceneLocation.interior(FormID(0x900))

    private let host = AIHost()
    private let adapter: AIWorldAdapter
    private let session = FakeGameSessionPort()
    private let loop = FakeCombatLoopRuntimePort()

    init() throws {
        adapter = AIWorldAdapter(game: host, stage: nil)
        session.locomotion.status.feetPosition = SIMD3(0, 400, 0)
        host.gameSession = session
        host.fakeCombat.loop = loop
        host.fakeFactions.hostilityResult = .neutral
        host.fakeStreamer.currentCellLocation = Self.house
        host.fakeStreamer.pluginPlacementResult = try PluginPlacement(
            entry: PackageRuntimeFixture.residentActor(0x500, base: 0x600), home: Self.house
        )
        store(in: Self.house)
        host.fakeActorWorld.combatActorsResult = [
            CombatActorObservation(key: Self.near, feet: SIMD3(300, 0, 0))
        ]
    }

    private func store(in location: CellSceneLocation) {
        host.fakeWorldState.deltaResult = ReferenceStateDelta(components: [
            .relocation: ReferenceRelocation(location: location, worldspace: nil).erased,
            .transform: ReferenceTransformOverride(position: .zero).erased
        ])
    }

    private var pairs: [PerceptionDistantPair] {
        adapter.perceptionWorlds.perceptionDistantPairs()
    }

    @Test func aFightOfLoadedActorsHasNoDistantPair() {
        loop.perceptionGroups = [
            PerceptionGroup(id: 1, members: [Self.near], targets: [.player])
        ]
        #expect(pairs.isEmpty)
    }

    /// The loaded member is looked at the usual way, so only the far one gets pairs.
    @Test func aFarFighterIsPairedWithEachTargetFromItsStoredPlace() {
        loop.perceptionGroups = [
            PerceptionGroup(
                id: 1, members: [Self.far, Self.near], targets: [.player, Self.near]
            )
        ]
        #expect(pairs == [
            PerceptionDistantPair(
                pair: DetectionPairKey(observer: Self.far, target: .player), distance: 400,
                targetFeet: SIMD3(0, 400, 0), isTargetHigh: true
            ),
            PerceptionDistantPair(
                pair: DetectionPairKey(observer: Self.far, target: Self.near), distance: 300,
                targetFeet: SIMD3(300, 0, 0), isTargetHigh: true
            )
        ])
    }

    @Test func aFighterInAnotherPlaceHasNoPair() {
        store(in: .interior(FormID(0x901)))
        loop.perceptionGroups = [
            PerceptionGroup(id: 1, members: [Self.far], targets: [.player])
        ]
        #expect(pairs.isEmpty)
    }

    // MARK: - Ambush places

    private var ambush: DetectionAmbushArea? {
        adapter.perceptionWorlds.perceptionCandidates().first?.observer.ambush
    }

    @Test func anAmbushPlaceIsAPointAndARadius() {
        #expect(ambush == nil)
        host.fakePackages.ambushAreaResult = .everyone
        #expect(ambush == .everyone)
        host.fakePackages.ambushAreaResult = .unmatched
        #expect(ambush == .unmatched)
        host.fakePackages.ambushAreaResult = .within(center: .one, radius: 200)
        #expect(ambush == .within(center: .one, radius: 200))
    }

    /// The box reaches the actor and not the player.
    @Test func anAmbushPlaceAtATriggerHoldsTheActorsInItsVolume() {
        host.fakePackages.ambushAreaResult = .within(
            center: SIMD3(300, 0, 0), radius: 5000, reference: Self.trigger
        )
        #expect(ambush == .within(center: SIMD3(300, 0, 0), radius: 5000))
        host.fakeStreamer.collision.triggerCandidatesResult = [NamedBodies.triggerBox(
            Self.trigger, at: SIMD3(300, 0, 0), halfExtents: SIMD3(50, 50, 50)
        )]
        #expect(ambush == .holding([Self.near]))
        session.locomotion.status.feetPosition = SIMD3(310, 0, 0)
        #expect(ambush == .holding([Self.near, .player]))
    }
}
