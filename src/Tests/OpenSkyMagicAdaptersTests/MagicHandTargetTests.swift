// What a cast from a hand reaches without a projectile, and the `OnHit` of a spell entry.

import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyMagic
@testable import OpenSkyMagicAdapters
@testable import OpenSkyMagicInterface
import OpenSkyPhysics
import OpenSkySessionTesting
import OpenSkyWorldInterface
import Testing

@MainActor
struct MagicHandTargetTests {
    private let host = MagicHost()
    private var adapter: MagicWorldAdapter {
        MagicWorldAdapter(game: host)
    }

    private static let caster = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
    private static let near = ReferenceKey.plugin(name: "base.esm", objectID: 0x21)
    private static let far = ReferenceKey.plugin(name: "base.esm", objectID: 0x22)
    private static let spell = ReferenceKey.plugin(name: "base.esm", objectID: 0x600)

    init() {
        host.fakeCombat.meleeAttackerValue = MeleeAttacker(key: .player, feet: .zero, facing: 0)
        host.fakeCombat.touchOrderResult = [Self.near, Self.far]
    }

    @Test func anNPCTouchesTheFirstActorInOrder() {
        #expect(adapter.spellDelivery.handAiming.touchTarget(of: Self.caster) == Self.near)
        #expect(host.fakeAIWorld.hasClearLineCalls.isEmpty)
    }

    /// The player's touch needs a clear line from its eye to a body point.
    @Test func thePlayerTouchesOnlyWhomItSees() {
        let aiming = adapter.spellDelivery.handAiming
        #expect(aiming.touchTarget(of: .player) == nil)
        host.fakeAIWorld.hasClearLineResult = true
        #expect(aiming.touchTarget(of: .player) == Self.near)
    }

    @Test func aCasterThatRaisesACorpseAimsAtItsBody() {
        let loop = FakeCombatLoopRuntimePort()
        loop.corpseToRaiseResult = Self.far
        host.fakeCombat.loop = loop
        host.fakeCombat.projectileTargetsResult = [MeleeTarget(key: Self.far, feet: [300, 0, 0])]
        let payload = SpellPayload(
            spell: Self.spell, sourcePlugin: "base.esm", caster: Self.caster, entries: [],
            isHostile: false, ignoresResistance: false, projectile: nil, name: "Raise Zombie"
        )

        let aim = adapter.spellDelivery.handAiming.targetActorAim(within: 1000, of: payload)

        #expect(aim.target == Self.far)
        #expect(aim.hitSomething)
        #expect(aim.position.x == 300)
    }

    @Test func aSpellEntryTellsTheScriptsOfItsTarget() throws {
        let runtime = FakePapyrusWorldRuntimePort()
        host.fakeScripts.runtime = runtime
        let reports = adapter.spellDelivery.hitReports

        reports.reportEffectHit(EffectHitNote(
            target: Self.near, caster: Self.near, source: Self.spell
        ))
        #expect(runtime.queueOnHitCalls.isEmpty)

        reports.reportEffectHit(EffectHitNote(
            target: Self.near, caster: Self.caster, source: Self.spell,
            projectile: FormID(0x700)
        ))
        let hit = try #require(runtime.queueOnHitCalls.first)
        #expect(hit.target == Self.near)
        #expect(hit.aggressor == Self.caster)
        #expect(hit.magicSource == Self.spell)
        #expect(hit.projectile == FormID(0x700))
    }
}
