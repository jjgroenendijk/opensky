// How fights start, join, merge, split, and end, over the book of combat groups.
// See docs/skyrim/combat/groups.md.

import OpenSkyActorsInterface
import OpenSkyCombatInterface
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
public import OpenSkyPerceptionInterface

/// Why an actor starts a fight, which decides who counts as having started it.
nonisolated enum CombatFightCause: Equatable, Sendable {
    /// It noticed somebody it is hostile to, or its aggro radius ran out.
    case sight
    /// It was struck.
    case hit
    case script
}

extension CombatLoopRuntime {
    /// The combat groups as detection needs them.
    public var perceptionGroups: [PerceptionGroup] {
        groups.ordered.map {
            PerceptionGroup(id: $0.id, members: $0.members, targets: $0.targets)
        }
    }

    public func fighters(against target: ReferenceKey) -> [ReferenceKey] {
        groups.ordered.filter { $0.targets.contains(target) }.flatMap(\.members)
    }

    /// Whether `key` is in a fight. The player also fights while a group lists it.
    func isFighting(_ key: ReferenceKey) -> Bool {
        if key == .player {
            return isPlayerInCombat
        }
        return groups.id(of: key) != nil
    }

    /// Whether the group of `key` fights the player or a member of the player's group.
    func fightsPlayerSide(_ key: ReferenceKey) -> Bool {
        let targets = groups.targets(of: key)
        guard !targets.contains(.player) else { return true }
        guard let own = groups.group(of: .player), own.id != groups.id(of: key) else {
            return false
        }
        return targets.contains { own.members.contains($0) }
    }

    /// One group step's tools, or nil without a world.
    var groupSteps: GroupSteps? {
        world.map { GroupSteps(owner: self, world: $0) }
    }

    /// Changes the groups. Every way into and out of a fight passes here.
    struct GroupSteps {
        let owner: CombatLoopRuntime
        let world: any CombatLoopWorld
    }
}

extension CombatLoopRuntime.GroupSteps {
    // MARK: - Starting

    /// Puts `key` in a fight with `target`, or `target` on the list of the group it is in.
    /// - Returns: true when `target` is on its list afterwards.
    @discardableResult
    func startFight(
        _ key: ReferenceKey, against target: ReferenceKey, cause: CombatFightCause
    ) -> Bool {
        guard key != .player, key != target, mayFight(key), isAlive(target) else { return false }
        if let id = owner.groups.id(of: key) {
            if target == .player, owner.groups.id(of: .player) == id {
                return split(key)
            }
            return list(target, in: id)
        }
        guard world.combatMayStart(key), accepts(target, key) else { return false }
        if target == .player, isPlayerListFull {
            return false
        }
        let id = owner.groups.start(key, against: target)
        noteListed(target, in: id)
        CombatFightJoining(owner: owner).judgeMark(key, against: target, cause: cause, world: world)
        begin(key)
        if target == .player, world.combatGroups.playerDetects(key) {
            listForPlayer(key)
        }
        return true
    }

    /// The player was struck by, or notices, an actor that fights it.
    func listForPlayer(_ foe: ReferenceKey) {
        guard !owner.groups.targets(of: .player).contains(foe), isAlive(foe) else { return }
        if let id = owner.groups.id(of: .player) {
            list(foe, in: id)
        } else {
            noteListed(foe, in: owner.groups.start(.player, against: foe))
        }
    }

    /// Lists `target` when every member of the group accepts it.
    @discardableResult
    func list(_ target: ReferenceKey, in id: Int) -> Bool {
        guard let group = owner.groups[id], !group.members.contains(target) else { return false }
        guard !group.targets.contains(target) else { return true }
        guard group.members.allSatisfy({ accepts(target, $0) }) else { return false }
        owner.groups.list(target, in: id)
        noteListed(target, in: id)
        return true
    }

    private func noteListed(_ target: ReferenceKey, in id: Int) {
        owner.groups[id]?.listedAt[target] = owner.stepSeconds
    }

    private func begin(_ key: ReferenceKey) {
        owner.nerves[key] = CombatNerve()
        owner.fightRests[key] = nil
        owner.following[key] = nil
    }

    private var isPlayerListFull: Bool {
        owner.groups.targets(of: .player).count >= CombatGroupBook.playerTargetLimit
    }

    private func mayFight(_ key: ReferenceKey) -> Bool {
        isAlive(key) && !world.combatIsHeldOut(key) && !world.combatInfluence(of: key).isCalmed
    }

    func isAlive(_ key: ReferenceKey) -> Bool {
        key == .player || world.combatActor(key: key)?.isDead == false
    }

    // MARK: - Joining

