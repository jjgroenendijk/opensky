// Which faction a theft is charged to. Rules: docs/skyrim/crime/theft.md.

@testable import OpenSkyCrimeInterface
import OpenSkyFormatsESM
import Testing

struct TheftChargeTests {
    private static func key(_ id: UInt64) -> ReferenceKey {
        .generated(id)
    }

    private static let victim = key(1)
    private static let first = key(2)
    private static let second = key(3)
    private static let whiterun = key(10)
    private static let rift = key(11)
    private static let reach = key(12)

    private static func party(
        _ key: ReferenceKey, _ faction: ReferenceKey?, isGuard: Bool = false,
        sharing shared: Set<ReferenceKey> = []
    ) -> TheftParty {
        var party = TheftParty(key: key, crimeFaction: faction)
        party.isGuard = isGuard
        party.sharedCrimeFactions = shared
        return party
    }

    @Test func withoutAVictimNobodyIsChargedWhoeverSees() {
        let charge = TheftCharge(victim: nil, witnesses: [Self.party(Self.first, Self.whiterun)])
        #expect(charge.faction == nil)
        #expect(!charge.isDetected)
    }

    @Test func theVictimsFactionIsChargedWhenSomebodyWhoCaresSees() {
        let victim = Self.party(Self.victim, Self.whiterun)
        let own = TheftCharge(victim: victim, witnesses: [victim])
        #expect(own.faction == Self.whiterun)
        #expect(own.isDetected)

        let stranger = TheftCharge(
            victim: victim, witnesses: [Self.party(Self.first, Self.rift)]
        )
        #expect(stranger.faction == Self.whiterun)
        #expect(!stranger.isDetected)

        let neighbour = TheftCharge(
            victim: victim, witnesses: [Self.party(Self.first, Self.whiterun)]
        )
        #expect(neighbour.isDetected)
    }

    /// Each guard that cares moves the crime. A witness after a guard does not.
    @Test func aGuardMovesTheCrimeAndALaterGuardMovesItAgain() {
        let victim = Self.party(Self.victim, Self.whiterun)
        let charge = TheftCharge(victim: victim, witnesses: [
            Self.party(Self.first, Self.rift, isGuard: true, sharing: [Self.whiterun]),
            Self.party(Self.second, Self.whiterun, sharing: [Self.rift]),
            Self.party(Self.key(4), Self.reach, isGuard: true, sharing: [Self.rift])
        ])
        #expect(charge.faction == Self.reach)
    }

    @Test func aWitnessThatIsNoGuardEndsTheSearch() {
        let charge = TheftCharge(victim: Self.party(Self.victim, Self.whiterun), witnesses: [
            Self.party(Self.first, Self.rift, sharing: [Self.whiterun]),
            Self.party(Self.second, Self.reach, isGuard: true, sharing: [Self.rift])
        ])
        #expect(charge.faction == Self.rift)
    }

    @Test func aFactionThatChargesNoTheftNeverTakesIt() {
        var witness = Self.party(Self.first, Self.rift, sharing: [Self.whiterun])
        witness.chargesThefts = false
        let charge = TheftCharge(
            victim: Self.party(Self.victim, Self.whiterun), witnesses: [witness]
        )
        #expect(charge.faction == Self.whiterun)
        #expect(!charge.isDetected)
    }

    @Test func aVictimWithoutAFactionAsksItsOwnOwnerAndNoWitness() {
        var victim = Self.party(Self.victim, nil)
        let guardSees = Self.party(Self.first, Self.whiterun, isGuard: true)
        #expect(!TheftCharge(victim: victim, witnesses: [guardSees]).isDetected)

        let nobody = TheftCharge(victim: victim, witnesses: [victim, guardSees])
        #expect(nobody.faction == nil)
        #expect(nobody.isDetected)

        victim.ownersCrimeFaction = Self.rift
        #expect(TheftCharge(victim: victim, witnesses: [victim]).faction == Self.rift)
    }
}
