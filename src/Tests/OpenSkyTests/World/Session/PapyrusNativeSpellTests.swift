// The spell natives against a real bridge, `SpellbookRuntime`, and
// `CasterRuntime`, so a script's `AddSpell` and the readout's Learn button reach
// one component. Only the cast's target world is faked.

import Foundation
import OpenSkyConditions
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
import OpenSkyInventoryInterface
@testable import OpenSkyMagic
import OpenSkyMagicFixtures
@testable import OpenSkyMagicInterface
@testable import OpenSkyScripting
import OpenSkyScriptingFixtures
import OpenSkyScriptingInterface
import OpenSkyWorldConditions
@testable import OpenSkyWorldState
import simd
import Testing

@MainActor
struct PapyrusNativeSpellTests {
    static let actorID: UInt32 = 0x0000_0A11
    static let baseID: UInt32 = 0x0000_0B22
    static let targetID: UInt32 = 0x0000_0C33

    /// `ActiveEffectRuntime` is a struct the session owns by value, exactly as
    /// the controller owns it, so the dispel closure needs somewhere to write
    /// the result back to.
    final class EffectBox {
        var runtime: ActiveEffectRuntime

        init(runtime: ActiveEffectRuntime) {
            self.runtime = runtime
        }
    }

    struct Fixture {
        let session: PapyrusWorldFixture.Session
        let registry: PapyrusNativeRegistry
        let receiver: PapyrusObjectHandle
        let key: ReferenceKey
        let targetKey: ReferenceKey
        let caster: CasterRuntime
        let casts: FakeScriptedCasts
        let effects: EffectBox
        let holder: ActorValueHolder
    }

    static func fixture(equipment: (any EquipmentAccess)? = nil) throws -> Fixture {
        let entry = try PapyrusWorldFixture.actorEntry(
            objectID: actorID, base: baseID, scripts: []
        )
        let targetEntry = try PapyrusWorldFixture.actorEntry(
            objectID: targetID, base: baseID, scripts: []
        )
        let session = PapyrusWorldFixture.session(objects: [], entries: [entry, targetEntry])
        PapyrusWorldFixture.drain(session.world)
        let index = try SpellbookFixture.index()
        let effectStore = SpellbookFixture.effectStore(index: index)
        let values = SpellbookFixture.values(store: session.worldState)
        let spellbook = SpellbookRuntime(
            store: session.worldState,
            spells: SpellStore(index: index, effects: effectStore),
            equipSlots: EquipSlotStore(index: index),
            equipment: equipment
        )
        let caster = CasterRuntime(spellbook: spellbook, values: values)
        let effects = EffectBox(
            runtime: ActiveEffectRuntime(
                values: values,
                effects: effectStore,
                conditions: ConditionContext(functions: .standard)
            )
        )
        session.bridge.natives.actor.actorValueRuntime = { values }
        session.bridge.natives.magic.casterRuntime = { [weak caster] in caster }
        session.bridge.stores.magicEffectStore = effectStore
        session.bridge.natives.magic.dispelEffects = { holder, predicate in
            effects.runtime.dispel(on: holder, where: predicate)
        }
        let casts = FakeScriptedCasts()
        session.bridge.natives.magic.scriptCasts = { casts }
        return Fixture(
            session: session,
            registry: PapyrusWorldFixture.registry(for: session),
            receiver: session.world.objectHandle(for: entry.key),
            key: entry.key,
            targetKey: targetEntry.key,
            caster: caster,
            casts: casts,
            effects: effects,
            holder: ActorValueHolder(
                key: entry.key,
                subject: .actor(base: FormID(baseID)),
                cell: PapyrusWorldFixture.cell
            )
        )
    }

    // MARK: - Calling

    @discardableResult
    func call(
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

    /// The object handle a script would hold for one of the fixture's spells.
    private func spellHandle(
        _ objectID: UInt32,
        _ fixture: Fixture
    ) -> PapyrusValue {
        .object(fixture.session.world.objectHandle(for: SpellbookFixture.key(objectID)))
    }

    // MARK: - Knowing

    @Test func isHostileReadsTheEffectFlags() throws {
        let fixture = try Self.fixture()
        for (spell, hostile) in [
            (SpellbookFixture.Spell.fireball, true), (SpellbookFixture.Spell.healing, false)
        ] {
            let receiver = fixture.session.world.objectHandle(for: SpellbookFixture.key(spell))
            #expect(call("Spell", "IsHostile", fixture, receiver: receiver, returnType: .boolean)
                == .returned(.boolean(hostile)))
        }
        let fireball = fixture.session.world
            .objectHandle(for: SpellbookFixture.key(SpellbookFixture.Spell.fireball))
        #expect(call("Spell", "Preload", fixture, receiver: fireball) == .returned(.none))
    }

