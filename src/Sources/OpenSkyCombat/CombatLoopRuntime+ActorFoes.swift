// NPC against NPC: an actor fights another actor it attacks on sight once it detects it,
// and fights back an actor that fights it. The player's side is chosen as before. See
// docs/skyrim/combat/loop.md#npc-foes.

import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyPhysics
import simd

extension CombatFightJoining {
    /// After each detection pass the next comes a random 1 to 2 seconds later
    /// (docs/skyrim/combat/loop.md#npc-foes).
    static let foeScanSeconds: ClosedRange<Float> = 1 ... 2
    static let complexFoeScanSeconds: ClosedRange<Float> = 2.5 ... 5
    /// How far apart two NPCs may be to count as foes. An OpenSky value: the distance at
    /// which a fight breaks off.
    static let foeScanRange: Float = 4096

    /// Whether `key` fights the player or the player's allies, or is one of those allies.
    /// An actor with no target yet counts, as a foe of the player.
    func fightsPlayerSide(_ key: ReferenceKey) -> Bool {
        guard let target = owner.targets[key], !owner.sidesWithPlayer(key) else { return true }
        return target == .player || owner.sidesWithPlayer(target)
    }

    /// Each living NPC finds, on its own detection pass, the NPCs within the range that it
    /// attacks on sight. A frenzied one attacks every NPC. The player's allies are left out
    /// on both sides.
    func scanFoes(_ actors: [CombatActorObservation], world: any CombatLoopWorld) {
        let player = world.combatPlayer.key
        let commanded = !owner.commanders.isEmpty
        let living = actors.filter {
            !$0.isDead && $0.key != player && !(commanded && owner.sidesWithPlayer($0.key))
        }
        // Rebuilt instead of changed in place, so each wait costs one read and one write.
        var waits = [ReferenceKey: Float](minimumCapacity: living.count)
        defer { owner.foeScanWaits = waits }
        for observer in living {
            let wait = (owner.foeScanWaits[observer.key] ?? 0) - CombatLoopRuntime.fixedStepSeconds
            guard wait <= 0 else {
                waits[observer.key] = wait
                continue
            }
            let isFrenzied = attacksEverybody(
                observer.key, influence: world.combatInfluence(of: observer.key)
            )
            let range = world.isCombatSceneComplex
                ? Self.complexFoeScanSeconds : Self.foeScanSeconds
            let unit = Float(owner.foeScanRandom.next() % 1001) / 1000
            waits[observer.key] = range
                .lowerBound + (range.upperBound - range.lowerBound) * unit
            let found = Set(living.compactMap { target -> CombatFoePair? in
                guard
                    target.key != observer.key,
                    simd_distance(observer.feet, target.feet) <= Self.foeScanRange,
                    isFrenzied || world.combatIsHostile(observer.key, toward: target.key)
                else { return nil }
                return CombatFoePair(observer: observer.key, target: target.key)
            })
            owner.scannedFoes[observer.key] = found.isEmpty ? nil : found
        }
        guard !owner.scannedFoes.isEmpty || !owner.aggroFoePairs.isEmpty else {
            owner.foePairs = []
            return
        }
        let keys = Set(living.map(\.key))
        owner.scannedFoes = owner.scannedFoes.filter { keys.contains($0.key) }
        owner.aggroFoePairs = owner.aggroFoePairs.filter {
            keys.contains($0.observer) && keys.contains($0.target)
        }
        let scanned = owner.scannedFoes.values
            .reduce(into: Set<CombatFoePair>()) { $0.formUnion($1) }
        owner.foePairs = scanned.filter { keys.contains($0.target) }.union(owner.aggroFoePairs)
    }

    /// The NPC each actor fights: the nearest one it attacks on sight and has detected,
    /// or one that fights it, unless it counts that one an ally or a friend. A frenzied
    /// attacker has no such protection. A fight back needs no detection.
    func actorFoes(
        among actors: [CombatActorObservation], world: any CombatLoopWorld
    ) -> [ReferenceKey: MeleeTarget] {
        FoeScan(owner: owner).actorFoes(among: actors, world: world)
    }
}

