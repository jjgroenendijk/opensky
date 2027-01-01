// The crime natives: the `Faction` crime-gold trio and the two `Actor` alarms
// over a live crime runtime, plus the refusal that differs from a zero bounty.
// Every mutation goes through `CrimeRuntime`, so a scripted bounty is saved
// like a witnessed one. Fixtures are synthetic.

import Foundation
@testable import OpenSkyCrime
@testable import OpenSkyCrimeInterface
@testable import OpenSkyFactions
@testable import OpenSkyFactionsInterface
@testable import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyInventoryInterface
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
import OpenSkyScriptingInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct PapyrusNativeCrimeTests {
    /// A scripted actor plus a crime reporter wired into the bridge the way
    /// `GameViewControllerPapyrus` wires the session's.
    private struct Fixture {
        let session: PapyrusWorldFixture.Session
        let registry: PapyrusNativeRegistry
        let actor: PapyrusObjectHandle
        let reporter: CrimeReporter
        let world: FakeCrimeWorld
        let alarms: Alarms
    }

    /// Records the alarms the natives send.
    private final class Alarms: CrimeScriptAlarms {
        var ordersFight = true
        var member: ReferenceKey?
        private(set) var assaults: [ReferenceKey] = []
        private(set) var criminals: [ReferenceKey] = []
        private(set) var stolen: [AlarmedObject] = []

        func sendAssaultAlarm(from actor: ReferenceKey) -> Bool {
            assaults.append(actor)
            return ordersFight
        }

        func assaultAlarmMember(of _: ReferenceKey) -> ReferenceKey? {
            member
        }

        func sendTrespassAlarm(from _: ReferenceKey, against criminal: ReferenceKey) {
            criminals.append(criminal)
        }

        func sendStealAlarm(of object: AlarmedObject, by _: ReferenceKey) {
            stolen.append(object)
        }
    }

    /// The session facts a crime needs, answered by hand: the witness stands in
    /// a cell the hold answers for, and nothing is owned.
    private final class FakeCrimeWorld: CrimeWorld {
        func storyActor(of _: ReferenceOwner) -> ReferenceKey? {
            nil
        }

        func storyActor(sharingBaseOf _: ReferenceKey) -> ReferenceKey? {
            nil
        }

        var cell: CellSceneLocation? = .interior(FormID(0x50))
        var faction: ReferenceKey? = CrimeFixture.key(CrimeFixture.Factions.hold)

        var owner: ReferenceOwner?

        func crimeOwner(of key: ReferenceKey) -> ReferenceOwner? {
            owner
        }

        func crimeOwner(of _: ItemOwner) -> ReferenceOwner? {
            nil
        }

        func ownOwner(of _: ReferenceKey) -> ItemOwner? {
            nil
        }

        func crimeFaction(in cell: CellSceneLocation?) -> ReferenceKey? {
            faction
        }

        func crimeCell(of key: ReferenceKey) -> CellSceneLocation? {
            cell
        }

        var itemValue: Int64 = 0

        func crimeItemValue(of item: FormID) -> Int64 {
            itemValue
        }

        func crimeActor(_: ReferenceKey) -> CrimeActor {
            CrimeActor()
        }

        func letsPickpocketGo(_: ReferenceKey) -> Bool {
            false
        }

        func beastChangeFaction(witness _: ReferenceKey) -> ReferenceKey? {
            faction
        }
    }

    private static func fixture(wireReporter: Bool = true) throws -> Fixture {
        let entry = try PapyrusWorldFixture.actorEntry(
            objectID: 0x0004_0001,
            base: 0x0004_0002,
            scripts: [VMADFixture.Script("Resident", properties: [])]
        )
        let session = PapyrusWorldFixture.session(
            objects: [PapyrusWorldFixture.eventScript("Resident", events: [])],
            entries: [entry]
        )
        PapyrusWorldFixture.drain(session.world)
        let world = FakeCrimeWorld()
        let alarms = Alarms()
        let reporter = try CrimeReporter(
            runtime: CrimeRuntime(
                store: session.worldState, factions: CrimeFixture.factionStore()
            ),
            world: world
        )
        if wireReporter {
            session.bridge.natives.crime.crimeReporter = { reporter }
            session.bridge.natives.crime.scriptAlarms = { alarms }
        }
        return try Fixture(
            session: session,
            registry: PapyrusWorldFixture.registry(for: session),
            actor: #require(session.bridge.objectHandle(for: entry.key)),
            reporter: reporter,
            world: world,
            alarms: alarms
        )
    }

    @discardableResult
    private func call(
        _ scriptName: String,
        _ functionName: String,
        _ fixture: Fixture,
        receiver: PapyrusObjectHandle,
        arguments: [PapyrusValue] = [],
        returnType: PapyrusType = .none
    ) -> PapyrusNativeResult {
        fixture.registry.invoke(PapyrusWorldFixture.methodCall(
            scriptName,
            functionName,
            receiver: receiver,
            arguments: arguments,
            returnType: returnType
        ))
    }

    /// Whether the native refused, for the suites that only care that it did.
    private func isFailure(_ result: PapyrusNativeResult) -> Bool {
        if case .failed = result {
            return true
        }
        return false
    }

    /// The FACT's own handle, which is what a `Faction` script's `self` is.
    private func factionHandle(_ fixture: Fixture) throws -> PapyrusObjectHandle {
        try #require(
            fixture.session.bridge.objectHandle(
                for: CrimeFixture.key(CrimeFixture.Factions.hold)
            )
        )
    }

    // MARK: - Faction crime gold

    /// `int GetCrimeGold()`, `ModCrimeGold(int, bool)` and `SetCrimeGold(int)`
    /// over one ledger, in the order a fine is charged and then paid.
    @Test func theFactionCrimeGoldTrioReadsAndWritesOneLedger() throws {
        let fixture = try Self.fixture()
        let faction = try factionHandle(fixture)
        let hold = CrimeFixture.key(CrimeFixture.Factions.hold)

        #expect(call(
            "Faction", "GetCrimeGold", fixture, receiver: faction, returnType: .integer
        ) == .returned(.integer(0)))

        call("Faction", "ModCrimeGold", fixture, receiver: faction, arguments: [.integer(40)])
        #expect(fixture.reporter.runtime.crimeGold(of: hold) == 40)
        #expect(call(
            "Faction", "GetCrimeGold", fixture, receiver: faction, returnType: .integer
        ) == .returned(.integer(40)))

        // `abViolent` picks the half: the violent half is empty, so taking ten
        // off it clamps at zero and leaves the non-violent forty alone.
        call(
            "Faction", "ModCrimeGold", fixture,
            receiver: faction, arguments: [.integer(-10), .boolean(true)]
        )
        #expect(fixture.reporter.runtime.crimeGold(of: hold) == 40)

        call("Faction", "SetCrimeGold", fixture, receiver: faction, arguments: [.integer(0)])
        #expect(fixture.reporter.runtime.crimeGold(of: hold) == 0)
    }

    /// The violent half: `ModCrimeGold(n, true)` and
    /// `SetCrimeGoldViolent` write it, the two readers split what
    /// `GetCrimeGold` sums, and `SetCrimeGold` leaves it alone.
    @Test func theViolentHalfIsReadAndWrittenOnItsOwn() throws {
        let fixture = try Self.fixture()
        let faction = try factionHandle(fixture)
        let hold = CrimeFixture.key(CrimeFixture.Factions.hold)
        let read = { (name: String) in
            call("Faction", name, fixture, receiver: faction, returnType: .integer)
        }

        call("Faction", "ModCrimeGold", fixture, receiver: faction, arguments: [.integer(25)])
        call(
            "Faction", "ModCrimeGold", fixture,
            receiver: faction, arguments: [.integer(40), .boolean(true)]
        )
        #expect(read("GetCrimeGoldViolent") == .returned(.integer(40)))
        #expect(read("GetCrimeGoldNonViolent") == .returned(.integer(25)))
        #expect(read("GetCrimeGold") == .returned(.integer(65)))

        call("Faction", "SetCrimeGold", fixture, receiver: faction, arguments: [.integer(0)])
        #expect(fixture.reporter.runtime.crimeGold(of: hold) == 40)

        call(
            "Faction", "SetCrimeGoldViolent", fixture,
            receiver: faction, arguments: [.integer(1000)]
        )
        #expect(fixture.reporter.runtime.crimeGold(of: hold, violent: true) == 1000)
        #expect(fixture.reporter.runtime.crimeGold(of: hold, violent: false) == 0)
    }

    /// Paying a bounty off settles the debt and leaves the crime counts alone.
    /// A murder is violent, so it is the violent setter that clears it.
    @Test func settingCrimeGoldLeavesTheCountsAlone() throws {
        let fixture = try Self.fixture()
        let faction = try factionHandle(fixture)
        let hold = CrimeFixture.key(CrimeFixture.Factions.hold)
        fixture.reporter.runtime.report(CrimeFixture.event(.murder))

        call(
            "Faction", "SetCrimeGoldViolent", fixture,
            receiver: faction, arguments: [.integer(0)]
        )

        #expect(fixture.reporter.runtime.crimeGold(of: hold) == 0)
        #expect(fixture.reporter.runtime.crimeCounts(of: hold).murder == 1)
    }

    /// An amount that is not an integer is a refusal rather than a silent zero.
    @Test func aMissingAmountIsRefused() throws {
        let fixture = try Self.fixture()
        let faction = try factionHandle(fixture)

        #expect(isFailure(call("Faction", "ModCrimeGold", fixture, receiver: faction)))
        #expect(isFailure(call("Faction", "SetCrimeGold", fixture, receiver: faction)))
        #expect(isFailure(call("Faction", "SetCrimeGoldViolent", fixture, receiver: faction)))
    }

    /// A session with no crime runtime refuses rather than reporting that the
    /// player owes nothing.
    @Test func aSessionWithNoCrimeRuntimeRefuses() throws {
        let fixture = try Self.fixture(wireReporter: false)
        let faction = try factionHandle(fixture)

        #expect(isFailure(call(
            "Faction", "GetCrimeGold", fixture, receiver: faction, returnType: .integer
        )))
        #expect(isFailure(call(
            "Actor", "SendAssaultAlarm", fixture, receiver: fixture.actor
        )))
    }
}