    @Test func addSpellIsVisibleToASubsequentHasSpell() throws {
        let fixture = try Self.fixture()
        let spell = spellHandle(SpellbookFixture.Spell.fastHealing, fixture)
        #expect(call(
            "Actor", "HasSpell", fixture, receiver: fixture.receiver,
            arguments: [spell], returnType: .boolean
        ) == .returned(.boolean(false)))
        #expect(call(
            "Actor", "AddSpell", fixture, receiver: fixture.receiver,
            arguments: [spell, .boolean(true)], returnType: .boolean
        ) == .returned(.boolean(true)))
        #expect(call(
            "Actor", "HasSpell", fixture, receiver: fixture.receiver,
            arguments: [spell], returnType: .boolean
        ) == .returned(.boolean(true)))
        // The write went through `SpellbookRuntime`, so the component the
        // readout and the save read carries it too.
        #expect(fixture.caster.spellbook.knows(
            SpellbookFixture.key(SpellbookFixture.Spell.fastHealing), fixture.holder
        ))
    }

    @Test func addingAKnownSpellAgainReportsNoChange() throws {
        let fixture = try Self.fixture()
        let spell = spellHandle(SpellbookFixture.Spell.fastHealing, fixture)
        call(
            "Actor", "AddSpell", fixture, receiver: fixture.receiver,
            arguments: [spell], returnType: .boolean
        )
        #expect(call(
            "Actor", "AddSpell", fixture, receiver: fixture.receiver,
            arguments: [spell], returnType: .boolean
        ) == .returned(.boolean(false)))
    }

    /// A spell a script gave goes, one of the record stays, and both calls answer true.
    @Test func removeSpellTakesOnlyWhatAScriptGave() throws {
        let fixture = try Self.fixture()
        let given = SpellbookFixture.Spell.fastHealing
        let authored = SpellbookFixture.Spell.healing
        fixture.session.bridge.natives.magic.recordSpells = { _ in
            [SpellbookFixture.key(authored)]
        }
        for spell in [given, authored] {
            fixture.caster.spellbook.learn(SpellbookFixture.key(spell), on: fixture.holder)
            equip(spell, 1, fixture)
            #expect(call(
                "Actor", "RemoveSpell", fixture, receiver: fixture.receiver,
                arguments: [spellHandle(spell, fixture)], returnType: .boolean
            ) == .returned(.boolean(true)))
            let state = fixture.caster.spellbook.state(of: fixture.holder)
            #expect(state.knows(SpellbookFixture.key(spell)) == (spell == authored))
            #expect(state.rightHand == (spell == authored ? SpellbookFixture.key(spell) : nil))
        }
    }

    private func equip(_ spell: UInt32, _ source: Int32, _ fixture: Fixture) {
        #expect(call(
            "Actor", "EquipSpell", fixture, receiver: fixture.receiver,
            arguments: [spellHandle(spell, fixture), .integer(source)]
        ) == .returned(.none))
    }

    private func unequip(_ spell: UInt32, _ source: Int32, _ fixture: Fixture) {
        #expect(call(
            "Actor", "UnequipSpell", fixture, receiver: fixture.receiver,
            arguments: [spellHandle(spell, fixture), .integer(source)]
        ) == .returned(.none))
    }

    private func equipped(_ source: Int32, _ fixture: Fixture) -> PapyrusNativeResult {
        call(
            "Actor", "GetEquippedSpell", fixture, receiver: fixture.receiver,
            arguments: [.integer(source)], returnType: .object("Spell")
        )
    }

    // MARK: - Readying

    @Test func equipSpellFillsTheNamedHandAndTeachesNothing() throws {
        let fixture = try Self.fixture()
        let spell = spellHandle(SpellbookFixture.Spell.fastHealing, fixture)
        #expect(call(
            "Actor", "EquipSpell", fixture, receiver: fixture.receiver,
            arguments: [spell, .integer(1)]
        ) == .returned(.none))
        #expect(call(
            "Actor", "GetEquippedSpell", fixture, receiver: fixture.receiver,
            arguments: [.integer(1)], returnType: .object("Spell")
        ) == .returned(spell))
        #expect(call(
            "Actor", "GetEquippedSpell", fixture, receiver: fixture.receiver,
            arguments: [.integer(0)], returnType: .object("Spell")
        ) == .returned(.none))
        #expect(call(
            "Actor", "HasSpell", fixture, receiver: fixture.receiver,
            arguments: [spell], returnType: .boolean
        ) == .returned(.boolean(false)))
    }

    @Test func equipSpellTakesTheHandFromTheWeaponHeldThere() throws {
        let equipment = FakeHandEquipment()
        equipment.worn = [FakeHandEquipment.oneHandedSword]
        let fixture = try Self.fixture(equipment: equipment)
        fixture.session.bridge.natives.magic.inventoryHolder = { key in
            InventoryHolder(key: key, owner: .actor(base: FormID(Self.baseID)))
        }
        let spell = spellHandle(SpellbookFixture.Spell.fastHealing, fixture)
        call(
            "Actor",
            "EquipSpell",
            fixture,
            receiver: fixture.receiver,
            arguments: [spell, .integer(1)]
        )
        #expect(equipment.worn.isEmpty)
    }

    /// `UnequipSpell` does not check which spell is there.
    @Test func unequipSpellClearsTheHandWhateverItHolds() throws {
        let fixture = try Self.fixture()
        let fast = SpellbookFixture.Spell.fastHealing
        equip(fast, 1, fixture)
        unequip(SpellbookFixture.Spell.healing, 0, fixture)
        #expect(equipped(1, fixture) == .returned(spellHandle(fast, fixture)))
        unequip(SpellbookFixture.Spell.healing, 1, fixture)
        #expect(equipped(1, fixture) == .returned(.none))
    }
}

