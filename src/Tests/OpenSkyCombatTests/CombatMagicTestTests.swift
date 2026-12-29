// The test of each kind of magic item (docs/skyrim/combat/magic-choice.md#the-test-of-each-kind).

@testable import OpenSkyCombat
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyMagicInterface
import Testing

struct CombatMagicTestTests {
    private typealias Fixture = CombatMagicFixture

    /// A caster with enough `Magicka`, 100 units from a swordsman that faces it.
    private static var near: CombatMagicSituation {
        var now = CombatMagicSituation()
        now.target.range = 141
        now.target.facesCaster = true
        now.distance = 100
        now.radii = 40
        now.magicka = 100
        return now
    }

    private static func passes(
        _ kind: CombatMagicKind, duration: Float = 0, area: Float = 0,
        _ change: (inout CombatMagicSituation) -> Void = { _ in }
    ) -> Bool {
        var now = near
        change(&now)
        return CombatMagicTest.passes(
            Fixture.spell(kind, duration: duration, area: area), in: now
        )
    }

    @Test func aFleeingFighterUsesOnlyWhatHelpsItAway() {
        #expect(!Self.passes(.attack) { $0.flees = true })
        #expect(!Self.passes(.summon) { $0.flees = true })
        #expect(Self.passes(.invisibility) { $0.flees = true })
        #expect(Self.passes(.ward) { $0.flees = true })
    }

    @Test func aPausedKindWaits() {
        #expect(Self.passes(.summon))
        #expect(!Self.passes(.summon) { $0.pauses[.summon] = 1 })
    }

