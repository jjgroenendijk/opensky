// Slow Time: one value for the world. The last Slow Time that started sets it, and the end of
// any of them clears it. See docs/skyrim/magic/world-effects.md#slow-time.

import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyProgressionInterface

/// The Slow Time that sets the speeds now.
nonisolated struct SlowTime: Equatable, Sendable {
    let world: Float
    let source: ActiveEffectSource

    init?(_ effect: ActiveEffect) {
        guard effect.peakMagnitude > 0, effect.peakMagnitude.isFinite else { return nil }
        world = effect.peakMagnitude
        source = effect.source
    }
}

/// What the coordinator knows of Slow Time.
nonisolated enum SlowTimeState: Equatable, Sendable {
    /// No Slow Time started or ended since the load, so the running effects tell.
    case unread
    case known(SlowTime?)
}

extension MagicCoordinator.SlowTimeClock {
    /// The time scales Slow Time sets this frame.
    var timeScales: MagicTimeScales {
        guard let slowTime = current else { return .normal }
        return MagicTimeScales(world: slowTime.world, player: playerShare(under: slowTime.source))
    }

    /// Notes a Slow Time that started or ended.
    func note(_ action: MagicWorldAction) {
        guard action.phase == .began else {
            coordinator.slowTime = .known(nil)
            return
        }
        coordinator.slowTime = .known(
            coordinator.effects?.active(on: action.target)
                .first { $0.sequence == action.sequence }.flatMap(SlowTime.init)
        )
    }

    private var current: SlowTime? {
        if case let .known(slowTime) = coordinator.slowTime {
            return slowTime
        }
        guard
            let runtime = coordinator.effects,
            let player = coordinator.world.actorValueHolder(for: .player)
        else { return nil }
        return runtime.active(on: player).last {
            !$0.isSuspended && runtime.rule(of: $0) == .world(.slowTime)
        }.flatMap(SlowTime.init)
    }

    /// Entry point 70 over the base share, with the effect's spell bound so a perk can
    /// test its keywords.
    func playerShare(under source: ActiveEffectSource) -> Float {
        var subjects = PerkEvaluationSubjects(owner: .player)
        var seams = ConditionContext()
        if
            source.kind == .spell,
            let spells = coordinator.caster?.spellbook.spells,
            let spell = spells.spell(key: source.record)
        {
            subjects = subjects.binding(.spell, to: spells.conditionSubject(of: spell))
            seams[resolution: SpellEvaluationResolution.self] =
                SpellEvaluationResolution(spell: spell)
        }
        return coordinator.world.perkModified(
            coordinator.rules.world.playerMagicTimeShare, at: .modPlayerMagicSlowdown, on: .player,
            subjects: subjects, seams: seams
        )
    }
}
