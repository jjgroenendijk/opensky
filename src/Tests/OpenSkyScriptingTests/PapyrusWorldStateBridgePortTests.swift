// The members the session reaches the bridge through, over a session with no
// feature runtimes: each answers its empty value instead of failing.

import Foundation
import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyFeaturesTesting
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyMagicInterface
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
import OpenSkyScriptingInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct PapyrusWorldStateBridgePortTests {
    @Test func theRoleBridgesAnswerWithoutRuntimes() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        let bridge = fixture.session.bridge
        let key = fixture.key
        #expect(bridge.roles.magic.spellState(for: key) == nil)
        #expect(bridge.roles.crime.crimeGold(of: key) == nil)
        #expect(bridge.roles.factions.isInFaction(key, faction: key) == nil)
        #expect(bridge.roles.guards.isGuard(key) == nil)
        #expect(bridge.isInFaction(key, faction: key) == nil)
        #expect(bridge.factionRank(of: key, in: key) == Int8??.none)
        #expect(bridge.isHostile(key, toward: .player) == nil)
        _ = bridge.relationshipRank(of: key, toward: .player)
        #expect(Result { try bridge.startQuest(for: key) }.isFailure)
        #expect(Result { try bridge.stopQuest(for: key) }.isFailure)
        #expect(Result { try bridge.setQuestStage(1, for: key) }.isFailure)
    }

    @Test func theActorAndSpellMembersRefuseWithoutRuntimes() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        let bridge = fixture.session.bridge
        let key = fixture.key
        #expect(!bridge.startActorCombat(key, target: .player))
        #expect(!bridge.stopActorCombat(key))
        #expect(!bridge.killActor(key, killer: nil))
        #expect(!bridge.resurrectActor(key))
        #expect(!bridge.addSpell(key, to: key))
        #expect(!bridge.removeSpell(key, from: key))
        #expect(!bridge.equipSpell(key, source: .left, on: key))
        #expect(!bridge.unequipSpell(key, source: .left, on: key))
        #expect(!bridge.castSpell(key, from: key, at: nil, blame: nil))
        _ = bridge.actorFlags(of: key, record: nil)
        #expect(bridge.silentDeath == nil)
    }

    @Test func aCreatedReferenceHasAPlaceWhileItsCellIsNotLoaded() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        let bridge = fixture.session.bridge
        let horse = ReferenceKey.generated(0x53)
        #expect(bridge.placement(of: horse) == nil)
        let home = CellSceneLocation.exterior(CellCoordinate(x: 5, y: -22))
        fixture.session.worldState.set(
            ReferenceSpawnState(
                base: FormID(0x50), location: home, worldspace: "Tamriel",
                placement: .init(position: SIMD3(1, 2, 3), rotation: .zero)
            ),
            for: horse, in: home
        )
        let placed = try #require(bridge.placement(of: horse))
        #expect(placed.state.transform.position == SIMD3(1, 2, 3))
        #expect(placed.location == home)
        #expect(placed.worldspace == "Tamriel")

        let room = CellSceneLocation.interior(FormID(0x700))
        fixture.session.worldState.set(
            ReferenceRelocation(location: room, worldspace: nil), for: horse, in: room
        )
        #expect(bridge.placement(of: horse)?.location == room)
    }

    @Test func onlyAFightWithThePlayerEndsTheRest() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        let bridge = fixture.session.bridge
        let combat = WillingCombat()
        var stops = 0
        bridge.natives.actor.stopPlayerRest = { stops += 1 }
        bridge.natives.actor.combatRuntime = { combat }
        #expect(bridge.startActorCombat(fixture.key, target: .generated(9)))
        #expect(stops == 0)
        #expect(bridge.startActorCombat(fixture.key, target: .player))
        #expect(stops == 1)
        combat.accepts = false
        #expect(!bridge.startActorCombat(fixture.key, target: .player))
        #expect(stops == 1)
    }

    @Test func stoppingAnActorsCombatEndsItsAlert() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        let bridge = fixture.session.bridge
        var ended: [ReferenceKey] = []
        bridge.natives.actor.endAlert = { ended.append($0) }
        #expect(!bridge.stopActorCombat(fixture.key))
        #expect(ended == [fixture.key])
    }

    @Test func thePlacementAndScriptStateMembersReadTheReference() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        let bridge = fixture.session.bridge
        let key = fixture.key
        #expect(bridge.placement(of: key) != nil)
        _ = bridge.spawnReference(of: key, at: key)
        if let location = bridge.cellLocation(of: key) {
            bridge.relocate(key, to: location)
        }
        bridge.queueItemRead(base: key)
        bridge.updateScriptedState(of: key) { $0.setFlag(ScriptedStateName.eaten, true) }
        #expect(bridge.scriptedState(of: key).flag(ScriptedStateName.eaten) == true)
        _ = bridge.scriptedStateResolution()
        bridge.publishFactionReactions()
        bridge.publishLeveledEdits()
        bridge.recordKill(victim: key, killer: .player)
        bridge.checkLocation(afterDeathOf: key)
        bridge.recordHit(ScriptHitEvent(target: key, aggressor: .player))
        #expect(!bridge.isPlayerSunGazing)
        _ = bridge.playerControlLocks
        bridge.noteStolenValue(10, from: key, witnessed: false)
    }

    @Test func aSpawnAtThePlayerStandsWhereThePlayerIsInThePlayersCell() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        let bridge = fixture.session.bridge
        #expect(bridge.spawnReference(of: fixture.key, at: .player) == nil)
        let cell = CellSceneLocation.exterior(CellCoordinate(x: 2, y: 3))
        fixture.session.references.playerCellLocation = cell
        fixture.session.references.residentWorldspace = "Tamriel"
        bridge.natives.perception.livePosition = { $0 == .player ? SIMD3(7, 8, 9) : nil }

        let placed = try #require(bridge.spawnReference(of: fixture.key, at: .player))
        let spawn = try #require(
            fixture.session.worldState.component(ReferenceSpawnState.self, for: placed)
        )
        #expect(spawn.location == cell)
        #expect(spawn.worldspace == "Tamriel")
        #expect(spawn.placement.position == SIMD3(7, 8, 9))
        let ahead = PlacedReference.Placement(position: [1, 1, 1], rotation: [0, 0, 1])
        let second = try #require(bridge.spawnReference(of: fixture.key, placement: ahead))
        #expect(fixture.session.worldState.component(ReferenceSpawnState.self, for: second)?
            .placement == ahead)
        fixture.session.references.playerCellLocation = nil
        #expect(bridge.spawnReference(of: fixture.key, placement: ahead) == nil)
    }

    @Test func theScriptEventMembersQueueNothingWithoutQuests() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        let bridge = fixture.session.bridge
        #expect(bridge.attachRunningQuestScripts() == 0)
        #expect(bridge.attachScripts(ofQuest: FormID(0x10)) == 0)
        _ = bridge.queuePackageEvent(slot: 0x01, package: FormID(0x11), actor: fixture.key)
        #expect(bridge.queueStoryStartEvent(
            quest: FormID(0x12), event: StoryEventData(event: "KILL")
        ) == 0)
        let package = try PackageDecoder.decode(PackageFixture.record(
            fields: PackageFixture.general(kind: 0, speed: 0) + PackageFixture.schedule()
        ))
        #expect(!bridge.runPackageFragment(of: package, slot: 0x01, actor: fixture.key))
        #expect(bridge.dialogueFragments === bridge.fragments)
        #expect(bridge.sceneFragments === bridge.fragments)
    }

    /// `StopCombatAlarm` on the player also lets the guards arrest it.
    @Test func stoppingTheAlarmEndsTheAngerOfOneActor() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        let bridge = fixture.session.bridge
        let combat = WillingCombat()
        var ended: [ReferenceKey] = []
        var arrests = 0
        bridge.natives.actor.endAlert = { ended.append($0) }
        bridge.natives.actor.markBeingArrested = { arrests += 1 }
        bridge.natives.actor.combatRuntime = { combat }
        bridge.stopActorCombatAlarm(fixture.key)
        #expect(arrests == 0)
        bridge.stopActorCombatAlarm(.player)
        #expect(arrests == 1)
        #expect(ended == [fixture.key, .player])
        #expect(combat.calmed == ended)
    }
}

