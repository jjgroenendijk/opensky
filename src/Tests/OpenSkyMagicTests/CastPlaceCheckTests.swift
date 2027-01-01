// The place of a cast at a location is tested every 200 ms while the cast runs, and only
// for the hand that started first.

import Foundation
import OpenSkyConditions
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyMagic
import OpenSkyMagicFixtures
import OpenSkyMagicInterface
import Testing

@MainActor
struct CastPlaceCheckTests {
    /// Fire and forget at a place, with a charge long enough to test the place twice.
    private static let runeID: UInt32 = 0x0700
    private static var rune: Data {
        SpellbookFixture.spell(
            formID: runeID, editorID: "SlowRune",
            equipType: SpellbookFixture.Slot.eitherHand,
            spit: SpellbookFixture.spit(type: 0, chargeTime: 30, casting: 1, delivery: 4),
            effects: [SpellbookFixture.EffectSpec(SpellbookFixture.fireDamage, 40, 0)]
        )
    }

    private let world = FakeMagicWorld()

    private func coordinator() throws -> MagicCoordinator {
        var data = MagicSessionData()
        data.casting = try MagicCastingData(
            spellbook: SpellbookFixture.runtime(extraRecords: [Self.rune]).0,
            values: FixedActorValues(),
            spellPluginName: SpellbookFixture.pluginName, baselines: nil
        )
        let coordinator = MagicCoordinator(world: world, data: data)
        let spellbook = try #require(coordinator.caster?.spellbook)
        try spellbook.equip(SpellbookFixture.key(Self.runeID), in: .right, on: .player)
        return coordinator
    }

    @Test func theFirstHandIsTestedEveryFifthOfASecond() {
        var check = CastPlaceCheck()
        #expect(check.advance(casting: [.right], delta: 0.1) == nil)
        #expect(check.advance(casting: [.left, .right], delta: 0.1) == .right)
        #expect(check.advance(casting: [.left, .right], delta: 0.1) == nil)
        #expect(check.advance(casting: [.left], delta: 0.1) == .left)
    }

    @Test func theEndOfTheLastCastClearsABadPlaceAtOnce() {
        var check = CastPlaceCheck()
        _ = check.advance(casting: [.right], delta: 0.2)
        check.record(isBad: true)
        #expect(check.advance(casting: [.right], delta: 0) == nil)
        #expect(check.isBad)
        #expect(check.advance(casting: [], delta: 0) == nil)
        #expect(!check.isBad)
    }

    /// The sky is a bad place. An actor or a loose item is one too, because the spell has a
    /// projectile. The ground is good.
    @Test func aHeldRuneIsBadWhereItCannotBePlaced() throws {
        let coordinator = try coordinator()
        let held = CastingIntent(rightHeld: true, deltaTime: 0.2)
        func step(_ intent: CastingIntent) -> Bool {
            _ = coordinator.frameStep.advanceCasting(intent, isPlayerControlled: true)
            return coordinator.castsAtBadPlace
        }
        #expect(step(held))
        world.aim.hitSomething = true
        world.aim.hitFixedSurface = true
        #expect(!step(held))
        world.aim.hitFixedSurface = false
        #expect(step(held))
        #expect(!step(CastingIntent(deltaTime: 0.01)))
    }
}
