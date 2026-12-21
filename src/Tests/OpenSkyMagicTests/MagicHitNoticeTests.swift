// The notices of a refused spell and the spell that waits for the other hand.

import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyMagic
import OpenSkyMagicInterface
import Testing

@MainActor
struct MagicHitNoticeTests {
    private let texts = GameSettingTexts<MagicHitNoticeText>.vanilla

    private func notices(capped: Int, all: Bool, touch: Bool = false) -> [String] {
        MagicHitNoticeText.notices(
            for: SpellTargetRefusal(target: .player, levelCapRefusals: capped, refusedAll: all),
            names: ("Bandit", "Calm"), isTouch: touch, texts: texts
        )
    }

    @Test func aLevelCapSaysTheTargetIsTooPowerful() {
        #expect(notices(capped: 1, all: true) == ["Bandit is too powerful for Calm."])
    }

    /// One line for each entry the cap refused, also when another entry landed.
    @Test func eachCappedEntryShowsItsOwnLine() {
        #expect(notices(capped: 2, all: false)
            == Array(repeating: "Bandit is too powerful for Calm.", count: 2))
    }

    @Test func aWholeRefusalSaysResistedExceptByTouch() {
        #expect(notices(capped: 0, all: true) == ["Bandit resisted Calm."])
        #expect(notices(capped: 0, all: true, touch: true).isEmpty)
        #expect(notices(capped: 0, all: false).isEmpty)
    }

    /// An entry OpenSky does not carry out was still tried, so the target did not refuse all.
    @Test func anUnimplementedEntryCountsAsTried() {
        var tally = ActiveEffectRuntime.ApplicationTally()
        tally.refused = 1
        #expect(tally.refusedAll)
        tally.unimplemented = 1
        #expect(!tally.refusedAll)
        #expect(!ActiveEffectRuntime.ApplicationTally().refusedAll)
    }

    @Test func aSkippedPlanIsTalliedWithItsReason() {
        var tally = ActiveEffectRuntime.ApplicationTally()
        tally.noteUnimplemented(.unimplementedArchetype(.unknown13))
        #expect(tally.unimplemented == 1)
        #expect(tally.refused == 0)
        let reason = MagicEffectPlanFailure.unimplementedArchetype(.unknown13)
        #expect(tally.outcomes == ["planSkip: \(reason)"])
    }

    @Test func aSelfInvisibilitySpellWaitsForTheOtherHand() throws {
        typealias Fixture = SpellbookFixture
        let effect: UInt32 = 0x0A00
        let spell: UInt32 = 0x0A10
        let index = try Fixture.index(extraRecords: [
            Fixture.magicEffect(
                formID: effect, editorID: "InvisibilityEffect",
                data: Fixture.effectData(archetype: 11)
            ),
            Fixture.spell(
                formID: spell, editorID: "Invisibility", equipType: Fixture.Slot.eitherHand,
                spit: Fixture.spit(type: 0, chargeTime: 1, casting: 1, delivery: 0),
                effects: [.init(effect, 0, 30)]
            )
        ])
        let store = SpellStore(index: index)
        let invisibility = try #require(store.spell(editorID: "Invisibility"))
        let healing = try #require(store.spell(editorID: "Healing"))
        #expect(MultiCastRule.refuses(invisibility, otherHandCasting: true))
        #expect(!MultiCastRule.refuses(invisibility, otherHandCasting: false))
        #expect(!MultiCastRule.refuses(healing, otherHandCasting: true))
        #expect(CastNoticeText.notice(for: .castingAnother) == .castingAnother)
    }
}
