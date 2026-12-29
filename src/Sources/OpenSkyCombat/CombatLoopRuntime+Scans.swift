// How actors notice a fight: each one's own detection pass finds whom it is hostile to and
// whom it helps, and the checks of those pairs start and join fights.
// See docs/skyrim/combat/loop.md#npc-foes.

import OpenSkyActorsInterface
public import OpenSkyCombatInterface
import OpenSkyConditions
public import OpenSkyFormatsESM
import OpenSkyMagicInterface
import simd

/// Whom one actor's last detection pass found.
nonisolated struct CombatScan: Equatable, Sendable {
    var foes: [ReferenceKey] = []
    /// Fighters it would help.
    var allies: [ReferenceKey] = []
    /// Whom an actor without Aggression could flee from.
    var threats: [ReferenceKey] = []

    var isEmpty: Bool {
        all.isEmpty
    }

    var all: [ReferenceKey] {
        foes + allies + threats
    }
}

extension CombatFightJoining {
    /// After each detection pass the next comes a random 1 to 2 seconds later.
    static let foeScanSeconds: ClosedRange<Float> = 1 ... 2
    static let complexFoeScanSeconds: ClosedRange<Float> = 2.5 ... 5
    /// No check runs over a longer distance (docs/skyrim/ai/detection.md).
    static let foeScanRange: Float = 8192
    /// Nobody attacks a teammate of the player on sight this far from the player.
    static let teammateRange: Float = 4000

    /// Runs the detection pass of each living actor whose wait is over.
    func scan(_ actors: [CombatActorObservation], world: any CombatLoopWorld) {
        let living = actors.filter { !$0.isDead && $0.key != .player }
        // Rebuilt instead of changed in place, so each wait costs one read and one write.
        var waits = [ReferenceKey: Float](minimumCapacity: living.count)
        var scans = [ReferenceKey: CombatScan](minimumCapacity: owner.scans.count)
        for observer in living {
            let wait = (owner.foeScanWaits[observer.key] ?? 0) - CombatLoopRuntime.fixedStepSeconds
            guard wait <= 0 else {
                waits[observer.key] = wait
                scans[observer.key] = owner.scans[observer.key]
                continue
            }
            waits[observer.key] = nextWait(world: world)
            let found = pass(of: observer, among: living, world: world)
            scans[observer.key] = found.isEmpty ? nil : found
        }
        owner.foeScanWaits = waits
        owner.scans = scans
    }

    private func nextWait(world: any CombatLoopWorld) -> Float {
        let range = world.isCombatSceneComplex ? Self.complexFoeScanSeconds : Self.foeScanSeconds
        let unit = Float(owner.foeScanRandom.next() % 1001) / 1000
        return range.lowerBound + (range.upperBound - range.lowerBound) * unit
    }

    private func pass(
        of observer: CombatActorObservation, among living: [CombatActorObservation],
        world: any CombatLoopWorld
    ) -> CombatScan {
        let key = observer.key
        let isFrenzied = attacksEverybody(key, influence: world.combatInfluence(of: key))
        let startsOnSight = !world.combatIsTeammate(key) && owner.commanders[key] != .player
        let own = owner.groups.id(of: key)
        let isMeek = own == nil && world.combatAggression(of: key) == 0
        var scan = CombatScan()
        for other in living where other.key != key {
            guard simd_distance(observer.feet, other.feet) <= Self.foeScanRange else { continue }
            if let group = owner.groups.id(of: other.key), group != own {
                if helps(key, other.key, world: world) {
                    scan.allies.append(other.key)
                    continue
                }
            }
            if isMeek, world.combatIsHostile(other.key, toward: key) {
                scan.threats.append(other.key)
            }
            guard startsOnSight, isFrenzied || world.combatIsHostile(key, toward: other.key)
            else { continue }
            if
                world.combatIsTeammate(other.key),
                simd_distance(other.feet, world.combatPlayer.feet) >= Self.teammateRange
            {
                continue
            }
            scan.foes.append(other.key)
        }
        return scan
    }

