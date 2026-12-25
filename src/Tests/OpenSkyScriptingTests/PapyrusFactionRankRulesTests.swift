// The rank natives, the crime faction, and the relationship ranks, by
// docs/skyrim/scripting/papyrus-faction-natives.md.

import OpenSkyFactionsInterface
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
@testable import OpenSkyScriptingInterface
import OpenSkyWorldState
import Testing

private typealias Rules = PapyrusFactionRankRulesTests

@MainActor
struct PapyrusFactionRankRulesTests {
    fileprivate static let faction = ReferenceKey.plugin(name: "base.esm", objectID: 0x10)
    fileprivate static let recordFaction = ReferenceKey.plugin(name: "base.esm", objectID: 0x11)

    /// One actor whose record has `recordFaction` as its crime faction.
    @MainActor
    private struct Actor {
        let session: PapyrusWorldFixture.Session
        let registry: PapyrusNativeRegistry
        let key: ReferenceKey
        let factions = FakeFactionAccess()
        let relationships = FakeRelationshipAccess()
        let menus = FakeMenuBridge()

        init(isUnique: Bool = false) throws {
            let entry = try PapyrusWorldFixture.actorEntry(
                objectID: 0x900, base: 0x50, scripts: [.init("Bandit", properties: [])]
            )
            session = PapyrusWorldFixture.session(
                objects: [PapyrusWorldFixture.eventScript("Bandit", events: [])],
                entries: [entry]
            )
            key = entry.key
            menus.flags = isUnique ? ActorBase.Flags.unique : []
            session.bridge.ports.menus = menus
            registry = PapyrusWorldFixture.registry(for: session)
            let factions = factions
            let relationships = relationships
            session.bridge.natives.faction = PapyrusFactionNatives(
                runtime: { _ in factions }, relationships: { relationships }
            )
            session.bridge.natives.faction.socialProfile = { [weak bridge = session.bridge] key in
                let state = bridge?.scriptedState(of: key)
                let scripted = state?.form(ScriptedStateName.crimeFaction)
                let isCleared = state?.flag(ScriptedStateName.noCrimeFaction) == true
                return ActorSocialProfile(
                    key: key, crimeFaction: scripted ?? (isCleared ? nil : Rules.recordFaction)
                )
            }
        }

        var rank: Int8? {
            get { factions.ranks[key]?[Rules.faction] }
            nonmutating set { factions.ranks[key] = newValue.map { [Rules.faction: $0] } }
        }

        var crimeFaction: ReferenceKey? {
            session.bridge.natives.faction.socialProfile(key)?.crimeFaction
        }

        @discardableResult
        func call(
            _ name: String, _ arguments: [PapyrusValue], on receiver: ReferenceKey? = nil
        ) -> PapyrusNativeResult {
            registry.invoke(PapyrusWorldFixture.methodCall(
                "Actor", name, receiver: session.world.objectHandle(for: receiver ?? key),
                arguments: arguments, returnType: name.hasPrefix("Get") ? .integer : .none
            ))
        }

        func object(_ key: ReferenceKey) -> PapyrusValue {
            .object(session.world.objectHandle(for: key))
        }
    }

    struct Change: Sendable {
        let rank: Int8
        let by: Int32
        let result: Int8
    }

    @Test(arguments: [
        Change(rank: 2, by: 3, result: 5), Change(rank: 2, by: -5, result: 0),
        Change(rank: 127, by: 1, result: -128), Change(rank: -2, by: 5, result: -2)
    ])
    func modFactionRankFollowsTheTable(row: Change) throws {
        let actor = try Actor()
        actor.rank = row.rank
        actor.call("ModFactionRank", [actor.object(Self.faction), .integer(row.by)])
        #expect(actor.rank == row.result)
    }

    @Test func modFactionRankLeavesANonMemberOut() throws {
        let actor = try Actor()
        actor.call("ModFactionRank", [actor.object(Self.faction), .integer(1)])
        #expect(actor.rank == nil)
    }

