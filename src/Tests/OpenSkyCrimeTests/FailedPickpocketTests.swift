// A failed pickpocket: who lets it go, who fights, and how long the anger lasts.
// See docs/skyrim/crime/pickpocket.md.

import Foundation
@testable import OpenSkyCrime
import OpenSkyCrimeFixtures
@testable import OpenSkyCrimeInterface
@testable import OpenSkyFactionsInterface
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyWorldState
import Testing

@MainActor
struct FailedPickpocketTests {
    private static let hold = CrimeFixture.key(CrimeFixture.Factions.hold)
    private static let shop = CellSceneLocation.interior(FormID(0x900))
    private static let target = CrimeFixture.key(CrimeFixture.Actors.resident)
    private static let guardKey = CrimeFixture.key(CrimeFixture.Actors.shopkeeper)
    private static let bystander = CrimeFixture.key(0x7C1)
    /// Tracks crime but ignores pickpocketing.
    private static let lenientID: UInt32 = 0x14
    private static let lenient = CrimeFixture.key(lenientID)

    /// The coordinator over a hold, a protecting faction, and a lenient one.
    @MainActor
    private struct Setup {
        let world = FakeCrimeSessionWorld()
        let store = WorldStateStore()
        let coordinator: CrimeCoordinator

        init(crimeFaction: ReferenceKey? = FailedPickpocketTests.hold, guarding: Bool = false)
            throws
        {
            let owner = FailedPickpocketTests.self
            let factions = try FactionStore(plugins: [(CrimeFixture.pluginName, owner.file())])
            coordinator = try CrimeCoordinator(
                world: world,
                data: CrimeSessionData(
                    runtime: CrimeRuntime(store: store, factions: factions),
                    locations: CrimeFixture.locationStore(), pluginName: CrimeFixture.pluginName
                ),
                witnesses: FixedCrimeWitnesses(
                    watching: .player, by: [owner.target, owner.bystander]
                ),
                storyEvents: nil
            )
            world.currentCellLocation = owner.shop
            world.references = FakeCrimeReferences(cell: owner.shop)
            world.playerFeet = .zero
            world.gameSeconds = 86400 * 2
            world.living = [CrimeObserver(key: owner.target, feet: SIMD3(50, 0, 0))]
            world.profiles[owner.target] = ActorSocialProfile(
                key: owner.target,
                memberships: CrimeFixture
                    .state(guarding ? [(CrimeFixture.Factions.guards, Int8(0))] : []),
                crimeFaction: crimeFaction
            )
        }

        func fail() -> CrimeOutcome? {
            coordinator.reporter?.reportPickpocket(of: FailedPickpocketTests.target)
        }

        func join(_ faction: UInt32) {
            let state = CrimeFixture.state([(faction, 0)])
            world.memberships[FailedPickpocketTests.target] = state
            store.set(state, for: FailedPickpocketTests.target, in: nil)
        }
    }

    private static func file() throws -> ESMFile {
        let tracks = CrimeFixture.Flags.tracksCrime
        return try ESMFile(data: ESMFixture.tes4() + ESMFixture.topGroup("FACT", contents: [
            CrimeFixture.faction(CrimeFixture.Factions.hold, "Hold", flags: tracks),
            CrimeFixture.faction(
                CrimeFixture.Factions.tolerant, "Family",
                flags: CrimeFixture.Flags.doesNotReportAgainstMembers
            ),
            CrimeFixture.faction(
                lenientID, "Lenient", flags: tracks | Faction.Flags.ignorePickpocket.rawValue
            ),
            FactionFixture.record(formID: CrimeFixture.Factions.guards, editorID: "GuardFaction")
        ].reduce(Data(), +)) + ESMFixture.topGroup(
            "DOBJ", contents: CrimeFixture.defaultObjectsRecord()
        ))
    }

    private static func expectLetGo(_ setup: Setup) {
        #expect(setup.fail() == .refused(.targetLetsGo))
        #expect(setup.coordinator.takeCommands() == [.sayTopic("PICN", by: target)])
        #expect(setup.coordinator.alarm.fighters.isEmpty)
        #expect(!setup.coordinator.alarm.theftMark.isSet)
        #expect(setup.coordinator.reporter?.runtime.ledger() == .empty)
    }

    // MARK: - Letting it go

    @Test func aMemberOfAFactionThatReportsNoCrimeAgainstMembersLetsItGo() throws {
        let setup = try Setup()
        setup.join(CrimeFixture.Factions.tolerant)
        Self.expectLetGo(setup)
    }

