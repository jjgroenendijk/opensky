// The checks a combat group runs on its own time: which targets it drops, whether it
// searches, and which target each member takes.
// See docs/skyrim/combat/detection-dialogue.md#when-a-group-drops-a-target.

import OpenSkyActorsInterface
import OpenSkyCombatInterface
public import OpenSkyFormatsESM
import OpenSkyPerceptionInterface
import OpenSkyPhysics
import simd

/// One fighter's last target choice, and the seconds until it chooses again.
nonisolated struct CombatTargetPick: Equatable, Sendable {
    let target: ReferenceKey
    var wait: Float
}

extension CombatLoopRuntime.GroupSteps {
    private var step: Float {
        CombatLoopRuntime.fixedStepSeconds
    }

    // MARK: - The player's group

    /// A group that is not searching puts the player in a fight once the player detects a
    /// member that has the player as its target. A player without targets leaves its group.
    func settlePlayer() {
        for group in owner.groups.groups(listing: .player) where !group.isSearching {
            for member in group.fighters
                where owner.targets[member] == .player && world.combatGroups.playerDetects(member)
            {
                listForPlayer(member)
            }
        }
        if let own = owner.groups.group(of: .player), own.targets.isEmpty {
            owner.groups.leave(.player)
        }
    }

    // MARK: - Dropping

    func checkTargets() {
        for group in owner.groups.ordered {
            let wait = group.untilCheck - step
            guard wait <= 0 else {
                owner.groups[group.id]?.untilCheck = wait
                continue
            }
            owner.groups[group.id]?.untilCheck = CombatDropRule.checkSeconds
            for target in group.targets where drops(target, group) {
                owner.groups.drop(target, from: group.id)
            }
        }
    }

    private func drops(_ target: ReferenceKey, _ group: CombatGroup) -> Bool {
        var facts = CombatDropFacts()
        facts.record = world.combatGroups.record(of: target, group: group.id)
        facts.isGone = target != .player && (isDead(target) || isOut(target, for: group))
        facts.isGroupSearching = group.isSearching
        facts.hasEngagedMember = group.fighters.contains { owner.targets[$0] == target }
        let fleeing = group.fighters.count(where: isFleeing)
        facts.everyoneFlees = fleeing > 0 && fleeing == group.fighters.count
        if let place = facts.record.lastKnown {
            facts.nearestMember = nearest(group, to: place)
        }
        return CombatDropRule.drops(facts, maximumPoints: CombatTargetRecord.maximumPoints)
    }

    private func isOut(_ target: ReferenceKey, for group: CombatGroup) -> Bool {
        group.fighters.first.map { world.combatGroups.place(of: target, for: $0).isOut } ?? false
    }

    /// A member that ignores combat does not count as near.
    private func nearest(_ group: CombatGroup, to place: SIMD3<Float>) -> Float {
        group.members.filter { !owner.bystanders.contains($0) }
            .compactMap { feet(of: $0).map { simd_distance($0, place) } }
            .min() ?? .infinity
    }

    func feet(of key: ReferenceKey) -> SIMD3<Float>? {
        key == .player ? world.combatPlayer.feet : world.combatActor(key: key)?.feet
    }

    private func isFleeing(_ key: ReferenceKey) -> Bool {
        owner.fleesInFight(key)
    }

    // MARK: - Searching

    /// A group that lost every target searches, while a member has one of them as its target
    /// and fewer members flee than fight on.
    func settleSearches() {
        for group in owner.groups.ordered {
            let fighters = group.fighters
            let fleeing = fighters.count(where: isFleeing)
            let isSearching = !group.targets.isEmpty && fleeing < fighters.count - fleeing
                && fighters.contains { owner.targets[$0].map(group.targets.contains) == true }
                && group.targets.allSatisfy {
                    world.combatGroups.record(of: $0, group: group.id).phase == .lost
                }
            if isSearching != group.isSearching {
                owner.groups[group.id]?.isSearching = isSearching
            }
        }
    }

    // MARK: - Choosing

