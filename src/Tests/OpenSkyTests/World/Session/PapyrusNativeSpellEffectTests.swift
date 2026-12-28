// The spell natives' effect, dispel, and cast halves: does the effect list and
// the cast loop see what a script did. Split from PapyrusNativeSpellTests.swift
// for the type-body cap.

import Foundation
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyMagic
import OpenSkyMagicFixtures
@testable import OpenSkyMagicInterface
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
import OpenSkyScriptingInterface
import simd
import Testing

@MainActor
struct PapyrusNativeSpellEffectTests {
    private typealias Fixture = PapyrusNativeSpellTests.Fixture

    @discardableResult
    private func call(
        _ scriptName: String,
        _ functionName: String,
        _ fixture: Fixture,
        receiver: PapyrusObjectHandle?,
        arguments: [PapyrusValue] = [],
        returnType: PapyrusType = .none
    ) -> PapyrusNativeResult {
        fixture.registry.invoke(PapyrusWorldFixture.methodCall(
            scriptName, functionName, receiver: receiver,
            arguments: arguments, returnType: returnType
        ))
    }

    /// The object handle a script would hold for one of the fixture's records.
    private func spellHandle(
        _ objectID: UInt32,
        _ fixture: Fixture
    ) -> PapyrusValue {
        .object(fixture.session.world.objectHandle(for: SpellbookFixture.key(objectID)))
    }

    // MARK: - Effects

    /// One stored effect of `effect`, sourced to `spell`, on the fixture actor.
    private func applyEffect(
        _ effect: UInt32,
        from spell: UInt32,
        _ fixture: Fixture,
        mode: ActiveEffectMode = .modifier
    ) {
        let state = fixture.effects.runtime.state(of: fixture.holder)
        fixture.effects.runtime.write(
            state.adding(ActiveEffect(
                sequence: state.nextSequence,
                source: ActiveEffectSource(
                    kind: .spell, record: SpellbookFixture.key(spell)
                ),
                effect: SpellbookFixture.key(effect),
                mode: mode,
                isDetrimental: false,
                duration: 30,
                values: [ActiveEffectValue(index: 24, magnitude: 10)]
            )),
            for: fixture.holder
        )
    }

