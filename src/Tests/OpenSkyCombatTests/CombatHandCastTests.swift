// The magic loop of one hand: the chance, the hold, the dual cast, and what ends a held spell
// (docs/skyrim/combat/npc-casting.md#the-loop-of-one-hand).

@testable import OpenSkyCombat
import OpenSkyMagicInterface
import Testing

struct CombatHandCastTests {
    private typealias Fixture = CombatMagicFixture

    private static func step(
        _ cast: inout CombatHandCast, _ inputs: CombatCastInputs, seconds: Float = 0.01,
        aims: Bool = true, roll: Float = 0
    ) -> CombatCastOrder? {
        cast.step(by: seconds, inputs, aims: { _ in aims }, roll: { roll })
    }

    /// A hand that holds a charged `item`, before its first try to release it.
    private static func held(_ item: CombatMagicItem) -> (CombatHandCast, CombatCastInputs) {
        var cast = CombatHandCast()
        cast.began()
        var inputs = CombatCastInputs(item: item)
        inputs.phase = .ready
        _ = step(&cast, inputs)
        return (cast, inputs)
    }

    @Test func theStyleDecidesHowOftenAnAttackSpellStarts() {
        let bolt = Fixture.bolt()
        #expect(CombatHandCast.chance(of: bolt, offensive: 0) == 0.05)
        #expect(CombatHandCast.chance(of: bolt, offensive: 1) == 0.75)
        let flames = Fixture.bolt(isHeld: true)
        #expect(CombatHandCast.chance(of: flames, offensive: 0) == 0.25)
        #expect(CombatHandCast.chance(of: flames, offensive: 1) == 1)
        #expect(CombatHandCast.chance(of: Fixture.spell(.ward), offensive: 0) == 1)
        #expect(CombatHandCast.chance(of: bolt, offensive: .nan) == 0.05)
    }

    @Test func aFailedRollWaitsAQuarterSecond() {
        var cast = CombatHandCast()
        var inputs = CombatCastInputs(item: Fixture.bolt())
        inputs.offensive = 1
        #expect(Self.step(&cast, inputs, roll: 0.8) == nil)
        #expect(Self.step(&cast, inputs, seconds: 0.2) == nil)
        #expect(Self.step(&cast, inputs, seconds: 0.05) == .begin(dual: false, orSingle: false))
    }

    @Test func everyTestMustPassForAStart() {
        let changes: [(inout CombatCastInputs) -> Void] = [
            { $0.isReady = false }, { $0.passes = false }, { $0.isInRange = false },
            { $0.isVoiceBusy = true }, { $0.phase = .charging }
        ]
        for change in changes {
            var cast = CombatHandCast()
            var inputs = CombatCastInputs(item: Fixture.bolt())
            change(&inputs)
            #expect(Self.step(&cast, inputs) == nil)
        }
        var cast = CombatHandCast()
        var staff = CombatCastInputs(item: Fixture.staff())
        staff.isVoiceBusy = true
        #expect(Self.step(&cast, staff) != nil, "a staff does not wait for the voice")
    }

    /// Only a held spell must see and aim before it starts.
    @Test func aHeldSpellStartsOnlyWithAClearAim() {
        var cast = CombatHandCast()
        var inputs = CombatCastInputs(item: Fixture.bolt(isHeld: true))
        #expect(Self.step(&cast, inputs, aims: false) == nil)
        inputs.isInSight = false
        #expect(Self.step(&cast, inputs, seconds: 1) == nil)
        inputs.isInSight = true
        #expect(Self.step(&cast, inputs, seconds: 1) != nil)
        cast = CombatHandCast()
        #expect(Self.step(&cast, CombatCastInputs(item: Fixture.bolt()), aims: false) != nil)
    }

    @Test func aChargedSpellIsHeldAndThenWaitsForItsAim() {
        var (cast, inputs) = Self.held(Fixture.bolt())
        #expect(cast.stage == .held(seconds: 0.1))
        #expect(Self.step(&cast, inputs, seconds: 0.2, aims: false) == nil)
        #expect(cast.stage == .held(seconds: 0.25))
        #expect(Self.step(&cast, inputs, seconds: 0.3) == .release)
        #expect(!cast.needsReads)
        inputs.phase = .idle
        #expect(Self.step(&cast, inputs) == nil)
        #expect(!cast.isCasting)
        #expect(cast.wait == 0)
    }