    /// The target of one fighter now. Nil when its group has none it may choose.
    func chooseTarget(of actor: CombatActorObservation) -> ReferenceKey? {
        let key = actor.key
        guard let group = owner.groups.group(of: key) else { return nil }
        if
            var pick = owner.targetPicks[key], pick.wait > step,
            group.targets.contains(pick.target), mayKeep(pick.target, for: key)
        {
            pick.wait -= step
            owner.targetPicks[key] = pick
            return pick.target
        }
        let options = group.targets.compactMap { option($0, for: actor, in: group) }
        guard let picked = CombatTargetChoice.pick(among: options) else {
            owner.targetPicks[key] = nil
            return nil
        }
        let old = owner.targetPicks[key]?.target
        owner.targetPicks[key] = CombatTargetPick(
            target: picked,
            wait: old == nil || old == picked
                ? CombatTargetChoice.keptSeconds : CombatTargetChoice.changedSeconds
        )
        return picked
    }

    /// False for a target in no loaded cell, which its place tells of.
    private func isDead(_ target: ReferenceKey) -> Bool {
        target != .player && world.combatActor(key: target)?.isDead == true
    }

    /// A target that died or went out makes the fighter choose at once.
    private func mayKeep(_ target: ReferenceKey, for key: ReferenceKey) -> Bool {
        !isDead(target) && !world.combatGroups.place(of: target, for: key).isOut
    }

    private func option(
        _ target: ReferenceKey, for actor: CombatActorObservation, in group: CombatGroup
    ) -> CombatTargetOption? {
        let key = actor.key
        let record = world.combatGroups.record(of: target, group: group.id)
        guard let feet = feet(of: target) ?? record.lastKnown else { return nil }
        let place = world.combatGroups.place(of: target, for: key)
        let sight = world.combatGroups.sight(of: target, by: key)
        var option = CombatTargetOption(key: target)
        option.isAllowed = !place.isOut && !place.isInOtherZone
            && !(world.combatIsTeammate(key) && world.combatIsChild(target))
        option.isCurrent = owner.targets[key] == target
        option.isDetected = record.isDetected(isCurrent: option.isCurrent)
        option.isSeen = sight.isSeen
        option.isInViewCone = sight.isInViewCone
        option.wasJustSeen = (owner.sightClocks[key]?.unseenSeconds ?? .infinity)
            <= CombatTargetChoice.justSeenSeconds
        option.fightsAlike = fightsInMelee(key) == fightsInMelee(target)
        option.distance = simd_distance(actor.feet, feet)
        option.isElsewhere = place.isElsewhere
        option.isOutOfReach = place.isOutOfReach
        option.isOutsideArea = isOutsideArea(feet, of: key, isElsewhere: place.isElsewhere)
        option.isDead = isDead(target)
        option.isFleeing = isFleeing(target)
        option.lastKnownAge = record.lastKnownAge
        option.listedAt = group.listedAt[target] ?? 0
        return option
    }

    /// A staff, a spell, a bow, or a crossbow is no melee; two empty hands are.
    private func fightsInMelee(_ key: ReferenceKey) -> Bool {
        if key == .player {
            return world.combatPlayerMelee().map { !$0.weapon.handType.isRanged } ?? true
        }
        return !owner.fightsRanged(key)
    }

    /// Tested only for a fighter whose best item reaches less far, or a target in another place.
    private func isOutsideArea(
        _ feet: SIMD3<Float>, of key: ReferenceKey, isElsewhere: Bool
    ) -> Bool {
        let range = owner.weaponChoices[key]?.sets?.useNow.maximum ?? 0
        guard isElsewhere || range < CombatTargetChoice.areaRange else { return false }
        return owner.areaSphere(of: key).map { !$0.holds(feet) } ?? false
    }
}

extension CombatLoopRuntime {
    /// The actor fights `target` from now on. A new target ends its move under way.
    func setTarget(_ target: ReferenceKey, of key: ReferenceKey) {
        let old = targets[key]
        guard old != target else { return }
        if old != nil {
            updateBehavior(of: key) { $0.changeTarget() }
        }
        targets[key] = target
    }

    /// The target list `key` shares with its group. The player's holds whom it fights.
    public func combatTargets(of key: ReferenceKey) -> Set<ReferenceKey> {
        Set(groups.targets(of: key))
    }

    /// Whether a fight without a target ends now. A running attack or stagger ends first.
    func mayEndFight(_ key: ReferenceKey) -> Bool {
        guard let phase = machines[key]?.phase else { return true }
        return !phase.isAttacking && phase != .staggered
    }
}