    /// Starts or joins a fight for each actor that notices a foe or an ally in a fight.
    func actOnSight(
        _ actors: [CombatActorObservation], stances: [ReferenceKey: ActorHostility],
        world: any CombatLoopWorld
    ) {
        guard let steps = owner.groupSteps else { return }
        for actor in actors {
            let key = actor.key
            guard let stance = stances[key], !isResting(key), !owner.aggroFleers.contains(key)
            else { continue }
            let influence = world.combatInfluence(of: key)
            guard !influence.refusesCombat else { continue }
            let attacksAll = attacksEverybody(key, influence: influence)
            if
                stance == .hostile || attacksAll, owner.commanders[key] != .player,
                !world.combatIsTeammate(key), world.combatGroups.notices(.player, by: key)
            {
                meet(.player, key, steps: steps)
            }
            let scan = owner.scans[key] ?? CombatScan()
            if
                owner.groups.id(of: key) == nil,
                let threat = scan.threats.first(where: { outmatches($0, key, world: world) })
            {
                flee(key, from: threat, world: world)
                continue
            }
            for foe in scan.foes where world.combatGroups.notices(foe, by: key) {
                meet(foe, key, steps: steps)
            }
            if let ally = scan.allies.first(where: {
                owner.groups.id(of: $0) != nil
                    && world.combatAwareness(of: key, toward: $0).isDetected
            }) {
                steps.join(key, ally)
            }
            if
                owner.groups.id(of: .player) != nil,
                owner.groups.id(of: key) != owner.groups.id(of: .player),
                world.combatAwareness(of: key, toward: .player).isDetected,
                helps(key, .player, world: world)
            {
                steps.join(key, .player)
            }
        }
    }

    /// An actor of a race that flees instead of fighting runs, and starts no fight.
    private func meet(
        _ foe: ReferenceKey, _ key: ReferenceKey, steps: CombatLoopRuntime.GroupSteps
    ) {
        // Most fighters notice a foe they already fight on every step.
        guard !owner.groups.targets(of: key).contains(foe) else { return }
        if owner.groups.id(of: key) == nil, steps.world.combatFleesInsteadOfFighting(key) {
            flee(key, from: foe, world: steps.world)
            return
        }
        steps.startFight(key, against: foe, cause: .sight)
    }

    /// Whether the meek `key` runs from a hostile actor that it notices, by the strength of the
    /// two (docs/skyrim/combat/fleeing.md#outside-a-fight).
    private func outmatches(
        _ threat: ReferenceKey, _ key: ReferenceKey, world: any CombatLoopWorld
    ) -> Bool {
        guard
            world.combatGroups.notices(threat, by: key),
            world.combatActor(key: threat)?.isDead == false,
            let confidence = world.combatConfidence(of: key)
        else { return false }
        let music = CombatLoopRuntime.BattleMusic(owner: owner)
        let against = music.strength(of: threat, world: world)
        return CombatTemperament(
            confidence: confidence,
            strengthRatio: against > 0
                ? music.strength(of: key, world: world) / against : CombatNerve.untouchedRatio,
            settings: owner.combatAI
        ).breaksOff
    }

    /// Forgets the actors whose flee package ended.
    func dropEndedFlights(world: any CombatLoopWorld) {
        guard !owner.aggroFleers.isEmpty else { return }
        owner.aggroFleers = owner.aggroFleers.filter { world.combatGroups.isInFlight($0) }
    }

    /// `key` runs by a flee package. It makes no group and is not in combat.
    func flee(_ key: ReferenceKey, from foe: ReferenceKey, world: any CombatLoopWorld) {
        world.combatGroups.startFlight(of: key, from: foe)
        owner.aggroFleers.insert(key)
    }

    /// An actor whose fight just ended looks round again at its next detection pass.
    private func isResting(_ key: ReferenceKey) -> Bool {
        guard let end = owner.fightRests[key] else { return false }
        guard end <= owner.stepSeconds else { return true }
        owner.fightRests[key] = nil
        return false
    }
}

extension CombatLoopRuntime {
    /// The NPC pairs perception tracks: whom each actor looks at with a fight in mind.
    public var watchedPairs: Set<CombatFoePair> {
        var pairs: Set<CombatFoePair> = []
        for (observer, scan) in scans {
            for target in scan.all {
                pairs.insert(CombatFoePair(observer: observer, target: target))
            }
        }
        return pairs
    }
}