    @Test func aRestoreWaitsForTheShareOfTheStyle() {
        let limits = CombatRestoreLimits(defensive: 1)
        #expect(limits.health == 0.5)
        #expect(limits.magicka == 0.4)
        #expect(CombatRestoreLimits(defensive: .nan).health == 0)
        for (share, passes) in [(Float(0.49), true), (0.5, false)] {
            #expect(Self.passes(.restoreHealth) {
                $0.restoreLimits = limits
                $0.healthShare = share
            } == passes)
        }
        #expect(Self.passes(.restoreHealth) { $0.bleedsOut = true })
        #expect(Self.passes(.restoreMagicka) {
            $0.restoreLimits = limits
            $0.magickaShare = 0.39
        })
    }

    @Test func aWardNeedsAFacingTargetNearItsReach() {
        #expect(Self.passes(.ward))
        #expect(!Self.passes(.ward) { $0.magickaShare = 0.5 })
        #expect(!Self.passes(.ward) { $0.target.facesCaster = false })
        #expect(!Self.passes(.ward) { $0.target.range = nil })
        #expect(!Self.passes(.ward) { $0.distance = 141 + 40 + 384 })
        #expect(Self.passes(.ward, duration: 20) { $0.target.facesCaster = false })
        #expect(!Self.passes(.ward, duration: 20) { $0.unseenSeconds = 4 })
    }

    @Test func aLongArmourSpellIsCastFromAfar() {
        #expect(Self.passes(.armour, duration: 10) { $0.distance = 436 })
        #expect(!Self.passes(.armour, duration: 10) { $0.distance = 437 })
        #expect(Self.passes(.armour, duration: 30) { $0.distance = 4000 })
    }

    /// An area of 10 feet reaches 220 + 128 = 348 units.
    @Test func aCloakNeedsItsTargetNear() {
        #expect(Self.passes(.cloak, area: 10) { $0.distance = 347 })
        #expect(!Self.passes(.cloak, area: 10) { $0.distance = 348 })
        #expect(Self.passes(.cloak, duration: 60, area: 10) {
            $0.distance = 2000
            $0.target.preferred = 100
        })
        #expect(!Self.passes(.cloak, duration: 60, area: 10) {
            $0.distance = 2000
            $0.target.preferred = 1000
        })
    }

    @Test func aShortSummonNeedsASeenTargetAndALongOneADetectedTarget() {
        #expect(Self.passes(.summon, duration: 30) { $0.unseenSeconds = 3 })
        #expect(!Self.passes(.summon, duration: 30) { $0.unseenSeconds = 3.1 })
        #expect(Self.passes(.summon, duration: 60) { $0.unseenSeconds = 10 })
        #expect(!Self.passes(.summon, duration: 60) { $0.isDetectedByGroup = false })
    }

    @Test func aReanimatedCasterRaisesNobody() {
        #expect(Self.passes(.reanimate))
        #expect(!Self.passes(.reanimate) { $0.isReanimated = true })
    }

    @Test func aLightHelpsOnlyASearchInTheDark() {
        #expect(!Self.passes(.light))
        #expect(!Self.passes(.light) { $0.isSearching = true })
        #expect(Self.passes(.light) {
            $0.isSearching = true
            $0.isDark = true
        })
    }

    private static func attack(maximum: Float, score: Float = 10) -> CombatEquipmentEntry {
        var entry = CombatEquipmentEntry(
            item: .weapon(FormID(9)), slots: .rightHand, itemClass: .attack, score: score, order: 0
        )
        entry.range = .melee(reach: maximum)
        entry.isMelee = true
        return entry
    }

    @Test func hidingHelpsAMeleeFighterFarFromItsTarget() {
        let sword = Self.attack(maximum: 141)
        #expect(!Self.passes(.invisibility) { $0.distance = 1025 })
        #expect(Self.passes(.invisibility) {
            $0.distance = 1025
            $0.bestAttack = sword
        })
        #expect(!Self.passes(.invisibility) {
            $0.distance = 1024
            $0.bestAttack = sword
        })
        #expect(!Self.passes(.invisibility) {
            $0.distance = 1025
            $0.bestAttack = sword
            $0.outsideArea = 10
        })
    }

    @Test func aBoundWeaponMustBeatTheBestAttackAndReachTheTarget() {
        var item = Fixture.spell(.boundWeapon, duration: 120)
        var now = Self.near
        now.bestAttack = Self.attack(maximum: 141, score: 10)
        #expect(!CombatMagicTest.passes(item, in: now), "it makes no weapon")
        item.boundWeapon = CombatCarriedWeapon(
            item: FormID(5), profile: .unarmed, flags: .boundWeapon, isEquipped: false
        )
        item.boundScore = 10
        item.boundReach = 141
        #expect(!CombatMagicTest.passes(item, in: now))
        item.boundScore = 11
        #expect(CombatMagicTest.passes(item, in: now))
        now.distance = 141 + 1024
        #expect(!CombatMagicTest.passes(item, in: now))
        now.distance = 100
        now.unreachable = 200
        #expect(!CombatMagicTest.passes(item, in: now))
    }

    @Test func aDisarmNeedsAWeaponToTake() {
        #expect(!Self.passes(.disarm))
        #expect(Self.passes(.disarm) { $0.target.holdsWeapon = true })
        #expect(!Self.passes(.disarm) {
            $0.target.holdsWeapon = true
            $0.distance = 141 + 40 + 256
        })
        #expect(Self.passes(.paralysis) { $0.distance = 564 })
        #expect(!Self.passes(.paralysis) { $0.distance = 565 })
    }

    // MARK: - Paying

    @Test func aSpellPaysWithMagickaAndAStaffWithItsCharge() {
        var now = Self.near
        now.magicka = 20
        now.staffCharge = 10
        #expect(!CombatMagicTest.canPay(Fixture.spell(), now))
        #expect(!CombatMagicTest.canPay(Fixture.staff(), now))
        #expect(CombatMagicTest.canPay(Fixture.potion(), now))
        now.magicka = 21
        now.staffCharge = 11
        #expect(CombatMagicTest.canPay(Fixture.spell(), now))
        #expect(CombatMagicTest.canPay(Fixture.staff(), now))
        var running = Fixture.spell(.command)
        running.isActive = true
        #expect(!CombatMagicTest.passes(running, in: now))
        running.isConcentration = true
        #expect(CombatMagicTest.passes(running, in: now))
    }

    // MARK: - The loop's own test

    @Test func aWardWaitsForAThreatAndAStaggerForAnAttack() {
        var now = Self.near
        #expect(!CombatMagicTest.mayCast(Fixture.spell(.ward), in: now))
        now.secondsSinceThreat = 0
        #expect(CombatMagicTest.mayCast(Fixture.spell(.ward), in: now))
        let stagger = Fixture.spell(.stagger)
        now.distance = 40 + 256
        #expect(!CombatMagicTest.mayCast(stagger, in: now))
        now.target.isAttacking = true
        #expect(CombatMagicTest.mayCast(stagger, in: now))
        now.target.isStaggered = true
        #expect(!CombatMagicTest.mayCast(stagger, in: now))
        #expect(CombatMagicTest.mayCast(Fixture.spell(.attack), in: now))
        var blocked = Fixture.spell(.attack)
        blocked.conditionsPass = false
        #expect(!CombatMagicTest.mayCast(blocked, in: now))
    }

    @Test func aHeldSpellRunsWhileItsReasonLasts() {
        var now = Self.near
        now.secondsSinceThreat = 1
        func goesOn(_ kind: CombatMagicKind, area: Float = 0, after seconds: Float = 5) -> Bool {
            CombatMagicTest.goesOn(Fixture.spell(kind, area: area), for: seconds, in: now)
        }
        #expect(goesOn(.ward))
        #expect(goesOn(.stagger))
        #expect(goesOn(.armour))
        #expect(goesOn(.cloak, area: 10))
        #expect(!goesOn(.light))
        #expect(!goesOn(.restoreHealth))
        #expect(goesOn(.restoreMagicka, after: 1.9))
        #expect(goesOn(.command))
        now.secondsSinceThreat = 1.1
        now.distance = 2000
        now.target.isStaggered = true
        now.isSearching = true
        now.healthShare = 0.2
        #expect(!goesOn(.ward))
        #expect(!goesOn(.stagger))
        #expect(!goesOn(.armour))
        #expect(!goesOn(.cloak, area: 10))
        #expect(goesOn(.light))
        #expect(goesOn(.restoreHealth))
    }
}
