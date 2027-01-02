// What a combat group knows of its targets, over fakes of the detection, cell, and faction
// ports (docs/skyrim/combat/groups.md).

import Foundation
import OpenSkyCombat
import OpenSkyCombatAdapters
import OpenSkyCombatInterface
import OpenSkyCrimeInterface
import OpenSkyFactionsInterface
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyPerceptionInterface
import OpenSkyScriptingInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import Testing

@MainActor
struct CombatGroupsAdapterTests {
    private static let foe = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
    private static let other = ReferenceKey.plugin(name: "base.esm", objectID: 0x21)
    private static let arena = ReferenceKey.plugin(name: "base.esm", objectID: 0x30)

    private let host = CombatHost()
    private var groups: any CombatGroupWorld {
        CombatWorldAdapter(game: host).groups
    }

    @Test func theRecordsOfAGroupComeFromDetection() {
        #expect(groups.record(of: .player, group: 1) == CombatTargetRecord())
        #expect(groups.sight(of: .player, by: Self.foe) == CombatTargetSight())
        let runtime = FakePerceptionRuntimePort()
        host.fakePerception.runtime = runtime
        let noticed = CombatTargetRecord.noticed(at: .one)
        runtime.combatRecordResult = noticed
        runtime.noticesResult = true
        runtime.detectsResult = true
        #expect(groups.record(of: .player, group: 1) == noticed)
        groups.mergeRecords(of: 2, into: 1)
        groups.copyRecords(of: 1, to: 3)
        #expect(runtime.mergeCombatRecordsCalls.map(\.receiver) == [1])
        #expect(runtime.copyCombatRecordsCalls.map(\.other) == [3])
        #expect(groups.notices(.player, by: Self.foe))
        #expect(groups.playerDetects(Self.foe))
        #expect(runtime.detectsCalls.map(\.observer) == [.player])
    }

    /// A pair in the view cone without a clear line is not seen.
    @Test func aTargetIsSeenInTheConeAndOnAClearLine() {
        let runtime = FakePerceptionRuntimePort()
        host.fakePerception.runtime = runtime
        #expect(!groups.sight(of: .player, by: Self.foe).isInViewCone, "no fresh check")
        runtime.hasFreshCheckResult = true
        var pair = DetectionPairState()
        pair.isInViewCone = true
        runtime.stateResult = pair
        #expect(!groups.sight(of: .player, by: Self.foe).isSeen)
        #expect(groups.sight(of: .player, by: Self.foe).isInViewCone)
        pair.hasLineOfSight = true
        runtime.stateResult = pair
        #expect(groups.sight(of: .player, by: Self.foe).isSeen)
    }

    @Test func aHeldActorIsHelpless() {
        #expect(!groups.isHelpless(Self.foe))
        for flag in [ScriptedStateName.restrained, ScriptedStateName.unconscious] {
            host.fakeWorldState.componentResult = ScriptedReferenceState(flags: [flag: true])
            #expect(groups.isHelpless(Self.foe))
        }
    }

    @Test func aGuardInPursuitArrestsThePlayer() {
        host.fakeCrime.conditionResolutionResult = .empty
        #expect(!groups.isArrestingPlayer(Self.foe))
        host.fakeCrime.conditionResolutionResult = CrimeConditionResolution(
            situation: CrimeSituation(alarmed: [Self.foe])
        )
        #expect(groups.isArrestingPlayer(Self.foe))
        #expect(!groups.isArrestingPlayer(Self.other))
    }

    /// Whether a race reaches a target that swims, and one on land.
    private struct WaterCase {
        let flags: Race.Flags
        let swimmer: Bool
        let onLand: Bool
    }

    /// Deep water stops a race that cannot swim, and land stops one that only swims.
    @Test func theWaterLineKeepsSomeRacesFromTheirTarget() throws {
        #expect(groups.reaches(targetThatSwims: true, Self.foe), "no race, no limit")
        let cases = [
            WaterCase(flags: [.walks], swimmer: false, onLand: true),
            WaterCase(flags: [.walks, .swims], swimmer: true, onLand: true),
            WaterCase(flags: [.swims], swimmer: true, onLand: false),
            WaterCase(flags: [.walks, .flies], swimmer: true, onLand: true)
        ]
        for item in cases {
            host.fakeEffectsWorld.raceResult = try FakeCombatRecords.race(
                formID: 0x40, flags: item.flags
            )
            #expect(groups.reaches(targetThatSwims: true, Self.foe) == item.swimmer)
            #expect(groups.reaches(targetThatSwims: false, Self.foe) == item.onLand)
        }
    }