    /// After a removal a Unique actor has no listing, and any other actor is listed at -1.
    @Test(arguments: ["RemoveFromFaction", "SetFactionRank"], [false, true])
    func aRemovalDependsOnUnique(native: String, isUnique: Bool) throws {
        let actor = try Actor(isUnique: isUnique)
        actor.rank = 3
        let rest: [PapyrusValue] = native == "SetFactionRank" ? [.integer(-1)] : []
        actor.call(native, [actor.object(Self.faction)] + rest)
        #expect(actor.rank == (isUnique ? nil : -1))
        #expect(actor.call("GetFactionRank", [actor.object(Self.faction)])
            == .returned(.integer(isUnique ? -2 : -1)))
        #expect(actor.call("IsInFaction", [actor.object(Self.faction)])
            == .returned(.boolean(false)))
    }

    @Test func aRankOfMinusOneListsANonMemberAndARemovalOfItDoesNothing() throws {
        let actor = try Actor(isUnique: true)
        actor.call("SetFactionRank", [actor.object(Self.faction), .integer(-1)])
        #expect(actor.rank == -1)
        actor.call("RemoveFromFaction", [actor.object(Self.faction)])
        #expect(actor.rank == -1)
    }

    @Test func anExpelledPlayerHasNoRank() throws {
        let actor = try Actor()
        actor.factions.ranks[.player] = [Self.faction: 2]
        let ask = { actor.call("GetFactionRank", [actor.object(Self.faction)], on: .player) }
        #expect(ask() == .returned(.integer(2)))
        actor.session.bridge.updateScriptedState(of: Self.faction) {
            $0.setFlag(ScriptedStateName.playerExpelled, true)
        }
        #expect(ask() == .returned(.integer(-2)))
    }

    /// A Unique actor loses its crime faction. Another one only loses what a script set.
    @Test func removeFromFactionClearsTheCrimeFaction() throws {
        let unique = try Actor(isUnique: true)
        unique.call("RemoveFromFaction", [unique.object(Self.faction)])
        #expect(unique.crimeFaction == Self.recordFaction)
        unique.call("RemoveFromFaction", [unique.object(Self.recordFaction)])
        #expect(unique.crimeFaction == nil)

        let common = try Actor()
        common.session.bridge.updateScriptedState(of: common.key) {
            $0.setForm(ScriptedStateName.crimeFaction, Self.faction)
        }
        common.call("RemoveFromFaction", [common.object(Self.faction)])
        #expect(common.crimeFaction == Self.recordFaction)
        common.call("RemoveFromFaction", [common.object(Self.recordFaction)])
        #expect(common.crimeFaction == Self.recordFaction)
    }

    /// A Unique actor keeps the one a script set. After `None` the one of the record never
    /// answers again.
    @Test func aCrimeFactionOfAScriptHasItsOwnRules() throws {
        let unique = try Actor(isUnique: true)
        unique.session.bridge.updateScriptedState(of: unique.key) {
            $0.setForm(ScriptedStateName.crimeFaction, Self.faction)
        }
        unique.call("RemoveFromFaction", [unique.object(Self.faction)])
        #expect(unique.crimeFaction == Self.faction)

        let common = try Actor()
        common.session.bridge.updateScriptedState(of: common.key) {
            $0.setForm(ScriptedStateName.crimeFaction, Self.faction)
            $0.setFlag(ScriptedStateName.noCrimeFaction, true)
        }
        common.call("RemoveFromFaction", [common.object(Self.faction)])
        #expect(common.crimeFaction == nil)
    }

    @Test(arguments: [false, true])
    func aRemovalListsAnActorThatWasNoMember(isUnique: Bool) throws {
        let actor = try Actor(isUnique: isUnique)
        actor.call("RemoveFromFaction", [actor.object(Self.faction)])
        #expect(actor.rank == -1)
    }

    @Test(arguments: [(5, 0), (-5, 0), (4, 4), (-4, -4)] as [(Int32, Int8)])
    func aRelationshipRankOutsideTheTableBecomesZero(asked: Int32, stored: Int8) throws {
        let actor = try Actor()
        actor.call("SetRelationshipRank", [actor.object(.player), .integer(asked)])
        #expect(actor.relationships.ranks[[actor.key, .player]] == stored)
        #expect(actor.call("GetRelationshipRank", [actor.object(.player)])
            == .returned(.integer(Int32(stored))))
    }

    @Test(arguments: [
        ("ModFactionRank", "Cannot modify the faction rank with a None faction"),
        ("SetFactionRank", "Cannot set the faction rank with a None faction"),
        ("GetFactionRank", "Cannot get the faction rank with a None faction"),
        ("SetRelationshipRank", "Cannot set relationship rank with a None actor"),
        ("GetRelationshipRank", "Cannot determine relationship rank with a None actor")
    ])
    func noneHasTheTextOfTheGame(native: String, text: String) throws {
        #expect(try Actor().call(native, [.none, .integer(1)])
            == .failed(.invalidArguments(function: "Actor.\(native)", detail: text)))
    }

    /// Exactly -1 is no membership, and a lower rank is one.
    @Test func aListingAtMinusOneIsNoMembership() {
        let state = ActorFactionState().joining(Self.faction, rank: -1)
            .joining(Self.recordFaction, rank: -2)
        #expect(!state.isMember(of: Self.faction))
        #expect(state.isMember(of: Self.recordFaction))
        #expect(state.joinedFactions == [Self.recordFaction])
        #expect(state.leaving(Self.faction).count == 1)
    }
}