    @Test func aTrespassingTargetLetsItGoAndAPermittedOneDoesNot() throws {
        let setup = try Setup()
        setup.world.cellOwners[Self.shop] = RecordOwnership(
            owner: FormID(CrimeFixture.Factions.hold)
        )
        Self.expectLetGo(setup)
        setup.join(CrimeFixture.Factions.hold)
        #expect(setup.fail()?.refusal == nil)
        #expect(setup.coordinator.crimeGold(of: Self.hold) > 0)
    }

    @Test func aFactionThatIgnoresPickpocketingLetsItGoOnlyForAStranger() throws {
        let setup = try Setup(crimeFaction: Self.lenient)
        Self.expectLetGo(setup)
        setup.join(Self.lenientID)
        #expect(setup.fail()?.refusal == nil)
        #expect(setup.coordinator.crimeGold(of: Self.lenient) > 0)
    }

    // MARK: - Fighting

    @Test func theTargetFightsAlthoughAGuardTakesTheCrimeAndTheOthersAreWitnesses() throws {
        let setup = try Setup()
        setup.world.profiles[Self.guardKey] = ActorSocialProfile(
            key: Self.guardKey,
            memberships: CrimeFixture.state([(CrimeFixture.Factions.guards, Int8(0))]),
            crimeFaction: Self.hold
        )
        setup.world.living.append(CrimeObserver(key: Self.guardKey, feet: SIMD3(500, 0, 0)))
        _ = setup.fail()

        let coordinator = setup.coordinator
        #expect(coordinator.alarm.witnesses[Self.guardKey]?.role == .pursue)
        #expect(coordinator.alarm.fighters[Self.target] == [.player])
        #expect(coordinator.alarm.angry == [Self.target])
        #expect(coordinator.pendingReports.map(\.witnesses) == [[Self.target, Self.bystander]])

        coordinator.reporter?.runtime.clearCrimeGold(of: Self.hold)
        coordinator.advanceReports(by: 0)
        #expect(coordinator.alarm.fighters.isEmpty)
        #expect(coordinator.alarm.angry.isEmpty)
    }

    /// The faction does not track crime, so nothing is owed and no payment ends the fight.
    @Test func aCrimeThatCostsNothingStillStartsAFightThatAScriptEnds() throws {
        let setup = try Setup(crimeFaction: CrimeFixture.key(CrimeFixture.Factions.tolerant))
        #expect(setup.fail()?.refusal == .factionIgnoresCrime)
        Self.expectUnpaidFight(setup)
    }

    @Test func aTargetWithNoCrimeFactionStillFights() throws {
        let setup = try Setup(crimeFaction: nil)
        #expect(setup.fail()?.refusal == .noCrimeFaction)
        Self.expectUnpaidFight(setup)
    }

    private static func expectUnpaidFight(_ setup: Setup) {
        let coordinator = setup.coordinator
        coordinator.advanceReports(by: 1)
        coordinator.advanceReports(by: 1)
        #expect(coordinator.alarm.fighters[target] == [.player])
        coordinator.endAlert(of: target)
        #expect(coordinator.alarm.fighters.isEmpty)
        #expect(coordinator.alarm.angry.isEmpty)
        #expect(coordinator.alarm.unpaidAngry.isEmpty)
        _ = coordinator.takeCommands()
        coordinator.endAlert(of: target)
        #expect(coordinator.takeCommands().isEmpty)
    }

    @Test func aGuardAsTargetTakesTheCrimeAndDoesNotAttack() throws {
        let setup = try Setup(guarding: true)
        _ = setup.fail()
        #expect(setup.coordinator.alarm.witnesses[Self.target]?.role == .pursue)
        #expect(setup.coordinator.alarm.fighters.isEmpty)
    }

    @Test func aGuardHeldByASceneNeitherTakesTheCrimeNorAttacks() throws {
        let setup = try Setup(guarding: true)
        setup.world.held = [Self.target]
        _ = setup.fail()
        #expect(setup.coordinator.alarm.witnesses[Self.target] == nil)
        #expect(setup.coordinator.alarm.fighters.isEmpty)
        #expect(setup.coordinator.crimeGold(of: Self.hold) > 0)
    }

    // MARK: - The theft mark

    @Test func resistingAnArrestEndsTheTheftMark() throws {
        let setup = try Setup()
        _ = setup.fail()
        #expect(setup.coordinator.alarm.theftMark.isSet)
        setup.coordinator.resistArrest(with: Self.hold)
        #expect(!setup.coordinator.alarm.theftMark.isSet)
    }

    @Test func onlyAnArrestThatTakesTheGoodsEndsTheTheftMark() {
        #expect(ArrestOutcome.jail().takesStolenGoods)
        #expect(ArrestOutcome.pay(removeStolen: true, goToJail: false).takesStolenGoods)
        #expect(!ArrestOutcome.pay(removeStolen: false, goToJail: false).takesStolenGoods)
    }
}
