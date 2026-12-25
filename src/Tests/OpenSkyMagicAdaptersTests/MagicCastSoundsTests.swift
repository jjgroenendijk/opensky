// What detection hears of a cast (docs/skyrim/ai/detection-events.md#a-spell-cast).

import Foundation
import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyMagicAdapters
import OpenSkyMagicInterface
import OpenSkySessionTesting
import Testing

@MainActor
struct MagicCastSoundsTests {
    private static let caster = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
    private static let projectile: UInt32 = 0x800
    private let host = MagicHost()
    private let runtime = FakePerceptionRuntimePort()

    init() {
        host.fakePerception.runtime = runtime
        host.fakePerks.modifiedValueAtOnGivenResult = 0.5
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.caster, feet: SIMD3(1, 2, 3)
        )
    }

    private var sounds: MagicCastSoundsAdapter {
        MagicWorldAdapter(game: host).frames.castSounds
    }

    /// An `MGEF` of this cost and casting sound level, with or without a projectile.
    private static func effect(
        _ formID: UInt32, cost: Float, level: UInt32, projectile: UInt32 = Self.projectile
    ) -> Data {
        var data = MagicEffectFixture.data(baseCost: cost)
        data.replaceSubrange(0x48 ..< 0x4C, with: ESMFixture.u32(projectile))
        data.replaceSubrange(0x8C ..< 0x90, with: ESMFixture.u32(level))
        return ESMFixture.record(
            "MGEF", formID: formID,
            data: ESMFixture.field("EDID", ESMFixture.zstring("Effect\(formID)"))
                + ESMFixture.field("DATA", data)
        )
    }

    /// A concentration spell with a cheap very loud effect, a costly silent one, and the
    /// costliest, which has no projectile.
    private func spell(delivery: UInt32) throws -> ResolvedSpell {
        let file = try SpellStoreFixture.plugin(records: [
            Self.effect(0x50, cost: 1, level: 3), Self.effect(0x51, cost: 10, level: 2),
            Self.effect(0x52, cost: 20, level: 9, projectile: 0),
            ESMFixture.record("SPEL", formID: 0x60, data: SpellStoreFixture.spellFields(
                editorID: "Test", name: "Test",
                spit: SpellFixture.spit(castingType: 2, delivery: delivery),
                effects: [0x50, 0x51, 0x52].map { .init($0, magnitude: 1, duration: 1) }
            ))
        ])
        let store = SpellStore(plugins: [("base.esm", file)])
        let spell = try #require(store.spell(key: .plugin(name: "base.esm", objectID: 0x60)))
        let caster = FakeCasterRuntimePort()
        caster.spellbook.recordResult = spell
        caster.spellbook.spellsValue = store
        host.fakeMagic.caster = caster
        return spell
    }

    /// The costliest effect decides, and an aimed spell skips one without a projectile.
    @Test(arguments: [(UInt32(2), UInt32(2)), (UInt32(0), UInt32(9))])
    func aCastIsHeardAtTheLevelOfItsCostliestEffect(delivery: UInt32, level: UInt32) throws {
        let spell = try spell(delivery: delivery)
        MagicWorldAdapter(game: host).noteSpellCast(spell.key, by: Self.caster)
        #expect(runtime.noteCastCalls.map(\.level) == [level])
        #expect(runtime.noteCastCalls.map(\.feet) == [SIMD3(1, 2, 3)])
        #expect(host.fakePerks.modifiedValueAtOnGivenCalls.map(\.key) == [Self.caster])
    }

    /// Mod Spell Casting Sound Event answers yes or no: only 0 silences a cast.
    @Test func aPerkSilencesACast() throws {
        let spell = try spell(delivery: 2)
        host.fakePerks.modifiedValueAtOnGivenResult = 0
        sounds.noteCast(spell, by: Self.caster)
        #expect(runtime.noteCastCalls.isEmpty)
    }

    /// A held aimed spell is heard at each relaunch after its start.
    @Test func aHeldAimedSpellIsHeardAtEachRelaunch() throws {
        // A projectile without a speed never flies.
        var data = Data(count: 0x5C)
        data.replaceSubrange(0x08 ..< 0x0C, with: ESMFixture.u32(Float(1000).bitPattern))
        data.replaceSubrange(0x50 ..< 0x54, with: ESMFixture.u32(Float(0.5).bitPattern))
        host.fakeCombat.items = try ItemDefinitionStore(file: ESMFixture.plugin(records: [
            ESMFixture.record(
                "PROJ", formID: Self.projectile, data: ESMFixture.field("DATA", data)
            )
        ]))
        let adapter = MagicWorldAdapter(game: host)
        func hold(_ spell: ResolvedSpell, for held: Float) {
            adapter.frames.castSounds.noteHeldCasts([ConcentratingHand(
                caster: Self.caster, hand: .right, spell: spell, held: held
            )])
        }
        let aimed = try spell(delivery: 2)
        for held in [Float(0), 0.4, 0.6, 0.9, 1.1] {
            hold(aimed, for: held)
        }
        #expect(runtime.noteCastCalls.count == 2)
        adapter.frames.castSounds.noteHeldCasts([])
        #expect(adapter.state.heardLaunches.isEmpty)
        try hold(spell(delivery: 0), for: 2)
        #expect(runtime.noteCastCalls.count == 2)
    }
}
