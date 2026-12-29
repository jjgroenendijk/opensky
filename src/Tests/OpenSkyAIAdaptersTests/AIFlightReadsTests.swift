// What a flight outside combat and the perception pass read of the session
// (docs/skyrim/combat/fleeing.md#outside-a-fight).

import OpenSkyActorsInterface
import OpenSkyAIAdapters
import OpenSkyAIPackages
import OpenSkyConditions
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyPerceptionInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import simd
import Testing

@MainActor
struct AIFlightReadsTests {
    private static let actor = ReferenceKey.generated(1)
    private static let threat = ReferenceKey.generated(2)
    private static let near = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x210)
    private static let farPoint = SIMD3<Float>(500, 0, 0)

    private let host = AIHost()
    private let adapter: AIWorldAdapter
    private let session = FakeGameSessionPort()

    init() {
        adapter = AIWorldAdapter(game: host, stage: nil)
        session.locomotion.walkRunSpeeds = (walk: 80, run: 370)
        host.gameSession = session
    }

    /// Two linked doors in one interior cell; the fake streamer shows the near one.
    private func placeDoors() throws {
        let lookup = try CellSceneFixture.linkedDoors(farPoint: Self.farPoint)
        let entry = try #require(lookup.entry(for: Self.near))
        host.fakeStreamer.placedRecords = lookup
        host.fakeStreamer.referenceEntryFormIDResult = entry
        host.fakeWorldState.resolvedStateResult = ReferenceState(baseline: entry)
        host.fakeRuntimeState.conditionContextResult = ConditionContext()
        let scene = FakeCellScenePort()
        scene.doors = [PlacedDoor(reference: FormID(0x210), position: .zero, destination: nil)]
        host.fakeStreamer.interiorScene = scene
    }

    @Test func aLoadDoorNearTheActorIsAWayOut() throws {
        #expect(adapter.worlds.packageFlightDoors(for: Self.actor).isEmpty)
        try placeDoors()
        let door = try #require(adapter.worlds.packageFlightDoors(for: Self.actor).first)
        #expect(door.arrival == Self.farPoint)
        #expect(door.space == .interior(FormID(0x1000)))
        #expect(door.isUsable)
    }

    @Test func aThreatCountsWhileItIsAliveAndEnabled() throws {
        #expect(adapter.worlds.packageFlightThreat(Self.threat, of: Self.actor) == nil)
        host.fakeStreamer.actors.npcTransformResult = ReferenceTransformOverride(
            position: Self.farPoint
        )
        #expect(adapter.worlds.packageFlightThreat(Self.threat, of: Self.actor) == nil)
        let entry = try RuntimeReferenceEntry(
            key: Self.threat, formID: FormID(0x30), isPersistent: false,
            record: .actor(placedActor())
        )
        host.fakeStreamer.referenceEntryKeyResult = entry
        host.fakeWorldState.resolvedStateResult = ReferenceState(baseline: entry)
        let sense = adapter.worlds.packageFlightThreat(Self.threat, of: Self.actor)
        #expect(sense?.feet == Self.farPoint)
        #expect(sense?.isDetected == false)
        host.fakeWorldState.componentResult = ActorDeathState(isDead: true)
        #expect(adapter.worlds.packageFlightThreat(Self.threat, of: Self.actor) == nil)
    }

    @Test func thePlayerIsAThreatThatTheActorDetects() {
        session.locomotion.status.feetPosition = .one
        let runtime = FakePerceptionRuntimePort()
        runtime.stateResult = DetectionPairState(value: 1)
        host.fakePerception.runtime = runtime
        let sense = adapter.worlds.packageFlightThreat(.player, of: Self.actor)
        #expect(sense?.feet == .one)
        #expect(sense?.isDetected == true)
    }

    @Test func aHostileActorIsHostileToThePlayer() {
        host.fakeFactions.hostilityResult = .hostile
        #expect(adapter.worlds.packageActorIsHostileToPlayer(Self.actor))
        host.fakeFactions.hostilityResult = .neutral
        #expect(!adapter.worlds.packageActorIsHostileToPlayer(Self.actor))
    }

    /// Outdoors without a weather nothing is dark, and an owned cell never is.
    @Test func itIsNotDarkForAFighterWithoutAWeather() {
        #expect(!adapter.worlds.combatIsDark(for: .player))
        host.fakeCrime.isPublicOrOwnedResult = true
        #expect(!adapter.worlds.combatIsDark(for: .player))
        #expect(host.fakeCrime.isPublicOrOwnedCalls == [.player, .player])
    }

    @Test func thePlayerObservesFromItsOwnPlace() throws {
        session.locomotion.status.feetPosition = .one
        let observer = try #require(adapter.perceptionWorlds.perceptionPlayer())
        #expect(observer.key == .player)
        #expect(observer.feet == .one)
        #expect(observer.isOffStealthMeter)
        host.gameSession = nil
        #expect(adapter.perceptionWorlds.perceptionPlayer() == nil)
    }

    @Test func theGroupsOfTheFightArePassedOn() {
        #expect(adapter.perceptionWorlds.perceptionGroups().isEmpty)
        let loop = FakeCombatLoopRuntimePort()
        loop.perceptionGroups = [
            PerceptionGroup(id: 3, members: [Self.actor], targets: [.player])
        ]
        host.fakeCombat.loop = loop
        #expect(adapter.perceptionWorlds.perceptionGroups().map(\.id) == [3])
    }
}
