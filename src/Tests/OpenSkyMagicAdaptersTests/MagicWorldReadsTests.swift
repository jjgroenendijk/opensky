// What the magic world reads and forwards through the session's ports.

import Foundation
import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyMagic
@testable import OpenSkyMagicAdapters
@testable import OpenSkyMagicInterface
import OpenSkySessionTesting
import Testing

@MainActor
struct MagicWorldReadsTests {
    private static let foe = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
    private static let payload = SpellPayload(
        spell: .plugin(name: "base.esm", objectID: 0x600), sourcePlugin: "base.esm",
        caster: .player, entries: [], isHostile: true, ignoresResistance: false,
        projectile: nil, name: "Flames"
    )

    private let host = MagicHost()
    private var adapter: MagicWorldAdapter {
        MagicWorldAdapter(game: host)
    }

    @Test func aRuneAsksForItsCell() {
        let cell = CellSceneLocation.exterior(.init(x: 1, y: 0))
        #expect(adapter.runeCell(at: SIMD3(5000, 0, 0)) == nil)
        let outside = FakeCellScenePort()
        outside.location = cell
        host.fakeStreamer.composition.cells = [CellCoordinate(x: 1, y: 0): outside]
        #expect(adapter.runeCell(at: SIMD3(5000, 0, 0)) == cell)
        let inside = FakeCellScenePort()
        inside.location = .interior(FormID(1))
        host.fakeStreamer.interiorScene = inside
        #expect(adapter.runeCell(at: SIMD3(5000, 0, 0)) == .interior(FormID(1)))
        #expect(!adapter.isCellLoaded(cell))
        host.fakeStreamer.residentCellLocations = [cell]
        #expect(adapter.isCellLoaded(cell))
        let touch = RuneTouch(from: .zero, to: .one)
        adapter.touchRunes(touch)
        #expect(host.fakeMagic.touchRunesCalls == [touch])
    }

    @Test func aGhostAndTheSpellsOfAnAliasAreRead() {
        #expect(!adapter.isGhost(Self.foe))
        #expect(adapter.aliasSpells(of: Self.foe).isEmpty)
        let bridge = FakePapyrusWorldStateBridgePort()
        bridge.actorFlagsResult = [.ghost]
        host.fakeScripts.bridge = bridge
        #expect(adapter.isGhost(Self.foe))
        host.fakeMenuWorld.raceOfResult = FormID(0x40)
        #expect(adapter.playerRace == FormID(0x40))
    }

    /// Without a loaded source or target there is no aim, and nothing is fired.
    @Test func aScriptedCastWithoutPlacesAimsNowhere() {
        #expect(adapter.castingPoint(of: .player) == nil)
        #expect(adapter.isLoaded(.player))
        #expect(!adapter.isLoaded(Self.foe))
        #expect(adapter.combatTarget(of: Self.foe) == nil)
        host.fakeAIWorld.shoutAimPointResult = .one
        #expect(adapter.castingPoint(of: Self.foe) == .one)
        #expect(!adapter.scriptedAim(from: Self.foe, toward: .player, within: 100).hitSomething)
        #expect(!adapter.fireScriptedProjectile(Self.payload, from: Self.foe, toward: .player))
    }

    @Test func aHandWithoutTargetsAimsNowhere() {
        host.fakeCombat.projectileShooter = ProjectileShooter(
            key: .player, origin: .zero, aim: SIMD3(1, 0, 0), isFirstPerson: true, location: nil
        )
        #expect(adapter.handAim(within: 100, of: Self.payload).target == nil)
        #expect(adapter.targetActorAim(within: 100, of: Self.payload).target == nil)
        #expect(adapter.relaunchInterval(of: Self.payload) == nil)
        host.fakeEffects.recordsValue = EffectRecordStore(plugins: [])
        #expect(adapter.chainEffects(of: Self.payload).isEmpty)
        host.fakeCombat.touchOrderResult = [Self.foe]
        host.fakeAIWorld.hasClearLineResult = true
        #expect(adapter.touchTarget(of: .player) == Self.foe)
    }

    @Test func anEffectHitReachesTheScripts() {
        let runtime = FakePapyrusWorldRuntimePort()
        host.fakeScripts.runtime = runtime
        adapter.reportEffectHit(EffectHitNote(
            target: Self.foe, caster: .player, source: Self.payload.spell
        ))
        #expect(runtime.queueOnHitCalls.map(\.target) == [Self.foe])
    }

    @Test func aDisarmWithoutALoadedTargetDoesNothing() {
        #expect(adapter.disarmTarget(Self.foe) == nil)
        #expect(!adapter.dropRightHandWeapon(of: Self.foe))
    }

    /// The modifier of a cast is shown once, at full strength.
    @Test func aCastShowsItsImageSpaceModifier() throws {
        let file = try ESMFixture.plugin(records: [
            ESMFixture.record("IMAD", formID: 0x60, data: Data())
        ])
        let effects = FakeEffectsPort()
        effects.recordsValue = EffectRecordStore(plugins: [("base.esm", file)])
        host.fakeEffectsWorld.effects = effects
        adapter.archetypeEffects.run([.castModifier(FormID(0x60), plugin: "base.esm")])
        #expect(host.fakeEffectsWorld.applyImageSpaceModifierCalls.map(\.strength) == [1])
        #expect(adapter.heldBodies.telekinesisSound(throwing: true) == nil)
        #expect(adapter.heldBodies.telekinesisSound(throwing: false) == nil)
    }
}
