// `DoCombatSpellApply`: a disease rolls and is contracted without a cast, and any other
// spell needs the caster runtime. See docs/skyrim/magic/diseases.md.

import OpenSkyFeaturesTesting
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
import OpenSkyScriptingInterface
import Testing

@MainActor
struct PapyrusNativeCombatSpellApplyTests {
    private typealias Spells = SpellbookFixture

    private func apply(
        _ spell: ReferenceKey, in fixture: PapyrusNativeReferenceFixture
    ) -> PapyrusNativeResult {
        let world = fixture.session.world
        return fixture.registry.invoke(PapyrusWorldFixture.methodCall(
            "Actor", "DoCombatSpellApply", receiver: fixture.receiver,
            arguments: [.object(world.objectHandle(for: spell)), .object(fixture.receiver)]
        ))
    }

    @Test func aDiseaseIsRolledInsteadOfCast() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        let disease = Spells.spell(
            formID: 0x0A10, editorID: "Rockjoint", equipType: Spells.Slot.eitherHand,
            spit: Spells.spit(type: 1, chargeTime: 0, casting: 0, delivery: 0)
        )
        let plain = Spells.spell(
            formID: 0x0A11, editorID: "Sparks", equipType: Spells.Slot.eitherHand,
            spit: Spells.spit(type: 0, chargeTime: 0, casting: 1, delivery: 0)
        )
        let caster = FakeSpellCaster()
        caster.spellbook.spells = try SpellStore(
            index: Spells.index(extraRecords: [disease, plain])
        )
        fixture.session.bridge.natives.magic.casterRuntime = { caster }

        let casts = FakeScriptedCasts()
        fixture.session.bridge.natives.magic.scriptCasts = { casts }

        #expect(apply(Spells.key(0x0A10), in: fixture) == .returned(.none))
        #expect(casts.casts.isEmpty)
        #expect(apply(Spells.key(0x0A11), in: fixture) == .returned(.none))
        #expect(casts.casts.map(\.spell) == [Spells.key(0x0A11)])
        #expect(casts.casts.first?.isCombatApply == true)
    }

    @Test func preloadAndUnloadHoldTheArtOfTheSpell() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        var holds: [Bool] = []
        fixture.session.bridge.natives.magic.holdSpellArt = { spell, isHeld in
            #expect(spell == Spells.key(0x0A11))
            holds.append(isHeld)
        }
        let spell = fixture.session.world.objectHandle(for: Spells.key(0x0A11))
        for name in ["Preload", "Preload", "Unload"] {
            #expect(fixture.registry.invoke(PapyrusWorldFixture.methodCall(
                "Spell", name, receiver: spell, arguments: []
            )) == .returned(.none))
        }
        #expect(holds == [true, true, false])
    }

    /// `Scroll.Cast` casts like a spell, then takes one scroll from an actor who has one.
    @Test func aCastScrollIsUsedUp() throws {
        let fixture = try PapyrusNativeReferenceFixture.make()
        let casts = FakeScriptedCasts()
        let inventory = FakeScriptInventory()
        fixture.session.bridge.natives.magic.scriptCasts = { casts }
        fixture.session.bridge.ports.inventory = inventory
        let scroll = fixture.session.world.objectHandle(
            for: .plugin(name: PapyrusWorldFixture.pluginName, objectID: 0x0A20)
        )
        let call = PapyrusWorldFixture.methodCall(
            "Scroll", "Cast", receiver: scroll,
            arguments: [.object(fixture.session.world.objectHandle(for: .player))]
        )
        #expect(fixture.registry.invoke(call) == .returned(.none))
        #expect(inventory.calls.isEmpty, "none carried")
        inventory.held = 2
        #expect(fixture.registry.invoke(call) == .returned(.none))
        #expect(casts.casts.count == 2)
        #expect(inventory.calls.map(\.count) == [1])

        casts.refusal = .permanentSpell
        guard case .failed = fixture.registry.invoke(call) else {
            Issue.record("a refused cast logs its reason")
            return
        }
        #expect(inventory.calls.count == 1)
    }
}
