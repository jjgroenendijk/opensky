// The cost of a charged spell is taken evenly, and each kind of break-off returns or loses
// it. See docs/skyrim/magic/spellcasting.md#the-cast.

@testable import OpenSkyActors
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyMagic
import OpenSkyMagicFixtures
@testable import OpenSkyMagicInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct CasterPaymentTests {
    @MainActor
    private struct Rig {
        let runtime: CasterRuntime
        let values: ActorValueRuntime

        var magicka: Float {
            values.current(of: .player).magicka
        }
    }

    /// A player with 100 `Magicka` and a spell of cost 20 and 0.5 s charge in the right hand.
    private static func rig() throws -> Rig {
        let store = WorldStateStore()
        let (spellbook, _) = try SpellbookFixture.runtime(store: store)
        let values = SpellbookFixture.values(store: store)
        let runtime = CasterRuntime(
            spellbook: spellbook, values: values, world: FakeCasterWorld()
        )
        let key = SpellbookFixture.key(SpellbookFixture.Spell.fastHealing)
        spellbook.learn(key, on: .player)
        try spellbook.equip(key, in: .right, on: .player)
        return Rig(runtime: runtime, values: values)
    }

    private static func isNear(_ value: Float, _ other: Float) -> Bool {
        abs(value - other) < 0.05
    }

    @Test func theCostIsTakenEvenlyOverTheCharge() throws {
        let rig = try Self.rig()
        rig.runtime.begin(.right, on: .player)
        #expect(rig.magicka == 100)
        rig.runtime.advance(delta: 0.25, on: .player)
        #expect(Self.isNear(rig.magicka, 90))
        rig.runtime.advance(delta: 0.25, on: .player)
        #expect(Self.isNear(rig.magicka, 80))
        #expect(rig.runtime.phase(of: .right) == .ready)
        rig.runtime.advance(delta: 5, on: .player)
        rig.runtime.release(.right, on: .player)
        #expect(Self.isNear(rig.magicka, 80))
    }

    @Test func anEarlyReleaseGivesThePaidPartBack() throws {
        let rig = try Self.rig()
        rig.runtime.begin(.right, on: .player)
        rig.runtime.advance(delta: 0.25, on: .player)
        rig.runtime.release(.right, on: .player)
        #expect(Self.isNear(rig.magicka, 100))
    }

    @Test(arguments: [(false, Float(100)), (true, 80)])
    func aGraphInterruptLosesThePaymentOnlyInAStagger(
        isStaggered: Bool, magicka: Float
    ) throws {
        let rig = try Self.rig()
        rig.runtime.begin(.right, on: .player)
        rig.runtime.advance(delta: 0.5, on: .player)
        rig.runtime.hearGraphEvent("InterruptCast", on: .player, isStaggered: isStaggered)
        #expect(rig.runtime.phase(of: .right) == .idle)
        #expect(Self.isNear(rig.magicka, magicka))
    }

    @Test func puttingTheMagicAwayEndsTheCastAndGivesThePaidPartBack() throws {
        let rig = try Self.rig()
        rig.runtime.begin(.right, on: .player)
        rig.runtime.advance(delta: 0.5, on: .player)
        #expect(rig.runtime.phase(of: .right) == .ready)
        rig.runtime.hearGraphEvent("weaponSheathe", on: .player, isStaggered: false)
        #expect(rig.runtime.phase(of: .right) == .idle)
        #expect(Self.isNear(rig.magicka, 100))
    }

    @Test func aScriptsInterruptLosesThePaidPart() throws {
        let rig = try Self.rig()
        rig.runtime.begin(.right, on: .player)
        rig.runtime.advance(delta: 0.25, on: .player)
        #expect(rig.runtime.interruptCasts(on: .player) == 1)
        #expect(Self.isNear(rig.magicka, 90))
    }

    @Test func tooLittleMagickaForTheRestBreaksTheCastOffAndReturnsNothing() throws {
        let rig = try Self.rig()
        rig.runtime.begin(.right, on: .player)
        rig.runtime.advance(delta: 0.25, on: .player)
        rig.values.set(.magicka, to: 5, on: .player)
        rig.runtime.advance(delta: 0.1, on: .player)
        #expect(rig.runtime.phase(of: .right) == .idle)
        #expect(Self.isNear(rig.magicka, 5))
        #expect(rig.runtime.takePlayerFailures().isEmpty)
    }

    @Test func anotherSpellInTheHandGivesThePaidPartBack() throws {
        let rig = try Self.rig()
        let held = CastingIntent(rightHeld: true, deltaTime: 0.1)
        rig.runtime.acceptFrame(held, on: .player)
        #expect(rig.magicka < 100)
        let other = SpellbookFixture.key(SpellbookFixture.Spell.flames)
        rig.runtime.spellbook.learn(other, on: .player)
        try rig.runtime.spellbook.equip(other, in: .right, on: .player)
        rig.runtime.acceptFrame(held, on: .player)
        #expect(rig.runtime.phase(of: .right) == .idle)
        #expect(Self.isNear(rig.magicka, 100))
    }

    @Test func theChargeWaitsForTheGraphsBeginCast() throws {
        let rig = try Self.rig()
        rig.runtime.waitsForBeginCast = { _ in true }
        rig.runtime.begin(.right, on: .player)
        rig.runtime.advance(delta: 60, on: .player)
        #expect(rig.runtime.phase(of: .right) == .charging)
        #expect(rig.magicka == 100)
        rig.runtime.hearGraphEvent("BeginCastLeft", on: .player, isStaggered: false)
        rig.runtime.advance(delta: 0.5, on: .player)
        #expect(rig.runtime.phase(of: .right) == .charging)
        rig.runtime.hearGraphEvent("begincastright", on: .player, isStaggered: false)
        rig.runtime.advance(delta: 0.5, on: .player)
        #expect(rig.runtime.phase(of: .right) == .ready)
    }

    /// A spell with no charge time is ready at the event itself.
    @Test func aSpellWithNoChargeTimeAlsoWaitsForBeginCast() throws {
        let rig = try Self.rig()
        let healing = SpellbookFixture.key(SpellbookFixture.Spell.healing)
        rig.runtime.spellbook.learn(healing, on: .player)
        try rig.runtime.spellbook.equip(healing, in: .left, on: .player)
        rig.runtime.waitsForBeginCast = { _ in true }
        rig.runtime.begin(.left, on: .player)
        #expect(rig.runtime.phase(of: .left) == .charging)
        rig.runtime.hearGraphEvent("BeginCastLeft", on: .player, isStaggered: false)
        #expect(rig.runtime.phase(of: .left) == .concentrating)
    }
}
