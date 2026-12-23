// UESP Skyrim:Crime: a victim killed by one blow costs the murder bounty only.
// A second blow before the death keeps the assault.

import OpenSkyConditions
@testable import OpenSkyCrime
import OpenSkyCrimeFixtures
@testable import OpenSkyCrimeInterface
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
import Testing

@MainActor
struct OneHitKillTests {
    private static let hold = CrimeFixture.key(CrimeFixture.Factions.hold)
    private static let victim = CrimeFixture.key(CrimeFixture.Actors.resident)
    private static let witness = CrimeFixture.key(CrimeFixture.Actors.shopkeeper)

    @Test func aOneBlowKillChargesMurderOnly() throws {
        let coordinator = try BountyStatisticsTests.coordinator(witnesses: [Self.witness])
        coordinator.reportAssault(on: Self.victim, wasHostile: false)
        #expect(coordinator.crimeGold(of: Self.hold) > 0)
        _ = coordinator.takeCommands()
        coordinator.reportMurder(of: Self.victim)

        #expect(coordinator.crimeGold(of: Self.hold) == 1000)
        #expect(coordinator.takeCommands().contains(.incrementStat("Assaults", by: -1)))
        #expect(coordinator.pendingReports.map(\.violent) == [true])
    }

    /// The player struck the victim, and then a trap did: that death is no murder, unless the
    /// player strikes again after the trap.
    @Test func aDeathByATrapIsNoMurder() throws {
        for strikesAgain in [false, true] {
            let coordinator = try BountyStatisticsTests.coordinator(witnesses: [Self.witness])
            coordinator.reportAssault(on: Self.victim, wasHostile: false)
            let gold = coordinator.crimeGold(of: Self.hold)
            coordinator.noteStrikeWithoutKiller(on: Self.victim)
            if strikesAgain {
                coordinator.reportAssault(on: Self.victim, wasHostile: true)
            }
            coordinator.reportMurder(of: Self.victim)
            #expect((coordinator.crimeGold(of: Self.hold) == gold) == !strikesAgain)
        }
    }

    /// A script's `Reset` of the victim drops the crimes against it, not the bounty.
    @Test func aResetVictimHasNoCrimesAgainstIt() throws {
        let coordinator = try BountyStatisticsTests.coordinator(witnesses: [Self.witness])
        coordinator.reportAssault(on: Self.victim, wasHostile: false)
        coordinator.reportMurder(of: Self.victim)
        let gold = coordinator.crimeGold(of: Self.hold)
        coordinator.forgetCrimes(against: Self.victim)

        #expect(gold > 0)
        #expect(coordinator.crimeGold(of: Self.hold) == gold)
        #expect(coordinator.pendingReports.isEmpty)
        #expect(coordinator.assaultedActors.isEmpty)
        #expect(coordinator.killStatus(of: Self.victim, by: .player) == .notMurder)
    }

    /// The faction stops counting the player as an enemy once it holds no other crime.
    @Test func aResetVictimEndsTheEnemyMarkOfItsLastCrime() throws {
        for hasOther in [false, true] {
            let coordinator = try BountyStatisticsTests.coordinator(witnesses: [Self.witness])
            coordinator.reportAssault(on: Self.victim, wasHostile: false)
            let gold = coordinator.crimeGold(of: Self.hold)
            if hasOther {
                coordinator.heldCrimes.append(
                    HeldCrime(faction: Self.hold, gold: 40, victim: .generated(9))
                )
            }
            coordinator.resistArrest(with: Self.hold)
            coordinator.forgetCrimes(against: .generated(8))
            #expect(coordinator.guards.resisted == [Self.hold])
            coordinator.forgetCrimes(against: Self.victim)
            #expect(coordinator.guards.resisted.isEmpty == !hasOther)
            #expect(coordinator.takeCommands()
                .contains(.setPlayerEnemy(false, of: Self.hold)) == !hasOther)
            #expect(coordinator.crimeGold(of: Self.hold) == gold)
        }
    }

    @Test func aSecondBlowKeepsTheAssault() throws {
        let coordinator = try BountyStatisticsTests.coordinator(witnesses: [Self.witness])
        coordinator.reportAssault(on: Self.victim, wasHostile: false)
        let assault = coordinator.crimeGold(of: Self.hold)
        coordinator.reportAssault(on: Self.victim, wasHostile: true)
        coordinator.reportMurder(of: Self.victim)

        #expect(coordinator.crimeGold(of: Self.hold) > assault)
        #expect(!coordinator.takeCommands().contains(.incrementStat("Assaults", by: -1)))
        #expect(coordinator.pendingReports.count == 2)
    }
}