// MARK: - The alarms

extension PapyrusNativeCrimeTests {
    /// The actor calls the alarm, its witnesses are asked, and an order to fight follows only
    /// when the alarm gives one.
    @Test func theAssaultAlarmComesFromTheActor() throws {
        let fixture = try Self.fixture()
        let actor = try #require(fixture.session.bridge.referenceKey(for: fixture.actor))
        var asked: [ReferenceKey] = []
        fixture.session.bridge.natives.crime.noteAttackSeen = { asked.append($0) }

        #expect(!isFailure(call("Actor", "SendAssaultAlarm", fixture, receiver: fixture.actor)))
        #expect(fixture.alarms.assaults == [actor])
        #expect(asked == [actor])
        // No combat runtime runs here, so the order starts no fight.
        #expect(fixture.session.bridge.crime.sendAssaultAlarm(from: actor) == false)
        fixture.alarms.ordersFight = false
        #expect(fixture.session.bridge.crime.sendAssaultAlarm(from: actor) == false)
    }

    @Test func theFactionAssaultAlarmComesFromAMember() throws {
        let fixture = try Self.fixture()
        let faction = try factionHandle(fixture)
        #expect(!isFailure(call("Faction", "SendAssaultAlarm", fixture, receiver: faction)))
        #expect(fixture.alarms.assaults.isEmpty)

        fixture.alarms.member = .generated(7)
        #expect(!isFailure(call("Faction", "SendAssaultAlarm", fixture, receiver: faction)))
        #expect(fixture.alarms.assaults == [.generated(7)])
    }

