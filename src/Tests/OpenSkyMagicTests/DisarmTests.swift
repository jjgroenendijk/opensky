// The Disarm effect: who loses the weapon, and when it falls
// (docs/skyrim/magic/world-effects.md#disarm).

import OpenSkyActorsInterface
import OpenSkyConditions
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkyMagic
import OpenSkyMagicFixtures
@testable import OpenSkyMagicInterface
import OpenSkyQuestsInterface
import Testing

@MainActor
struct DisarmTests {
    private let world = FakeMagicWorld()

    /// A target in the middle of its swing with a sword in its hand.
    private static func swinging(_ change: (inout DisarmTarget) -> Void = { _ in
    }) -> DisarmTarget {
        var target = DisarmTarget()
        target.holdsLooseWeapon = true
        target.isWeaponDrawn = true
        target.isAttacking = true
        change(&target)
        return target
    }

    private func coordinator() throws -> MagicCoordinator {
        let file = try ActiveEffectFixture.plugin(
            records: ActiveEffectFixture.effectRecords + ActiveEffectFixture.archetypeRecords
        )
        var data = MagicSessionData()
        data.effects = MagicEffectsData(
            values: FixedActorValues(),
            store: MagicEffectStore(plugins: [(ActiveEffectFixture.pluginName, file)]),
            pluginName: ActiveEffectFixture.pluginName,
            conditionRegistry: ConditionFunctionRegistry()
        )
        return MagicCoordinator(world: world, data: data)
    }

    private func disarm(on coordinator: MagicCoordinator) {
        coordinator.withEffects { runtime in
            _ = runtime.apply(
                [MagicItemEffect(
                    effect: FormID(ActiveEffectFixture.Archetype.disarm), magnitude: 50, area: 0,
                    duration: 0, conditions: ConditionList()
                )],
                fromPlugin: ActiveEffectFixture.pluginName,
                source: ActiveEffectSource(
                    kind: .spell, record: .plugin(name: "base.esm", objectID: 0x600)
                ),
                caster: .player,
                on: .player
            )
        }
    }

    private func count(_ coordinator: MagicCoordinator) -> Int32? {
        coordinator.effects?.store.miscStats.value("Weapons Disarmed")
    }

    @Test func theTargetMustHoldALooseDrawnWeaponAndAttack() {
        #expect(Self.swinging().canBeDisarmed(byShout: false))
        let refused = [
            Self.swinging { $0.holdsLooseWeapon = false },
            Self.swinging { $0.isWeaponDrawn = false },
            Self.swinging { $0.isDead = true },
            Self.swinging { $0.isInvulnerable = true },
            Self.swinging { $0.isEssential = true }
        ]
        for target in refused {
            #expect(!target.canBeDisarmed(byShout: true))
        }
        let standing = Self.swinging { $0.isAttacking = false }
        #expect(!standing.canBeDisarmed(byShout: false))
        #expect(standing.canBeDisarmed(byShout: true))
    }

    /// The weapon falls in the stagger, and not before it.
    @Test func theWeaponFallsOnceTheTargetStaggers() throws {
        world.disarmTargets[.player] = Self.swinging()
        let coordinator = try coordinator()
        disarm(on: coordinator)
        let started = coordinator.frameStep.advanceEffects(delta: 0.1)
        #expect(started.contains(.stagger(.player, magnitude: 1)))
        #expect(world.disarmed.isEmpty)

        world.disarmTargets[.player]?.isStaggered = true
        let fell = coordinator.frameStep.advanceEffects(delta: 0.1)
        #expect(world.disarmed == [.player])
        #expect(fell.contains(.notice("You have been disarmed!")))
        #expect(count(coordinator) == 1)
        _ = coordinator.frameStep.advanceEffects(delta: 0.1)
        #expect(world.disarmed.count == 1)
    }

    @Test func aTargetThatNeverStaggersKeepsItsWeapon() throws {
        world.disarmTargets[.player] = Self.swinging()
        let coordinator = try coordinator()
        disarm(on: coordinator)
        for _ in 0 ..< 101 {
            _ = coordinator.frameStep.advanceEffects(delta: 0.1)
        }
        world.disarmTargets[.player]?.isStaggered = true
        _ = coordinator.frameStep.advanceEffects(delta: 0.1)
        #expect(world.disarmed.isEmpty)
        #expect(count(coordinator) == 0)
    }

    @Test func aTargetThatCannotBeDisarmedDoesNotStagger() throws {
        world.disarmTargets[.player] = Self.swinging { $0.isEssential = true }
        let coordinator = try coordinator()
        disarm(on: coordinator)
        #expect(coordinator.frameStep.takeCommands().isEmpty)
    }
}