    @Test func theHoldIsShorterNearTheTargetAndShortestForOtherSpells() {
        var inputs = CombatCastInputs(item: Fixture.bolt())
        #expect(CombatHandCast.holdSeconds(inputs) { 1 } == 1.5)
        inputs.isNear = true
        #expect(CombatHandCast.holdSeconds(inputs) { 1 } == 0.5)
        #expect(CombatHandCast.holdSeconds(inputs) { 0 } == 0.1)
        inputs = CombatCastInputs(item: Fixture.spell(.summon))
        #expect(CombatHandCast.holdSeconds(inputs) { 1 } == 0.01)
    }

    @Test func aSpellThatEndsInTheHandWaitsBeforeTheNextTry() {
        var (cast, inputs) = Self.held(Fixture.bolt())
        inputs.phase = .idle
        #expect(Self.step(&cast, inputs) == nil)
        #expect(cast.stage == .waiting)
        #expect(cast.wait == 0.25)
    }

    // MARK: - Two hands

    @Test func aDualCastWaitsForTheRightHand() {
        var cast = CombatHandCast()
        var inputs = CombatCastInputs(item: Fixture.bolt())
        inputs.offensive = 1
        inputs.dual = CombatDualInputs(otherPhase: .charging)
        #expect(Self.step(&cast, inputs) == nil)
        #expect(cast.stage == .awaitingRight(orSingle: true))
        inputs.dual = CombatDualInputs(otherPhase: .concentrating, otherSeconds: 2.5)
        #expect(Self.step(&cast, inputs) == nil)
        inputs.dual = CombatDualInputs(otherPhase: .concentrating, otherSeconds: 2.6)
        #expect(Self.step(&cast, inputs) == .begin(dual: true, orSingle: true))
        inputs.dual = nil
        #expect(Self.step(&cast, inputs) == nil)
        #expect(cast.stage == .waiting, "the right hand changed its spell")
    }

    @Test func aDualCastThatCannotBePaidIsASingleOne() {
        var cast = CombatHandCast()
        var inputs = CombatCastInputs(item: Fixture.bolt())
        inputs.dual = CombatDualInputs(canPay: false)
        #expect(Self.step(&cast, inputs) == .begin(dual: false, orSingle: false))
        cast.refused()
        #expect(cast.wait == 0.25)
    }

    // MARK: - Held spells

    private static func running(
        offensive: Float = 0, roll: Float = 0, item: CombatMagicItem = Fixture.bolt(isHeld: true)
    ) -> (CombatHandCast, CombatCastInputs) {
        var cast = CombatHandCast()
        cast.began()
        var inputs = CombatCastInputs(item: item)
        inputs.offensive = offensive
        inputs.phase = .concentrating
        _ = step(&cast, inputs, roll: roll)
        return (cast, inputs)
    }

    @Test func aHeldAttackRunsFourSecondsAndLongerForABoldStyle() {
        var (cast, inputs) = Self.running()
        #expect(Self.step(&cast, inputs, seconds: 3.9) == nil)
        #expect(cast.runningSeconds == 3.9)
        #expect(Self.step(&cast, inputs, seconds: 0.3) == .stop)
        #expect(cast.wait == 0.5)
        (cast, inputs) = Self.running(offensive: 1, roll: 1)
        #expect(Self.step(&cast, inputs, seconds: 9.9) == nil)
        #expect(Self.step(&cast, inputs, seconds: 0.3) == .stop)
    }

    @Test func aHeldAttackStopsWhenItsAimIsLost() {
        var (cast, inputs) = Self.running()
        #expect(Self.step(&cast, inputs, seconds: 0.9, aims: false) == nil, "the first check")
        #expect(Self.step(&cast, inputs, seconds: 0.2, aims: false) == .stop)
        (cast, inputs) = Self.running(item: Self.heldWard)
        inputs.goesOn = { $0 < 2 }
        #expect(Self.step(&cast, inputs, seconds: 1.5, aims: false) == nil)
        #expect(Self.step(&cast, inputs, seconds: 1) == .stop)
        #expect(cast.wait == 0)
    }

    private static var heldWard: CombatMagicItem {
        var ward = Fixture.spell(.ward)
        ward.isConcentration = true
        return ward
    }

    @Test func aSpellThatRunsOutWaitsLikeAStoppedOne() {
        var (cast, inputs) = Self.running(roll: 1)
        inputs.phase = .idle
        #expect(Self.step(&cast, inputs, roll: 1) == nil)
        #expect(cast.wait == 2.5)
        #expect(!cast.isCasting)
        cast.began()
        cast.reset()
        #expect(cast.stage == .waiting)
    }
}