    /// `helper` joins the fight of `ally` on its side, or brings its whole group into it.
    @discardableResult
    func join(_ helper: ReferenceKey, _ ally: ReferenceKey) -> Bool {
        guard
            let group = owner.groups.group(of: ally), owner.groups.id(of: helper) != group.id,
            mayFight(helper), mayJoin(helper, group)
        else { return false }
        if let own = owner.groups.group(of: helper) {
            guard
                own.members.allSatisfy({ acceptsAll(group.targets, $0) }),
                group.members.allSatisfy({ acceptsAll(own.targets, $0) })
            else { return false }
            world.combatGroups.mergeRecords(of: own.id, into: group.id)
            owner.groups.merge(own.id, into: group.id)
            return true
        }
        guard world.combatMayStart(helper), acceptsAll(group.targets, helper) else { return false }
        owner.groups.join(helper, to: group.id)
        if group.fighters.first.map(owner.aggressors.contains) == true {
            owner.aggressors.insert(helper)
        }
        begin(helper)
        owner.record(.assisted(helper, ally: ally))
        return true
    }

    /// Not a target of the group or a helper of one, and not hostile to a member.
    private func mayJoin(_ helper: ReferenceKey, _ group: CombatGroup) -> Bool {
        let joining = CombatFightJoining(owner: owner)
        return !group.targets.contains(helper)
            && !group.targets.contains { joining.helps(helper, $0, world: world) }
            && !group.members.contains { $0 != helper && isHostile(helper, to: $0) }
    }

    private func acceptsAll(_ targets: [ReferenceKey], _ key: ReferenceKey) -> Bool {
        targets.allSatisfy { accepts($0, key) }
    }

    func isHostile(_ key: ReferenceKey, to other: ReferenceKey) -> Bool {
        guard key != .player else { return false }
        return other == .player
            ? owner.hostility(of: key) == .hostile : world.combatIsHostile(key, toward: other)
    }

    // MARK: - Leaving

    /// A member of the player's group turns on the player.
    private func split(_ traitor: ReferenceKey) -> Bool {
        guard accepts(.player, traitor), let old = owner.groups.group(of: .player) else {
            return false
        }
        let loyal = old.members.filter {
            $0 != traitor && world.combatIsTeammate($0) && accepts(traitor, $0)
        }
        owner.groups.split(traitor, loyal: loyal)
        if let id = owner.groups.id(of: .player) {
            world.combatGroups.copyRecords(of: old.id, to: id)
            noteListed(traitor, in: id)
        }
        return true
    }

    /// `key` leaves its group, and the player's own group drops it.
    func leave(_ key: ReferenceKey) {
        guard owner.groups.id(of: key) != nil else { return }
        owner.groups.leave(key)
        if let id = owner.groups.id(of: .player) {
            owner.groups.drop(key, from: id)
        }
        owner.targets[key] = nil
        owner.targetPicks[key] = nil
        owner.nerves[key] = nil
        owner.aggressors.remove(key)
        owner.fightRests[key] = owner.stepSeconds
            + Double(CombatFightJoining.foeScanSeconds.lowerBound)
    }

    // MARK: - Accepting

    /// Whether `key` accepts `target` on its group's list.
    func accepts(_ target: ReferenceKey, _ key: ReferenceKey) -> Bool {
        let judged = owner.commanders[target] ?? target
        guard judged != key, target != key else { return false }
        var facts = CombatAcceptFacts()
        let leaderOf = { (actor: ReferenceKey) in
            world.combatIsTeammate(actor) ? .player : owner.commanders[actor] ?? actor
        }
        facts.sharesSpecialCombat = world.combatGroups
            .shareSpecialCombat(leaderOf(key), leaderOf(target))
        facts.actorIsPlayer = key == .player
        facts.targetIsPlayer = judged == .player
        facts.actorIsTeammate = key != .player && world.combatIsTeammate(key)
        facts.targetIsTeammate = target != .player && world.combatIsTeammate(target)
        facts.actorIsCommanded = owner.commanders[key] != nil
        guard key != .player else { return CombatAcceptRule.accepts(facts) }
        facts.aggression = world.combatAggression(of: key)
        facts.isFrenzied = isFrenzied(key)
        facts.targetIsFrenzied = isFrenzied(target)
        facts.isAngry = world.combatGroups.isAngry(key)
        facts.isGuard = world.combatIsGuard(key)
        facts.attacksForCrimes = world.combatAttacksPlayerOnSightForCrimes(key)
        facts.reaction = (judged == .player
            ? world.combatReaction(toPlayerOf: key)
            : world.combatReaction(of: key, toward: judged)) ?? .neutral
        facts.targetFightsUs = !world.combatIsChild(target) && owner.groups.targets(of: target)
            .contains { $0 == key || $0 == leaderOf(key) }
        return CombatAcceptRule.accepts(facts)
    }

    private func isFrenzied(_ key: ReferenceKey) -> Bool {
        key != .player && (
            world.combatInfluence(of: key).isFrenzied
                || world.combatAggression(of: key) >= AggroRadiusRule.frenzied
        )
    }
}