    @Test func aTargetInAnotherCellIsElsewhere() {
        host.fakeStreamer.currentCellLocation = .interior(FormID(1))
        host.fakeStreamer.cellLocationResult = .interior(FormID(1))
        #expect(groups.place(of: .player, for: Self.foe) == CombatTargetPlace())
        host.fakeStreamer.currentCellLocation = .interior(FormID(2))
        #expect(groups.place(of: .player, for: Self.foe).isElsewhere)
        host.fakeStreamer.currentCellLocation = nil
        let gone = groups.place(of: .player, for: Self.foe)
        #expect(gone.isElsewhere && gone.isOutOfReach)
        #expect(!groups.place(of: Self.foe, for: .player).isOutOfReach)
    }

    /// Outdoors an actor stands where its feet are, which may be another cell than its own.
    @Test func outdoorsTwoCellsAreOnePlace() {
        host.fakeStreamer.currentCellLocation = .exterior(.init(x: 0, y: 0))
        host.fakeStreamer.cellLocationResult = .exterior(.init(x: 5, y: 5))
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.foe, feet: SIMD3(5000, 0, 0)
        )
        let scene = FakeCellScenePort()
        scene.encounterZone = FormID(0x900)
        scene.ownerPluginName = "base.esm"
        host.fakeStreamer.residents.residentSceneResult = scene
        #expect(groups.place(of: .player, for: Self.foe) == CombatTargetPlace())
        #expect(host.fakeStreamer.residents.residentSceneCalls
            == [.exterior(.init(x: 1, y: 0)), .exterior(.init(x: 0, y: 0))])
    }

    @Test func aDownedOrUnconsciousTargetIsOut() {
        host.fakeRagdoll.isDownedEssentialResult = true
        #expect(groups.place(of: Self.other, for: Self.foe).isOut)
        host.fakeRagdoll.isDownedEssentialResult = false
        #expect(!groups.place(of: Self.other, for: Self.foe).isOut)
    }

    /// Only a persistent actor goes on fighting once its cell unloads.
    @Test func aPersistentLivingActorStaysInAFightUnloaded() throws {
        #expect(!groups.staysInFight(Self.foe), "a temporary actor")
        host.fakeStreamer.pluginPlacementResult = try PluginPlacement(
            entry: RuntimeReferenceEntry(
                key: Self.foe, formID: FormID(0x20), isPersistent: true,
                record: .actor(PlacedActor(record: ESMFixture.parseRecord(ESMFixture.record(
                    "ACHR", formID: 0x20, data: ESMFixture.field("NAME", ESMFixture.u32(0x10))
                        + ESMFixture.field("DATA", Data(count: 24))
                ))))
            ),
            home: .interior(FormID(1))
        )
        #expect(groups.staysInFight(Self.foe))
        host.fakeRagdoll.isDownedEssentialResult = true
        #expect(!groups.staysInFight(Self.foe), "down until it gets up")
    }

    @Test func aSharedSpecialCombatFactionIsNoCrime() throws {
        #expect(!groups.shareSpecialCombat(Self.foe, .player))
        let records = FakeCombatRecords()
        let file = try ESMFixture.plugin(records: [
            ESMFixture.record("FACT", formID: 0x30, data: ESMFixture.field(
                "DATA", ESMFixture.u32(Faction.Flags.specialCombat.rawValue)
            ))
        ])
        records.factionStore = FactionStore(plugins: [("base.esm", file)])
        host.combatRecords = records
        host.fakeFactions.membershipsResult = ActorFactionState()
        #expect(!groups.shareSpecialCombat(Self.foe, .player))
        host.fakeFactions.membershipsResult = ActorFactionState(
            memberships: [ActorFactionMembership(faction: Self.arena, rank: 0)]
        )
        #expect(groups.shareSpecialCombat(Self.foe, .player))
    }

    @Test func angerIsTheMarkOfACrimeOrABlow() {
        #expect(!groups.isAngry(Self.foe))
        host.fakeCrime.isAngryResult = true
        #expect(groups.isAngry(Self.foe))
    }

    @Test func aFlightOutsideAFightIsAPackage() {
        groups.startFlight(of: Self.foe, from: .player)
        #expect(host.fakePackages.startFlightCalls.map(\.threat) == [.player])
        host.fakePackages.isFleeingResult = true
        #expect(groups.isInFlight(Self.foe))
    }
}
