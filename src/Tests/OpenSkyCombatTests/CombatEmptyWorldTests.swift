// The answers of a world that lacks a part: no doors, no witnesses, no loose weapons.

@testable import OpenSkyActorsInterface
@testable import OpenSkyCombat
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyMagicInterface
import OpenSkyPerceptionInterface
import OpenSkyPhysics
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct CombatEmptyWorldTests {
    private static let foe = ReferenceKey.generated(7)
    private static let ally = ReferenceKey.generated(8)
    private static let door = CombatSearchDoor(
        key: .generated(9), place: .zero, standing: SIMD3(10, 0, 0)
    )
    private static let goal = CombatPickupGoal(CombatWeaponPlace(
        reference: .generated(10), item: FormID(0x800), point: .zero, isOnGround: true
    ))

    @Test func everyGroupMakesPeaceAndNobodySeeksAnArrest() {
        let peace = NoCombatPeace()
        #expect(peace.mayYield)
        #expect(!peace.surrender(to: [Self.foe]))
        #expect(!peace.refusesPeace(Self.foe))
        #expect(!peace.isBitter(Self.foe, toward: Self.ally, foughtByOther: true))
        peace.resumeResistance()
        peace.forgiveCrimes(against: [Self.foe])
        peace.calmBystanders()
        peace.sayPeace(Self.foe)
    }

    @Test func nothingLiesAbout() {
        let pickups = NoCombatPickups()
        let finder = CombatActorObservation(key: Self.foe, feet: .zero)
        #expect(!pickups.mayPickUp(Self.foe))
        #expect(pickups.walkLength(of: Self.foe, CombatWalk(to: .zero)) == nil)
        #expect(!pickups.isThere(Self.goal))
        #expect(pickups.play(Self.goal, by: Self.foe) == .none)
        #expect(pickups.take(Self.goal, by: Self.foe, asTeammate: false) == .gone)
        #expect(pickups.found(by: finder, within: 768, against: .player).isEmpty)
        #expect(pickups.weapons(near: .zero, within: 768, for: Self.foe).isEmpty)
        #expect(pickups.staff(FormID(0x801), of: Self.foe) == nil)
    }

    @Test func nobodySeesACrime() {
        let witnesses = NoCombatWitnesses()
        let event = CombatWitnessEvent(.attack, by: .player, on: Self.foe)
        #expect(!witnesses.isEvent(event))
        #expect(witnesses.witnesses(of: event).isEmpty)
        #expect(witnesses.facts(of: Self.ally, about: event) == nil)
        witnesses.turnAngry(Self.ally)
        witnesses.sayFriendDied(Self.ally)
    }

    @Test func nobodyNoticesAnybody() {
        let groups = NoCombatGroups()
        groups.mergeRecords(of: 1, into: 2)
        groups.copyRecords(of: 1, to: 2)
        groups.startFlight(of: Self.foe, from: .player)
        #expect(groups.record(of: .player, group: 2) == CombatTargetRecord())
        #expect(!groups.notices(.player, by: Self.foe))
        #expect(!groups.isInFlight(Self.foe))
        #expect(!groups.playerDetects(Self.foe))
        #expect(groups.sight(of: .player, by: Self.foe) == CombatTargetSight())
        #expect(groups.place(of: .player, for: Self.foe) == CombatTargetPlace())
        #expect(!groups.shareSpecialCombat(Self.foe, Self.ally))
        #expect(!groups.isAngry(Self.foe))
        #expect(!groups.staysInFight(Self.foe))
    }

    @Test func noDoorLeadsOut() {
        let flight = NoCombatFlight()
        #expect(flight.doors(for: Self.foe).isEmpty)
        #expect(!flight.leave(Self.foe, by: Self.door))
        #expect(flight.firstReached(of: Self.foe, among: [.zero], avoiding: []) == nil)
        flight.sayFleeLine(Self.foe, to: .player)
        let search = NoCombatSearch()
        search.fadeOut(Self.foe)
        search.comeBack(Self.foe)
        #expect(!search.isIndoors)
        #expect(search.doors(for: Self.foe).isEmpty)
        #expect(search.tiles(in: NavigationSearchArea(centre: .zero, radius: 100)).isEmpty)
    }

    @Test func nobodyCasts() {
        let magic = NoCombatMagic()
        #expect(magic.caster(of: Self.foe) == nil)
        #expect(magic.facts(of: Self.foe, against: .player).items.isEmpty)
        #expect(!magic.begin(in: .left, dual: false, by: Self.foe))
        #expect(!magic.release(in: .left, by: Self.foe))
        #expect(!magic.shout(.generated(1), by: Self.foe))
        #expect(!magic.drink(FormID(1), by: Self.foe))
        magic.stop(in: .left, by: Self.foe)
        #expect(!magic.isDark(for: Self.foe))
        #expect(!magic.hasShotOnItsWay(to: Self.foe))
        #expect(!magic.shoutAim(of: Self.foe, with: .generated(20)).tracksHead)
    }
}