extension PapyrusNativeSpellTests {
    /// The table of docs/skyrim/scripting/papyrus-spell-natives.md#the-voice-slot.
    @Test func aPowerFillsTheVoiceSlotWhateverTheSource() throws {
        let fixture = try Self.fixture()
        let power = SpellbookFixture.Spell.dragonskin
        let healing = SpellbookFixture.Spell.healing
        let shout = ReferenceKey.plugin(name: "Synthetic.esm", objectID: 0x7001)
        let bridge = fixture.session.bridge
        let voice = { bridge.scriptedState(of: fixture.key).form(ScriptedStateName.equippedShout) }
        for source: Int32 in [0, 1, 2] {
            bridge.updateScriptedState(of: fixture.key) {
                $0.setForm(ScriptedStateName.equippedShout, shout)
            }
            equip(power, source, fixture)
            #expect(equipped(2, fixture) == .returned(spellHandle(power, fixture)))
            #expect(voice() == nil)
            unequip(source == 2 ? healing : power, source, fixture)
            #expect(equipped(2, fixture) == .returned(.none))
        }
        equip(power, 0, fixture)
        equip(healing, 2, fixture)
        #expect(equipped(2, fixture) == .returned(.none), "a hand spell pushes a power out")
        bridge.updateScriptedState(of: fixture.key) {
            $0.setForm(ScriptedStateName.equippedShout, shout)
        }
        equip(healing, 2, fixture)
        #expect(voice() == shout, "but not a shout")
        #expect(equipped(2, fixture) == .returned(.none))
        unequip(healing, 2, fixture)
        #expect(voice() == nil)
    }

    @Test func theInstantSourceIsReadButNeverFilled() throws {
        let fixture = try Self.fixture()
        let spell = spellHandle(SpellbookFixture.Spell.healing, fixture)
        for (name, source) in [("EquipSpell", 3), ("UnequipSpell", 3), ("EquipSpell", -1)] {
            #expect(PapyrusWorldFixture.isInvalidArguments(call(
                "Actor", name, fixture, receiver: fixture.receiver,
                arguments: [spell, .integer(Int32(source))]
            )))
        }
        #expect(equipped(3, fixture) == .returned(.none))
        #expect(PapyrusWorldFixture.isInvalidArguments(equipped(4, fixture)))
    }
}