    @Test func theTrespassAlarmNamesItsCriminal() throws {
        let fixture = try Self.fixture()
        let bridge = fixture.session.bridge
        let player = try #require(bridge.objectHandle(for: .player))
        var asked = 0
        bridge.natives.crime.noteAttackSeen = { _ in asked += 1 }
        for criminal in [player, fixture.actor] {
            call(
                "Actor", "SendTrespassAlarm", fixture,
                receiver: fixture.actor, arguments: [.object(criminal)]
            )
        }
        let actor = try #require(bridge.referenceKey(for: fixture.actor))
        #expect(fixture.alarms.criminals == [.player, actor])
        #expect(asked == 1, "an ordinary NPC is no criminal of the player")
        #expect(isFailure(call("Actor", "SendTrespassAlarm", fixture, receiver: fixture.actor)))
    }

    @Test func theStealAlarmNamesTheObjectAndTheThief() throws {
        let fixture = try Self.fixture()
        let player = try #require(fixture.session.bridge.objectHandle(for: .player))
        let actor = try #require(fixture.session.bridge.referenceKey(for: fixture.actor))
        call(
            "ObjectReference", "SendStealAlarm", fixture,
            receiver: fixture.actor, arguments: [.object(player)]
        )
        #expect(fixture.alarms.stolen == [AlarmedObject(reference: actor, stack: nil)])
        #expect(isFailure(call(
            "ObjectReference", "SendStealAlarm", fixture, receiver: fixture.actor
        )))
    }

    @Test func theAlarmsNeedACrimeRuntime() throws {
        let fixture = try Self.fixture(wireReporter: false)
        let player = try #require(fixture.session.bridge.objectHandle(for: .player))
        let faction = try factionHandle(fixture)
        #expect(isFailure(call("Faction", "SendAssaultAlarm", fixture, receiver: faction)))
        for (script, name) in [
            ("Actor", "SendTrespassAlarm"),
            ("ObjectReference", "SendStealAlarm")
        ] {
            #expect(isFailure(call(
                script, name, fixture, receiver: fixture.actor, arguments: [.object(player)]
            )))
        }
    }
}