/// One NPC's last target pick, and the seconds until it picks again.
nonisolated struct CombatTargetPick: Equatable, Sendable {
    static let keptSeconds: Float = 1
    static let changedSeconds: Float = 3

    let target: ReferenceKey
    var wait: Float
}

extension ActorReaction {
    /// Ally and Friend: a target the observer does not fight back.
    var isFriendly: Bool {
        self == .ally || self == .friend
    }
}

extension CombatFightJoining {
    /// Finds the foes each actor fights among the observed actors.
    struct FoeScan {
        let owner: CombatLoopRuntime

        func actorFoes(
            among actors: [CombatActorObservation], world: any CombatLoopWorld
        ) -> [ReferenceKey: MeleeTarget] {
            owner.retaliating = []
            let joining = CombatFightJoining(owner: owner)
            let player = world.combatPlayer.key
            // Nobody fights an NPC, so nobody has an NPC foe.
            if
                owner.foePairs.isEmpty, owner.npcAssists.isEmpty,
                owner.targets.values.allSatisfy({ $0 == player })
            {
                return [:]
            }
            let living = Dictionary(
                actors
                    .filter { !$0.isDead && $0.key != player && !owner.sidesWithPlayer($0.key) }
                    .map { ($0.key, $0) }
            ) { first, _ in first }
            var options: [ReferenceKey: [CombatActorObservation]] = [:]
            var seen: Set<CombatFoePair> = []
            for pair in owner.foePairs.sorted() {
                guard
                    let target = living[pair.target], living[pair.observer] != nil,
                    world.combatAwareness(of: pair.observer, toward: pair.target).isDetected
                else { continue }
                options[pair.observer, default: []].append(target)
                seen.insert(pair)
            }
            var attacked: Set<ReferenceKey> = []
            let fights = owner.targets.filter { living[$0.value] != nil }
            for (attacker, victim) in fights.sorted(by: { $0.key < $1.key }) {
                guard
                    let attacking = living[attacker],
                    owner.machines[attacker]?.isEngaged == true,
                    world.combatReaction(of: victim, toward: attacker).map(\.isFriendly) != true
                    || joining.attacksEverybody(
                        attacker, influence: world.combatInfluence(of: attacker)
                    )
                else { continue }
                if options[victim]?.contains(where: { $0.key == attacker }) != true {
                    options[victim, default: []].append(attacking)
                    attacked.insert(victim)
                }
            }
            addAssistedFoes(to: &options, attacked: &attacked, living: living)
            var foes: [ReferenceKey: MeleeTarget] = [:]
            for (key, choices) in options {
                guard
                    let actor = living[key],
                    let foe = CombatAllyRule.nearest(
                        choices
                            .map { MeleeTarget(key: $0.key, feet: $0.feet, capsule: $0.capsule) },
                        to: actor.feet
                    )
                else { continue }
                foes[key] = foe
                if attacked.contains(key), !seen.contains(CombatFoePair(
                    observer: key,
                    target: foe.key
                )) {
                    owner.retaliating.insert(key)
                }
            }
            return foes
        }

        /// A helper fights the NPC its ally fights, unseen, while both live.
        func addAssistedFoes(
            to options: inout [ReferenceKey: [CombatActorObservation]],
            attacked: inout Set<ReferenceKey>,
            living: [ReferenceKey: CombatActorObservation]
        ) {
            for (helper, foe) in owner.npcAssists.sorted(by: { $0.key < $1.key }) {
                guard living[helper] != nil, let target = living[foe] else {
                    owner.npcAssists[helper] = nil
                    continue
                }
                guard options[helper]?.contains(where: { $0.key == foe }) != true else { continue }
                options[helper, default: []].append(target)
                attacked.insert(helper)
            }
        }
    }
}
