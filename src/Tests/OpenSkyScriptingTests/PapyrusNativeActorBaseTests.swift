// A leveled actor answers a temporary base of its own until it rolls again
// (docs/skyrim/items/leveled-lists.md).

import Foundation
import OpenSkyActorsInterface
@testable import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
import OpenSkyScriptingInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct PapyrusNativeActorBaseTests {
    private typealias Fixture = PapyrusNativeReferenceFixture

    private let fixture: Fixture
    private let menus = FakeMenuBridge()

    init() throws {
        fixture = try Fixture.make()
        fixture.session.bridge.ports.menus = menus
        menus.leveledBases[fixture.key] = LeveledActorBase(
            placed: FormID(0x100), sex: 1, race: FormID(Fixture.doorID),
            voiceType: FormID(Fixture.keywordID), baseData: .init(
                name: "Bandit Marauder",
                isPicked: false
            )
        )
    }

    private func call(
        _ script: String, _ name: String, on receiver: PapyrusObjectHandle,
        _ arguments: [PapyrusValue] = [], returnType: PapyrusType = .none
    ) -> PapyrusNativeResult {
        fixture.registry.invoke(PapyrusWorldFixture.methodCall(
            script, name, receiver: receiver, arguments: arguments, returnType: returnType
        ))
    }

    private func leveledBase() throws -> PapyrusObjectHandle {
        let result = call(
            "Actor", "GetLeveledActorBase", on: fixture.receiver, returnType: .object("ActorBase")
        )
        guard case let .returned(.object(handle)) = result else {
            Issue.record("GetLeveledActorBase returned \(result)")
            throw CancellationError()
        }
        return handle
    }

    @Test func theBaseIsAFormOfItsOwnUntilTheNextRoll() throws {
        let base = try leveledBase()
        #expect(try leveledBase() == base)
        let placed = call(
            "Actor", "GetActorBase", on: fixture.receiver, returnType: .object("ActorBase")
        )
        #expect(placed != .returned(.object(base)))
        #expect(placed == fixture.call("GetBaseObject", returnType: .object("Form")))

        fixture.session.worldState.reset(.temporaryActorBase, for: fixture.key)
        #expect(try leveledBase() != base)
        let old = call("ActorBase", "GetSex", on: base, returnType: .integer)
        #expect(old != .returned(.integer(1)), "the old base names no actor")
    }

    @Test func theBaseReadsTheFieldsOfTheActor() throws {
        let base = try leveledBase()
        menus.giftFilters[FormID(0x100)] = FormID(Fixture.otherKeywordID)
        menus.flags = .unique
        let door = PapyrusNativeResult.returned(.object(fixture.handle(Fixture.doorID)))
        let voice = PapyrusNativeResult.returned(.object(fixture.handle(Fixture.keywordID)))
        let filter = PapyrusNativeResult.returned(.object(fixture.handle(Fixture.otherKeywordID)))
        #expect(call("ActorBase", "GetSex", on: base, returnType: .integer)
            == .returned(.integer(1)))
        #expect(call("ActorBase", "GetRace", on: base, returnType: .object("Race")) == door)
        #expect(call("ActorBase", "IsUnique", on: base, returnType: .boolean)
            == .returned(.boolean(false)))
        #expect(call("ActorBase", "GetGiftFilter", on: base, returnType: .object("FormList"))
            == filter)
        #expect(call("Form", "GetName", on: base, returnType: .string)
            == .returned(.string("Bandit Marauder")))
        #expect(fixture.call("GetVoiceType", returnType: .object("VoiceType")) == voice)
        menus.leveledBases = [:]
        #expect(
            call("ActorBase", "GetSex", on: base, returnType: .integer)
                != .returned(.integer(1)),
            "the records are gone"
        )
    }

    /// A flag set on the temporary base reaches its actor, and it comes before one set on the
    /// placed record.
    @Test func aFlagOnTheBaseChangesTheActor() throws {
        let essential = { call("Actor", "IsEssential", on: fixture.receiver, returnType: .boolean) }
        let placed = fixture.handle(0x100)
        _ = call("ActorBase", "SetEssential", on: placed, [.boolean(true)])
        let base = try leveledBase()
        #expect(essential() == .returned(.boolean(true)))
        _ = call("ActorBase", "SetEssential", on: base, [.boolean(false)])
        #expect(essential() == .returned(.boolean(false)))
    }

    private func place(_ base: PapyrusObjectHandle, level: Int32) throws -> ReferenceKey {
        let result = call(
            "ObjectReference", "PlaceActorAtMe", on: fixture.receiver,
            [.object(base), .integer(level)], returnType: .object("Actor")
        )
        guard case let .returned(.object(handle)) = result else {
            Issue.record("PlaceActorAtMe returned \(result)")
            throw CancellationError()
        }
        return try #require(fixture.session.bridge.referenceKey(for: handle))
    }

    /// An actor placed with the temporary base rolls for itself and has a base of its own. The
    /// record it was placed with is the old temporary base.
    @Test func anActorPlacedWithTheBaseRollsForItself() throws {
        let store = fixture.session.worldState
        store.set(LeveledRollState(playerLevel: 12), for: fixture.key)
        let base = try leveledBase()
        let placed = try place(base, level: 2)
        let spawn = try #require(store.component(ReferenceSpawnState.self, for: placed))
        #expect(spawn.base == FormID(0x100))
        #expect(spawn.levelModifier == 2)
        #expect(store.component(LeveledRollState.self, for: placed) == nil)

        let actor = try #require(fixture.session.bridge.objectHandle(for: placed))
        let own = call("Actor", "GetLeveledActorBase", on: actor, returnType: .object("ActorBase"))
        #expect(own != .returned(.object(base)))
        #expect(own != .returned(.none))
        #expect(call("ObjectReference", "GetBaseObject", on: actor, returnType: .object("Form"))
            == .returned(.object(base)))
        #expect(call("Actor", "GetActorBase", on: actor, returnType: .object("ActorBase"))
            == .returned(.object(base)))
    }

    /// The new base copies what a script changed in the old one, but for the groups that come
    /// from the picked record.
    @Test(arguments: [false, true])
    func thePlacedActorCopiesTheChangedBase(isPicked: Bool) throws {
        menus.leveledBases[fixture.key]?.baseData.isPicked = isPicked
        let base = try leveledBase()
        _ = call("ActorBase", "SetEssential", on: base, [.boolean(true)])
        _ = call("ActorBase", "SetInvulnerable", on: base, [.boolean(true)])
        let bridge = fixture.session.bridge
        let own = try #require(bridge.temporaryBase(of: place(base, level: 4)))
        #expect(bridge.scriptedState(of: own).flag(ScriptedStateName.invulnerable) == true)
        #expect(bridge.scriptedState(of: own).flag(ScriptedStateName.essential)
            == (isPicked ? nil : true))
    }

    /// Only a death of an actor placed with the temporary base counts for it.
    @Test func theBaseCountsTheDeathsOfTheActorsPlacedWithIt() throws {
        let store = fixture.session.worldState
        let base = try leveledBase()
        let deaths = { call("ActorBase", "GetDeadCount", on: base, returnType: .integer) }
        store.set(ActorDeathState(isDead: true), for: fixture.key)
        #expect(deaths() == .returned(.integer(0)))
        let placed = try place(base, level: 4)
        store.set(ActorDeathState(isDead: true), for: placed)
        #expect(deaths() == .returned(.integer(1)))
        store.reset(.temporaryActorBase, for: fixture.key)
        #expect(deaths() != .returned(.integer(1)), "the base is gone")
    }

    /// The Unique test of a resurrect reads the temporary base, which is never Unique.
    @Test func aLeveledActorOfAUniqueRecordLosesNoDeath() {
        menus.flags = .unique
        let bridge = fixture.session.bridge
        bridge.countResurrection(of: fixture.key, wasDead: false)
        #expect(bridge.scriptedState(of: fixture.key)
            .value(ScriptedStateName.deadCountChange) == nil)
    }
}