// MARK: - The werewolf crime

extension PapyrusNativeCrimeTests {
    private static let werewolfCall = PapyrusNativeCall(
        kind: .staticFunction, scriptName: "Game", functionName: "SendWereWolfTransformation",
        receiver: nil, arguments: []
    )

    /// `Game.SendWereWolfTransformation()` charges the `CRVA` werewolf price to the violent
    /// half when an actor detects the player, and nothing when nobody does or while
    /// `Game.SetBeastForm` is off.
    @Test func theWerewolfTransformationIsChargedOnlyWhenSeen() throws {
        let fixture = try Self.fixture()
        let hold = CrimeFixture.key(CrimeFixture.Factions.hold)
        let global = Self.werewolfCall

        #expect(!isFailure(fixture.registry.invoke(global)))
        #expect(fixture.reporter.runtime.crimeGold(of: hold) == 0)

        let witness = try #require(fixture.session.bridge.referenceKey(for: fixture.actor))
        fixture.reporter.witnesses = FixedCrimeWitnesses(watching: .player, by: [witness])
        #expect(!isFailure(fixture.registry.invoke(global)))
        #expect(fixture.reporter.runtime.crimeGold(of: hold, violent: true) == 0)

        fixture.session.bridge.updateScriptedState(of: .player) {
            $0.setFlag(ScriptedStateName.beastForm, true)
        }
        #expect(!isFailure(fixture.registry.invoke(global)))
        #expect(fixture.reporter.runtime.crimeGold(of: hold, violent: true) == 1000)
        // Only the seen change reaches the ledger, and it counts there.
        #expect(fixture.reporter.runtime.crimeCounts(of: hold).werewolf == 1)
    }

    /// Without a crime runtime the werewolf crime refuses, like the alarms.
    @Test func theWerewolfTransformationNeedsACrimeRuntime() throws {
        let fixture = try Self.fixture(wireReporter: false)
        #expect(isFailure(fixture.registry.invoke(Self.werewolfCall)))
    }
}
