// Faction reactions and shout knowledge that scripts set, over a synthetic lever. The
// lever and the door stand in for factions, words, and shouts, as the natives only need
// two forms.

import Foundation
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
import OpenSkyQuestsInterface
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
@testable import OpenSkyScriptingInterface
import OpenSkyWorldState
import Testing

@MainActor
struct PapyrusNativeFactionShoutTests {
    private typealias Fixture = PapyrusNativeReferenceFixture

    private func call(
        _ fixture: Fixture, _ script: String, _ name: String,
        _ arguments: [PapyrusValue] = [], returnType: PapyrusType = .none
    ) -> PapyrusNativeResult {
        fixture.registry.invoke(PapyrusWorldFixture.methodCall(
            script, name, receiver: fixture.receiver, arguments: arguments,
            returnType: returnType
        ))
    }

    @Test func setEnemyAndSetAllyStoreBothDirections() throws {
        let fixture = try Fixture.make()
        var published: [FactionReactionOverride] = []
        var resets: [FactionReactionReset] = []
        fixture.session.bridge.natives.faction.reactionsChanged = {
            published = $0
            resets.append($1)
        }
        let door = Fixture.key(Fixture.doorID)
        let other = fixture.handle(Fixture.doorID)

        #expect(call(fixture, "Faction", "SetEnemy", [.object(other), .boolean(true)])
            == .returned(.none))
        #expect(Set(published.map { "\($0.from)>\($0.toward)=\($0.reaction)" }) == [
            "\(fixture.key)>\(door)=neutral", "\(door)>\(fixture.key)=enemy"
        ])
        _ = call(fixture, "Faction", "SetAlly", [.object(other)])
        #expect(published.allSatisfy { $0.reaction == .ally })
        #expect(published.count == 2)
        #expect(Set(resets) == [.everyActor])

        resets = []
        _ = call(fixture, "Faction", "SetReaction", [.object(other), .integer(1)])
        _ = call(fixture, "Faction", "SetPlayerEnemy")
        #expect(resets == [.nothing, .player, .player])
    }

    @Test func setReactionSetsOneSideFromItsCombatReactionCode() throws {
        let fixture = try Fixture.make()
        let door = Fixture.key(Fixture.doorID)
        let other = PapyrusValue.object(fixture.handle(Fixture.doorID))
        #expect(call(fixture, "Faction", "SetReaction", [other, .integer(3)])
            == .returned(.none))
        #expect(fixture.session.bridge.scriptState.scriptedFactionReactions().map {
            "\($0.from)>\($0.toward)=\($0.reaction)"
        } == ["\(fixture.key)>\(door)=friend"])
        #expect(PapyrusWorldFixture.isInvalidArguments(
            call(fixture, "Faction", "SetReaction", [other, .integer(-50)])
        ))
    }

    @Test func setPlayerEnemyPairsWithThePlayerFaction() throws {
        let fixture = try Fixture.make()
        _ = call(fixture, "Faction", "SetPlayerEnemy")
        let reactions = fixture.session.bridge.scriptState.scriptedFactionReactions()
        #expect(reactions.contains {
            $0.from == PapyrusNativeFunctions.FactionRelationsNatives.playerFaction && $0
                .reaction == .enemy
        })
        _ = call(fixture, "Faction", "SetPlayerEnemy", [.boolean(false)])
        #expect(fixture.session.bridge.scriptState.scriptedFactionReactions().allSatisfy {
            $0.reaction == .neutral
        })
    }

    /// The marks the condition functions `GetPCEnemyofFaction` and `GetPCExpelled` read.
    @Test func theFactionKeepsItsMarksAboutThePlayer() throws {
        let fixture = try Fixture.make()
        let bridge = fixture.session.bridge
        let clock = GameClock(year: 201, month: 8, day: 20, hour: 0)
        bridge.natives.session.clockSource = { clock }
        _ = call(fixture, "Faction", "SetPlayerEnemy")
        #expect(bridge.scriptedState(of: fixture.key).isPlayerEnemy(day: 3.9))
        #expect(!bridge.scriptedState(of: fixture.key).isPlayerEnemy(day: 4))
        _ = call(fixture, "Faction", "SetPlayerEnemy", [.boolean(false)])
        #expect(!bridge.scriptedState(of: fixture.key).isPlayerEnemy(day: 3))

        #expect(call(fixture, "Faction", "IsPlayerExpelled", returnType: .boolean)
            == .returned(.boolean(false)))
        _ = call(fixture, "Faction", "SetPlayerExpelled")
        #expect(call(fixture, "Faction", "IsPlayerExpelled", returnType: .boolean)
            == .returned(.boolean(true)))
    }

    @Test func wordsAndShoutsAreRemembered() throws {
        let fixture = try Fixture.make()
        let word = fixture.handle(Fixture.doorID)
        #expect(call(fixture, "Game", "IsWordUnlocked", [.object(word)], returnType: .boolean)
            == .returned(.boolean(false)))
        _ = call(fixture, "Game", "TeachWord", [.object(word)])
        #expect(call(fixture, "Game", "IsWordUnlocked", [.object(word)], returnType: .boolean)
            == .returned(.boolean(false)))
        _ = call(fixture, "Game", "UnlockWord", [.object(word)])
        _ = call(fixture, "Game", "UnlockWord", [.object(word)])
        #expect(call(fixture, "Game", "IsWordUnlocked", [.object(word)], returnType: .boolean)
            == .returned(.boolean(true)))
        let stats = fixture.session.worldState.miscStats
        #expect(stats.values == ["Words Of Power Learned": 1, "Words Of Power Unlocked": 1])

        _ = call(fixture, "Actor", "AddShout", [.object(word)])
        _ = call(fixture, "Actor", "EquipShout", [.object(word)])
        #expect(call(fixture, "Actor", "GetEquippedShout", returnType: .object("Shout"))
            == .returned(.object(word)))
        #expect(call(fixture, "Actor", "RemoveShout", [.object(word)], returnType: .boolean)
            == .returned(.boolean(true)))
        #expect(call(fixture, "Actor", "GetEquippedShout", returnType: .object("Shout"))
            == .returned(.none))
        #expect(call(fixture, "Actor", "RemoveShout", [.object(word)], returnType: .boolean)
            == .returned(.boolean(false)))
    }

    /// An actor that loads later brings its record shout to the conditions.
    @Test func aCellAttachRefreshesTheConditionsShouts() throws {
        let actor = try PapyrusWorldFixture.actorEntry(objectID: 0x40, base: 0x0EEE, scripts: [])
        let session = PapyrusWorldFixture.session(objects: [], entries: [actor])
        let menus = FakeMenuBridge()
        session.bridge.ports.menus = menus
        #expect(session.bridge.scriptedStateResolution().equippedShout(of: actor.key) == nil)
        menus.shouts = [Fixture.key(Fixture.doorID)]
        #expect(session.bridge.scriptedStateResolution().equippedShout(of: actor.key) == nil)
        session.world.attach(
            cell: PapyrusWorldFixture.cell, references: PapyrusWorldFixture.index([actor]),
            formIDResolver: PapyrusWorldFixture.resolver, firstIntegration: true
        )
        #expect(session.bridge.scriptedStateResolution().equippedShout(of: actor.key)
            == Fixture.key(Fixture.doorID))
    }

    /// docs/skyrim/progression/statistics.md, Shouts: the stats a one-word shout's word raises.
    @Test func teachingAndUnlockingAShoutsOnlyWordCountsTheShout() throws {
        let fixture = try Fixture.make()
        let menus = FakeMenuBridge()
        let word = Fixture.key(Fixture.doorID)
        menus.wordSlots = [Fixture.key(Fixture.leverID): [word, nil, nil]]
        fixture.session.bridge.ports.menus = menus
        _ = call(fixture, "Game", "TeachWord", [.object(fixture.handle(Fixture.doorID))])
        _ = call(fixture, "Game", "UnlockWord", [.object(fixture.handle(Fixture.doorID))])
        #expect(fixture.session.worldState.miscStats.values == [
            "Words Of Power Learned": 1, "Shouts Learned": 1,
            "Words Of Power Unlocked": 1, "Shouts Unlocked": 1, "Shouts Mastered": 1
        ])
    }
}
