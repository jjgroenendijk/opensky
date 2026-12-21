// The spells a dragon rider casts: the allowed list, then the refused list, then only
// aimed spells.

import Foundation
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyMagic
import OpenSkyMagicInterface
import Testing

@MainActor
struct FlyingMountSpellRulesTests {
    private static let summonEffect: UInt32 = 0x0900
    private static let summon: UInt32 = 0x0910
    private static let fireStorm: UInt32 = 0x0920
    private static let rune: UInt32 = 0x0930
    private static let grandHealing: UInt32 = 0x0940

    private func store() throws -> SpellStore {
        typealias Fixture = SpellbookFixture
        let extra = [
            Fixture.magicEffect(
                formID: Self.summonEffect, editorID: "SummonFamiliar",
                data: Fixture.effectData(archetype: 18)
            ),
            Fixture.spell(
                formID: Self.summon, editorID: "ConjureFamiliar",
                equipType: Fixture.Slot.eitherHand,
                spit: Fixture.spit(type: 0, chargeTime: 0.5, casting: 1, delivery: 4),
                effects: [.init(Self.summonEffect, 1, 60)]
            ),
            Fixture.spell(
                formID: Self.fireStorm, editorID: "FireStorm", equipType: Fixture.Slot.bothHands,
                spit: Fixture.spit(type: 0, chargeTime: 2, casting: 1, delivery: 0),
                effects: [.init(Fixture.fireDamage, 100, 0, area: 50)]
            ),
            Fixture.spell(
                formID: Self.rune, editorID: "FireRune", equipType: Fixture.Slot.eitherHand,
                spit: Fixture.spit(type: 0, chargeTime: 1, casting: 1, delivery: 4),
                effects: [.init(Fixture.fireDamage, 60, 0)]
            ),
            Fixture.spell(
                formID: Self.grandHealing, editorID: "GrandHealing",
                equipType: Fixture.Slot.eitherHand,
                spit: Fixture.spit(type: 0, chargeTime: 1, casting: 1, delivery: 0),
                effects: [.init(Fixture.restoreHealth, 100, 0, area: 15)]
            )
        ]
        return try SpellStore(index: Fixture.index(extraRecords: extra))
    }

    @Test func onlyAimedSpellsPassWithoutTheLists() throws {
        let spells = try store()
        for name in ["Fireball", "Firebolt"] {
            let spell = try #require(spells.spell(editorID: name))
            #expect(FlyingMountSpellRules.allows(spell, lists: .init()), "\(name)")
        }
        for name in ["ConjureFamiliar", "FireStorm", "FireRune", "Healing", "GrandHealing"] {
            let spell = try #require(spells.spell(editorID: name))
            #expect(!FlyingMountSpellRules.allows(spell, lists: .init()), "\(name)")
        }
    }

    /// The allowed list wins over the refused list, and the refused list over the aim.
    @Test func theListsComeBeforeTheAim() throws {
        let spells = try store()
        let healing = try #require(spells.spell(editorID: "GrandHealing"))
        let fireball = try #require(spells.spell(editorID: "Fireball"))
        let lists = FlyingMountSpellLists(
            allowed: [healing.id], refused: [healing.id, fireball.id]
        )
        #expect(FlyingMountSpellRules.allows(healing, lists: lists))
        #expect(!FlyingMountSpellRules.allows(fireball, lists: lists))
    }

    /// Diseases, abilities, and poisons are never refused.
    @Test func otherTypesPass() throws {
        let fire = try #require(try store().spell(editorID: "FireRune"))
        #expect(FlyingMountSpellRules.allows(
            [fire.id], type: .disease, delivery: .touch, lists: .init()
        ))
        #expect(!FlyingMountSpellRules.allows(
            [fire.id], type: .voice, delivery: .selfTarget, lists: .init()
        ))
    }

    @Test func theRefusalShowsTheDragonbornMessage() {
        #expect(CastNoticeText.notice(for: .notFromFlyingMount) == .flyingMountNoCast)
        #expect(CastNoticeText.flyingMountNoCast.rawValue == "sTESVDLC2FlyingDragonNoCastMessage")
    }

    /// A shout's own place on the lists decides whether a rider may use it.
    @Test func aShoutFollowsTheListsThenItsFirstSpellsDelivery() throws {
        let file = try ShoutPluginFixture.plugin()
        let shouts = ShoutStore(plugins: [("Base.esm", file)])
        let shout = try #require(shouts.shout(editorID: "FireBreath"))
        #expect(!FlyingMountSpellRules.allows(shout, lists: .init(refused: [shout.id])))
        var lists = FlyingMountSpellLists()
        lists.allowed = [shout.id]
        #expect(FlyingMountSpellRules.allows(shout, lists: lists))
    }
}
