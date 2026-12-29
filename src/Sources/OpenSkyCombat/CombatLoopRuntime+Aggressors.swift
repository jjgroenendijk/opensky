// Who started a fight, and the facts the help rule reads from the running fight.
// See docs/skyrim/combat/loop.md#started-the-fight.

import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyFormatsESM

extension CombatFightJoining {
    /// Marks `key`, which starts a fight with `target`, unless it fights back
    /// (docs/skyrim/combat/loop.md#started-the-fight).
    func judgeMark(
        _ key: ReferenceKey, against target: ReferenceKey, cause: CombatFightCause,
        world: any CombatLoopWorld
    ) {
        guard cause != .hit else { return }
        let started = target == .player
            ? owner.hostility(of: key) == .hostile && !world.combatGroups.isAngry(key)
            && !world.combatAttacksPlayerOnSightForCrimes(key)
            : !owner.aggressors.contains(target) && !world.combatIsHostile(target, toward: key)
        if started {
            owner.aggressors.insert(key)
        }
    }

    /// Whether `helper` joins `ally`'s fight on `ally`'s side.
    func helps(_ helper: ReferenceKey, _ ally: ReferenceKey, world: any CombatLoopWorld) -> Bool {
        HelpRules(owner: owner).helps(helper, ally, world: world)
    }

    /// The help rule's facts for the fight as it is now.
    func helpView(world: any CombatLoopWorld) -> CombatHelpView {
        CombatHelpView(
            world: world,
            aggressors: owner.aggressors,
            commander: { [commanders = owner.commanders] in commanders[$0] },
            groups: owner.groups,
            hostileToPlayer: { owner.hostility(of: $0) == .hostile }
        )
    }
}

/// The help rule's facts, read from the running fight and its world. It takes the fight's
/// facts as values and closures, so it does not depend back on the runtime.
@MainActor
struct CombatHelpView: CombatHelpFacts {
    let world: any CombatLoopWorld
    let aggressors: Set<ReferenceKey>
    let commander: (ReferenceKey) -> ReferenceKey?
    let groups: CombatGroupBook
    let hostileToPlayer: (ReferenceKey) -> Bool

    var player: ReferenceKey {
        world.combatPlayer.key
    }

    func owner(of key: ReferenceKey) -> ReferenceKey? {
        commander(key)
    }

    func isTeammate(_ key: ReferenceKey) -> Bool {
        world.combatIsTeammate(key)
    }

    func morality(of key: ReferenceKey) -> Float {
        world.combatMorality(of: key)
    }

    func startedFight(_ key: ReferenceKey) -> Bool {
        aggressors.contains(key)
    }

    func committedCrime(_ key: ReferenceKey, judgedBy helper: ReferenceKey) -> Bool {
        switch world.combatCrimeStanding(of: key, judgedBy: helper) {
        case .clean: false
        case .criminal: true
        case .criminalWhileAGuardFights: opponents(of: key).contains { world.combatIsGuard($0) }
        }
    }

    func opponents(of key: ReferenceKey) -> [ReferenceKey] {
        let hunters = groups.groups(listing: key).flatMap(\.members)
        return Set(hunters + groups.targets(of: key)).sorted()
    }

    func opposes(_ helper: ReferenceKey, _ opponent: ReferenceKey) -> Bool {
        if groups.targets(of: helper).contains(opponent) {
            return true
        }
        return opponent == player
            ? hostileToPlayer(helper)
            : world.combatIsHostile(helper, toward: opponent)
    }

    func attacksPlayerOnSightForCrimes(_ key: ReferenceKey) -> Bool {
        world.combatAttacksPlayerOnSightForCrimes(key)
    }

    func assistsByTemperament(_ helper: ReferenceKey, ally: ReferenceKey) -> Bool {
        world.combatAssists(helper, ally: ally)
    }
}

extension CombatFightJoining {
    /// Decides whether one actor helps another in a fight.
    struct HelpRules {
        let owner: CombatLoopRuntime

        func helps(
            _ helper: ReferenceKey,
            _ ally: ReferenceKey,
            world: any CombatLoopWorld
        ) -> Bool {
            CombatHelpRule.helps(
                helper,
                ally,
                facts: CombatFightJoining(owner: owner).helpView(world: world)
            )
        }
    }
}