    @Test func hasMagicEffectAndItsKeywordVariantReadTheStoredEffects() throws {
        let fixture = try PapyrusNativeSpellTests.fixture()
        applyEffect(
            SpellbookFixture.restoreHealth,
            from: SpellbookFixture.Spell.fastHealing,
            fixture
        )
        #expect(call(
            "Actor", "HasMagicEffect", fixture, receiver: fixture.receiver,
            arguments: [spellHandle(SpellbookFixture.restoreHealth, fixture)],
            returnType: .boolean
        ) == .returned(.boolean(true)))
        #expect(call(
            "Actor", "HasMagicEffect", fixture, receiver: fixture.receiver,
            arguments: [spellHandle(SpellbookFixture.fireDamage, fixture)],
            returnType: .boolean
        ) == .returned(.boolean(false)))
        #expect(call(
            "Actor", "HasMagicEffectWithKeyword", fixture, receiver: fixture.receiver,
            arguments: [spellHandle(SpellbookFixture.restorationKeyword, fixture)],
            returnType: .boolean
        ) == .returned(.boolean(true)))
    }

    @Test func dispelSpellRemovesOnlyThatSpellsEffects() throws {
        let fixture = try PapyrusNativeSpellTests.fixture()
        applyEffect(
            SpellbookFixture.restoreHealth,
            from: SpellbookFixture.Spell.fastHealing,
            fixture
        )
        applyEffect(
            SpellbookFixture.fireDamage,
            from: SpellbookFixture.Spell.firebolt,
            fixture
        )
        #expect(call(
            "Actor", "DispelSpell", fixture, receiver: fixture.receiver,
            arguments: [spellHandle(SpellbookFixture.Spell.fastHealing, fixture)],
            returnType: .boolean
        ) == .returned(.boolean(true)))
        let remaining = fixture.effects.runtime.active(on: fixture.holder)
        #expect(remaining.map(\.effect)
            == [SpellbookFixture.key(SpellbookFixture.fireDamage)])
        // The game always answers true, also with nothing left to dispel.
        #expect(call(
            "Actor", "DispelSpell", fixture, receiver: fixture.receiver,
            arguments: [spellHandle(SpellbookFixture.Spell.fastHealing, fixture)],
            returnType: .boolean
        ) == .returned(.boolean(true)))
    }

    @Test func dispelAllSpellsSparesAnAbilityAndAConstantEffect() throws {
        let fixture = try PapyrusNativeSpellTests.fixture()
        applyEffect(
            SpellbookFixture.restoreHealth,
            from: SpellbookFixture.Spell.fastHealing,
            fixture
        )
        // `resistFire` is authored as an ability, which the wiki lists among
        // the exceptions a dispel does not touch.
        applyEffect(
            SpellbookFixture.fortifyResistFire,
            from: SpellbookFixture.Spell.resistFire,
            fixture
        )
        // A constant effect is the worn-enchantment shape and is spared too.
        applyEffect(
            SpellbookFixture.fireDamage,
            from: SpellbookFixture.Spell.firebolt,
            fixture,
            mode: .constant
        )
        call("Actor", "DispelAllSpells", fixture, receiver: fixture.receiver)
        #expect(Set(fixture.effects.runtime.active(on: fixture.holder).map(\.effect)) == [
            SpellbookFixture.key(SpellbookFixture.fortifyResistFire),
            SpellbookFixture.key(SpellbookFixture.fireDamage)
        ])
    }

    // MARK: - Casting

    /// `Cast(akSource, akTarget)`, and `RemoteCast(akSource, akBlameActor, akTarget)`, which
    /// takes its target third.
    @Test func aCastNamesItsSourceItsTargetAndItsBlame() throws {
        let fixture = try PapyrusNativeSpellTests.fixture()
        let bolt = SpellbookFixture.key(SpellbookFixture.Spell.firebolt)
        let spell = fixture.session.world.objectHandle(for: bolt)
        let source = PapyrusValue.object(fixture.receiver)
        let target = PapyrusValue.object(
            fixture.session.world.objectHandle(for: fixture.targetKey)
        )
        for (name, arguments) in [
            ("Cast", [source]), ("Cast", [source, target]),
            ("RemoteCast", [source, target, source])
        ] {
            #expect(call("Spell", name, fixture, receiver: spell, arguments: arguments)
                == .returned(.none))
        }
        #expect(fixture.casts.casts == [
            ScriptedSpellCast(spell: bolt, source: fixture.key, target: nil),
            ScriptedSpellCast(spell: bolt, source: fixture.key, target: fixture.targetKey),
            ScriptedSpellCast(
                spell: bolt, source: fixture.key, target: fixture.key, blame: fixture.targetKey
            )
        ])
    }

    @Test func aRefusedCastFails() throws {
        let fixture = try PapyrusNativeSpellTests.fixture()
        fixture.casts.refusal = .sourceNotLoaded
        let spell = fixture.session.world.objectHandle(
            for: SpellbookFixture.key(SpellbookFixture.Spell.firebolt)
        )
        #expect(PapyrusWorldFixture.isInvalidArguments(call(
            "Spell", "Cast", fixture, receiver: spell, arguments: [.object(fixture.receiver)]
        )))
        #expect(PapyrusWorldFixture.isInvalidArguments(call(
            "Spell", "Cast", fixture, receiver: spell, arguments: [.none]
        )))
    }

    // MARK: - Gaps

    @Test func aSessionWithNoSpellbookFailsRatherThanAnswering() throws {
        let fixture = try PapyrusNativeSpellTests.fixture()
        fixture.session.bridge.natives.magic.casterRuntime = { nil }
        let spell = spellHandle(SpellbookFixture.Spell.fastHealing, fixture)
        #expect(PapyrusWorldFixture.isInvalidArguments(call(
            "Actor", "HasSpell", fixture, receiver: fixture.receiver,
            arguments: [spell], returnType: .boolean
        )))
        #expect(call(
            "Actor", "AddSpell", fixture, receiver: fixture.receiver,
            arguments: [spell], returnType: .boolean
        ) == .returned(.boolean(false)))
    }

    @Test func everySpellNativeIsRegistered() throws {
        let registry = try PapyrusNativeSpellTests.fixture().registry
        let actorNames = [
            "AddSpell", "RemoveSpell", "HasSpell", "EquipSpell", "UnequipSpell",
            "GetEquippedSpell", "HasMagicEffect", "HasMagicEffectWithKeyword",
            "DispelSpell", "DispelAllSpells"
        ]
        for name in actorNames {
            #expect(registry.contains(scriptName: "Actor", functionName: name))
        }
        #expect(registry.contains(scriptName: "Spell", functionName: "Cast"))
        #expect(registry.contains(scriptName: "Spell", functionName: "RemoteCast"))
        #expect(registry.contains(scriptName: "Scroll", functionName: "Cast"))
    }
}