extension Result {
    fileprivate var isFailure: Bool {
        if case .failure = self {
            return true
        }
        return false
    }
}

extension PapyrusWorldStateBridgePortTests {
    /// The queued events count their listeners, and a frame step and a journal skip
    /// over a quiet world change nothing a script can see.
    @Test func eventsCountTheirListeners() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        let world = fixture.session.world
        #expect(world.queueRaceSwitchComplete(actor: fixture.key) >= 0)
        #expect(world.queuePlayerBowShot(
            weapon: nil, ammunition: nil, power: 1, sunGazing: false
        ) >= 0)
        let bridge = fixture.session.bridge
        bridge.advanceFrame(by: 0.1)
        bridge.skipJournals()
        #expect(bridge.silentDeath == nil)
    }
}

private final class WillingCombat: CombatControlling {
    var accepts = true

    func combatTarget(of _: ReferenceKey) -> ReferenceKey? {
        nil
    }

    func activity(of _: ReferenceKey) -> ActorCombatActivity {
        .notFighting
    }

    func startCombat(_: ReferenceKey, with _: ReferenceKey) -> Bool {
        accepts
    }

    func stopCombat(_: ReferenceKey) -> Bool {
        false
    }

    private(set) var calmed: [ReferenceKey] = []

    func stopCombatAlarm(_ actor: ReferenceKey) {
        calmed.append(actor)
    }
}
