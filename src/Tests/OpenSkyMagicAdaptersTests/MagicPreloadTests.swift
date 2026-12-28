// The model files a script's `Spell.Preload` asks for, and their release
// (docs/skyrim/scripting/papyrus-spell-natives.md#preload).

import Foundation
import OpenSkyFeaturesTesting
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyMagicAdapters
import OpenSkySessionTesting
import Testing

/// The fixture effect names the projectile 0x200, the explosion 0x201, the casting art 0x202,
/// and the hit visuals 0x207.
@MainActor
struct MagicPreloadTests {
    private static let spell = ReferenceKey.plugin(name: "base.esm", objectID: 0x900)

    private let host = MagicHost()
    private let effects = FakeEffectsPort()

    private var adapter: MagicWorldAdapter {
        MagicWorldAdapter(game: host)
    }

    private func fillRecords() throws {
        let model = { (path: String) in ESMFixture.field("MODL", ESMFixture.zstring(path)) }
        let file = try ESMFixture.plugin(records: [
            ESMFixture.record("ARTO", formID: 0x202, data: model("hand.nif")),
            ESMFixture.record("ARTO", formID: 0x207, data: model("hit.nif")),
            ESMFixture.record("EXPL", formID: 0x201, data: model("blast.nif")),
            ESMFixture.record(
                "MGEF", formID: 0x800, data: ESMFixture.field("DATA", MagicEffectFixture.data())
            ),
            SpellbookFixture.spell(
                formID: 0x900, editorID: "Fireball", equipType: 0,
                spit: SpellbookFixture.spit(type: 0, chargeTime: 0, casting: 1, delivery: 2),
                effects: [SpellbookFixture.EffectSpec(0x800, 10, 0, area: 15)]
            )
        ])
        let book = FakeSpellbookAccess()
        book.spells = SpellStore(plugins: [("base.esm", file)])
        let caster = FakeCasterRuntimePort()
        caster.spellbookAccessValue = book
        host.fakeMagic.caster = caster
        effects.recordsValue = EffectRecordStore(plugins: [("base.esm", file)])
        host.fakeEffectsWorld.effects = effects
    }

    /// The projectile has no record here, so it gives no file.
    @Test func aPreloadAsksForEachModelAndAnUnloadLetsThemGo() throws {
        try fillRecords()
        adapter.preloadArt(of: Self.spell)
        let call = try #require(effects.preloadModelsCalls.first)
        #expect(call.spell == Self.spell)
        #expect(call.paths.map { $0.lowercased() }.map { $0.split(separator: "\\").last } == [
            "hit.nif", "hand.nif", "blast.nif"
        ])
        adapter.unloadArt(of: Self.spell)
        #expect(effects.releaseModelsCalls == [Self.spell])
    }

    @Test func anUnknownSpellLoadsNothing() throws {
        try fillRecords()
        adapter.preloadArt(of: .plugin(name: "base.esm", objectID: 0x901))
        #expect(effects.preloadModelsCalls.isEmpty)
    }
}
