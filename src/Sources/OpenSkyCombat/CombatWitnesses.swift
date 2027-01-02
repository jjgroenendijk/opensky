// Who acts on an attack or a killing it saw. An event waits for each witness until its checks
// of both sides are done. See docs/skyrim/crime/violent-crimes.md#a-witness-to-an-attack.

public import OpenSkyFormatsESM

/// An attack or a killing that others may see.
nonisolated public struct CombatWitnessEvent: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case attack
        case killing
    }

    public let kind: Kind
    public let attacker: ReferenceKey
    public let victim: ReferenceKey

    public init(_ kind: Kind, by attacker: ReferenceKey, on victim: ReferenceKey) {
        self.kind = kind
        self.attacker = attacker
        self.victim = victim
    }
}

/// What one witness knows of an event, and how it stands to the two sides.
nonisolated public struct CombatWitnessFacts: Equatable, Sendable {
    public var detectsAttacker = false
    public var detectsVictim = false
    /// The victim's crime faction is its own, or in its shared crime list.
    public var caresAboutCrime = false
    public var isGuard = false
    public var isInCombat = false
    public var isHostileToAttacker = false
    public var isFriendOfAttacker = false
    public var isFriendOfVictim = false

    public init() {}

    /// Whether the witness starts to fight the attacker.
    public func turnsOnAttacker(after kind: CombatWitnessEvent.Kind) -> Bool {
        guard !detectsAttacker || !caresAboutCrime else {
            // It reports the crime instead, unless it is an enemy that saw an attack.
            return kind == .attack && !isInCombat && !isGuard && isHostileToAttacker
        }
        guard detectsVictim else { return false }
        return isGuard && caresAboutCrime || isHostileToAttacker
            || isFriendOfVictim && (!isFriendOfAttacker || caresAboutCrime)
    }
}

/// What the witnesses of a fight ask of the world.
@MainActor
public protocol CombatWitnessWorld {
    /// False while the player's crimes are not reported, for an attack that is known already,
    /// and for a killing between two members of a Special Combat faction.
    func isEvent(_ event: CombatWitnessEvent) -> Bool
    /// Every actor that could see the event.
    func witnesses(of event: CombatWitnessEvent) -> [ReferenceKey]
    /// Nil until the checks of both sides are done, which this asks for.
    func facts(of witness: ReferenceKey, about event: CombatWitnessEvent) -> CombatWitnessFacts?
    /// The witness holds a grudge against the player from now on.
    func turnAngry(_ witness: ReferenceKey)
    /// The witness fights and searches for the player because of a blow on `victim`.
    func chargeLater(_ victim: ReferenceKey, by witness: ReferenceKey)
    /// The witness says its DetectFriendDie line.
    func sayFriendDied(_ witness: ReferenceKey)
}

/// A world in which nobody sees anything.
public struct NoCombatWitnesses: CombatWitnessWorld {
    public init() {}

    public func isEvent(_: CombatWitnessEvent) -> Bool {
        false
    }

    public func witnesses(of _: CombatWitnessEvent) -> [ReferenceKey] {
        []
    }

    public func facts(of _: ReferenceKey, about _: CombatWitnessEvent) -> CombatWitnessFacts? {
        nil
    }

    public func turnAngry(_: ReferenceKey) {}

    public func chargeLater(_: ReferenceKey, by _: ReferenceKey) {}

    public func sayFriendDied(_: ReferenceKey) {}
}

/// An event with the witnesses that have not judged it yet.
nonisolated struct CombatPendingWitnesses: Equatable, Sendable {
    let event: CombatWitnessEvent
    var waiting: [ReferenceKey]
    /// The witnesses that turned on the player at the last update while their group searched.
    var searching: [ReferenceKey] = []
}

extension CombatLoopRuntime {
    /// `attacker` is about to be known as the one that struck `victim`. Call it before the
    /// blow changes how the victim feels or whom it fights.
    public func noteAttackSeen(by attacker: ReferenceKey, on victim: ReferenceKey) {
        guard
            let world, attacker != victim, !isFighting(victim), !aggroFleers.contains(victim),
            groupSteps?.isHostile(victim, to: attacker) == false,
            attacker == .player || !world.combatIsGuard(attacker)
        else { return }
        wait(for: CombatWitnessEvent(.attack, by: attacker, on: victim), world: world)
    }

    /// The player killed `victim`.
    public func noteKillingSeen(of victim: ReferenceKey) {
        guard let world else { return }
        wait(for: CombatWitnessEvent(.killing, by: .player, on: victim), world: world)
    }

    private func wait(for event: CombatWitnessEvent, world: any CombatLoopWorld) {
        guard
            !pendingWitnesses.contains(where: { $0.event == event }),
            world.combatWitnesses.isEvent(event)
        else { return }
        let witnesses = world.combatWitnesses.witnesses(of: event).filter {
            $0 != event.attacker && $0 != event.victim && commanders[$0] == nil
                && !world.combatIsTeammate($0)
        }
        guard !witnesses.isEmpty else { return }
        pendingWitnesses.append(CombatPendingWitnesses(event: event, waiting: witnesses))
    }

    /// Each witness whose checks are done judges its event, once.
    func judgeWitnesses(world: any CombatLoopWorld) {
        guard !pendingWitnesses.isEmpty else { return }
        pendingWitnesses = pendingWitnesses.compactMap { pending in
            var pending = pending
            for witness in pending.searching where isFighting(witness) {
                world.combatWitnesses.chargeLater(pending.event.victim, by: witness)
            }
            pending.searching = []
            pending.waiting = pending.waiting.filter { witness in
                guard groupSteps?.isAlive(witness) == true else { return false }
                guard let facts = world.combatWitnesses.facts(of: witness, about: pending.event)
                else { return true }
                if facts.turnsOnAttacker(after: pending.event.kind) {
                    turn(witness, on: pending.event, world: world)
                    if
                        pending.event.kind == .attack, pending.event.attacker == .player,
                        groups.group(of: witness)?.isSearching == true
                    {
                        pending.searching.append(witness)
                    }
                }
                return false
            }
            return pending.waiting.isEmpty && pending.searching.isEmpty ? nil : pending
        }
    }

    /// The attacker is listed even when the witness does not detect it, and its place now is
    /// worth a look.
    private func turn(
        _ witness: ReferenceKey, on event: CombatWitnessEvent, world: any CombatLoopWorld
    ) {
        if event.attacker == .player {
            world.combatWitnesses.turnAngry(witness)
        }
        guard startCombat(witness, with: event.attacker) else { return }
        if
            let group = groups.id(of: witness),
            let place = groupSteps?.feet(of: event.attacker)
        {
            groups[group]?.searchPoints.add(.witnessed, at: place)
        }
        if event.kind == .killing {
            world.combatWitnesses.sayFriendDied(witness)
        }
    }
}
