// docs/skyrim/formats/magic-records.md, flag bit 12: with Effects Persist a hit look ends with
// its active effect; without it the look plays once.

@testable import OpenSkyEffects
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
@testable import OpenSkyMagicInterface
import OpenSkyRenderCore
@testable import OpenSkyRendering
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
private final class EffectBearingWorld: EffectsWorld {
    var active: Set<ReferenceKey> = []

    var effectCamera: VisualEffectRuntime.CameraPose? {
        nil
    }

    func effectTransform(of _: ReferenceKey) -> float4x4? {
        matrix_identity_float4x4
    }

    func membraneTarget(of _: ReferenceKey) -> MembraneTarget? {
        nil
    }

    func detonateEffectExplosion(_: ReferenceKey, at _: SIMD3<Float>) {}

    func beamAim(of _: ReferenceKey) -> SIMD3<Float>? {
        nil
    }

    func hasActiveEffect(_ magicEffect: ReferenceKey, on _: ReferenceKey) -> Bool {
        active.contains(magicEffect)
    }
}

@MainActor
struct PersistingHitLookTests {
    private static let magicEffect = ReferenceKey.plugin(name: "Base.esm", objectID: 0x700)
    private static let target = ReferenceKey.plugin(name: "Base.esm", objectID: 0x14)

    private static func link(persists: Bool, duration: UInt32 = 30) -> SpellHitEffectLinks {
        var link = SpellHitEffectLinks(
            plugin: "Base.esm", hitEffectArt: FormID(0x800), duration: duration
        )
        link.persists = persists
        link.magicEffect = magicEffect
        return link
    }

    private static func hit(_ link: SpellHitEffectLinks) -> SpellHitEvent {
        let payload = SpellPayload(
            spell: .plugin(name: "Base.esm", objectID: 0x900), sourcePlugin: "Base.esm",
            caster: .player, entries: [], isHostile: false, ignoresResistance: false,
            projectile: nil, name: "Ward"
        )
        return SpellHitEvent(
            hit: SpellHit(payload: payload, targets: [SpellHitTarget(key: target)]), links: [link]
        )
    }

    private static func effects(_ world: EffectBearingWorld) throws -> EffectsCoordinator {
        let art = ESMFixture.recordBytes("ARTO", formID: 0x800, fields: [
            ("EDID", ESMFixture.zstring("WardArt")), ("MODL", ESMFixture.zstring("ward.nif"))
        ])
        let file = try ESMFixture.plugin(records: [art])
        return EffectsCoordinator(
            records: EffectRecordStore(plugins: [(name: "Base.esm", file: file)]), world: world
        )
    }

    @Test func aDispelEndsTheLookBeforeItsDuration() throws {
        let world = EffectBearingWorld()
        world.active = [Self.magicEffect]
        let effects = try Self.effects(world)
        var imageSpace = ImageSpaceState()
        effects.handleSpellHit(Self.hit(Self.link(persists: true)), imageSpace: &imageSpace)
        #expect(effects.visualEffects.instances.map(\.duration) == [nil])
        effects.endFinishedLooks()
        #expect(effects.visualEffects.instances.count == 1)
        world.active = []
        effects.endFinishedLooks()
        #expect(effects.visualEffects.instances.isEmpty)
    }

    /// An effect that changes no actor value has no active effect to follow.
    @Test func withoutAnActiveEffectTheLookKeepsItsOwnTime() throws {
        let effects = try Self.effects(EffectBearingWorld())
        var imageSpace = ImageSpaceState()
        effects.handleSpellHit(Self.hit(Self.link(persists: true)), imageSpace: &imageSpace)
        effects.endFinishedLooks()
        #expect(effects.visualEffects.instances.map(\.duration) == [30])
    }

    @Test func aRaceAbilityStaysOnlyWithEffectsPersist() throws {
        let effects = try Self.effects(EffectBearingWorld())
        effects.attachLasting([Self.link(persists: true, duration: 0)], to: Self.target)
        effects.endFinishedLooks()
        #expect(effects.visualEffects.instances.map(\.duration) == [nil])
        effects.visualEffects.removeAll()
        effects.attachLasting([Self.link(persists: false, duration: 0)], to: Self.target)
        #expect(
            effects.visualEffects.instances.map(\.duration)
                == [EffectsCoordinator.instantArtDuration]
        )
    }
}
