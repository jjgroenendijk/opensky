// docs/skyrim/formats/image-spaces.md#sampling: a script's Apply adds an instance, a spell
// hit does not.

@testable import OpenSkyEffects
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
@testable import OpenSkyMagicInterface
import OpenSkyRenderCore
import OpenSkyWorldInterface
import Testing

@MainActor
struct ScriptedModifierTests {
    private static let blur = ReferenceKey.plugin(name: "Base.esm", objectID: 0x800)

    /// A 7 s modifier, with no curves.
    private static func effects() throws -> EffectsCoordinator {
        let header = ESMFixture.u32(1) + ESMFixture.f32(7)
            + ESMFixture.words(Array(repeating: 0, count: 59))
        let record = ESMFixture.recordBytes("IMAD", formID: 0x800, fields: [
            ("EDID", ESMFixture.zstring("DragonBlur")), ("DNAM", header)
        ])
        let file = try ESMFixture.plugin(records: [record])
        return EffectsCoordinator(
            records: EffectRecordStore(plugins: [(name: "Base.esm", file: file)]), world: nil
        )
    }

    @Test func aSecondApplyAddsAnInstanceAndAStopTakesThemAll() throws {
        let effects = try Self.effects()
        var imageSpace = ImageSpaceState()
        #expect(effects.startModifier(Self.blur, strength: 1, on: &imageSpace))
        imageSpace.modifiers.advance(1)
        #expect(effects.startModifier(Self.blur, strength: 1, on: &imageSpace))
        #expect(imageSpace.modifiers.instances.map(\.elapsed) == [1, 0])
        effects.stopModifier(Self.blur, on: &imageSpace)
        #expect(imageSpace.modifiers.instances.isEmpty)
    }

    @Test func aSecondSpellHitLeavesTheRunningOne() throws {
        let effects = try Self.effects()
        var imageSpace = ImageSpaceState()
        let link = SpellHitEffectLinks(
            plugin: "Base.esm", imageSpaceModifier: FormID(0x800)
        )
        let payload = SpellPayload(
            spell: .plugin(name: "Base.esm", objectID: 0x900), sourcePlugin: "Base.esm",
            caster: .player, entries: [], isHostile: false, ignoresResistance: false,
            projectile: nil, name: "Flash"
        )
        let hit = SpellHitEvent(
            hit: SpellHit(payload: payload, targets: [SpellHitTarget(key: .player)]),
            links: [link]
        )
        effects.handleSpellHit(hit, imageSpace: &imageSpace)
        effects.handleSpellHit(hit, imageSpace: &imageSpace)
        #expect(imageSpace.modifiers.instances.count == 1)
    }
}
