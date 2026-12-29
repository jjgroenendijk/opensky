// The player puts the weapons away in a fight: a surrender to guards, or peace with each
// group that takes it. See docs/skyrim/combat/groups.md#yielding.

import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import simd

extension CombatLoopRuntime {
    /// Seconds after an accepted yield in which another one does nothing.
    static let yieldRestSeconds: Double = 600

    /// The player's own order to ready the weapons or to put them away starts now.
    func noteReadyOrder(draws: Bool) {
        guard let world else { return }
        if draws {
            world.combatPeace.resumeResistance()
        } else if isPlayerInCombat, world.combatPeace.mayYield {
            YieldSteps(owner: self, world: world).yield()
        }
    }

    /// A loaded game lets the player yield at once.
    public func forgetYield() {
        acceptedYieldAt = nil
    }

    struct YieldSteps {
        let owner: CombatLoopRuntime
        let world: any CombatLoopWorld
    }
}

extension CombatLoopRuntime.YieldSteps {
    private var steps: CombatLoopRuntime.GroupSteps {
        CombatLoopRuntime.GroupSteps(owner: owner, world: world)
    }

    func yield() {
        let guards = owner.groups.targets(of: .player).filter(world.combatIsGuard)
        guard !world.combatPeace.surrender(to: guards) else {
            surrender(to: guards)
            return
        }
        if
            let last = owner.acceptedYieldAt,
            owner.stepSeconds - last < CombatLoopRuntime.yieldRestSeconds
        {
            return
        }
        let accepting = owner.groups.groups(listing: .player).filter { group in
            !group.fighters.contains(where: world.combatPeace.refusesPeace)
        }
        for group in accepting {
            makePeace(with: group)
        }
        if !accepting.isEmpty {
            owner.acceptedYieldAt = owner.stepSeconds
            world.combatPeace.forgiveCrimes(against: accepting.flatMap(\.fighters))
        }
        world.combatPeace.calmBystanders()
    }

    private func surrender(to guards: [ReferenceKey]) {
        let teammates = (owner.groups.group(of: .player)?.fighters ?? [])
            .filter(world.combatIsTeammate)
        for key in teammates + guards {
            owner.stopCombat(key)
        }
    }

    private func makePeace(with group: CombatGroup) {
        let friends = (owner.groups.group(of: .player)?.fighters ?? []) + group.targets
            .filter { $0 != .player && world.combatIsTeammate($0) }
        var bitter: [ReferenceKey] = []
        for friend in Set(friends).sorted() {
            if world.combatIsTeammate(friend), owner.commanders[friend] == nil {
                part(friend, from: group)
            } else if group.fighters.contains(where: { areBitter(friend, $0) }) {
                bitter.append(friend)
            } else {
                part(friend, from: group)
            }
        }
        part(.player, from: group)
        for ally in bitter where owner.groups.id(of: ally) == owner.groups.id(of: .player) {
            fightAlone(ally, against: group.fighters)
        }
        let feet = world.combatPlayer.feet
        let nearest = group.fighters.compactMap { key in
            steps.feet(of: key).map { (key: key, distance: simd_distance($0, feet)) }
        }.min { $0.distance < $1.distance }
        if let nearest {
            world.combatPeace.sayPeace(nearest.key)
        }
    }

    /// The group and `key`'s own group take each other's fighters off their lists.
    private func part(_ key: ReferenceKey, from group: CombatGroup) {
        owner.groups.drop(key, from: group.id)
        guard let own = owner.groups.id(of: key), own != group.id else { return }
        for member in group.fighters {
            owner.groups.drop(member, from: own)
        }
    }

    private func areBitter(_ ally: ReferenceKey, _ member: ReferenceKey) -> Bool {
        world.combatPeace.isBitter(
            ally, toward: member, foughtByOther: fights(member, ally)
        ) || world.combatPeace.isBitter(
            member, toward: ally, foughtByOther: fights(ally, member)
        )
    }

    private func fights(_ key: ReferenceKey, _ target: ReferenceKey) -> Bool {
        owner.targets[key] == target && !owner.fleesInFight(key)
    }

    private func fightAlone(_ ally: ReferenceKey, against foes: [ReferenceKey]) {
        guard let first = foes.first, let old = owner.groups.id(of: ally) else { return }
        let id = owner.groups.start(ally, against: first)
        world.combatGroups.copyRecords(of: old, to: id)
        for foe in foes {
            owner.groups.list(foe, in: id)
            owner.groups[id]?.listedAt[foe] = owner.stepSeconds
        }
    }
}
