// What the combat groups ask of the world: the shared records of their targets, and the facts
// that start a fight or choose a target. See docs/skyrim/combat/groups.md.

public import OpenSkyFormatsESM
public import OpenSkyPerceptionInterface

/// What one fighter's own newest detection check says of a target. A check older than two
/// seconds says nothing.
nonisolated public struct CombatTargetSight: Equatable, Sendable {
    public var isSeen: Bool
    public var isInViewCone: Bool

    public init(isSeen: Bool = false, isInViewCone: Bool = false) {
        self.isSeen = isSeen
        self.isInViewCone = isInViewCone
    }
}

/// Where a target is and what state it is in, as one fighter must take it.
nonisolated public struct CombatTargetPlace: Equatable, Sendable {
    /// Disabled, deleted, or unconscious, or an essential actor that is down.
    public var isOut = false
    /// In an encounter zone the fighter may not follow it to.
    public var isInOtherZone = false
    /// In another cell or worldspace.
    public var isElsewhere = false
    /// In a place that is not loaded, for a fighter that is not persistent.
    public var isOutOfReach = false

    public init() {}
}

@MainActor
public protocol CombatGroupWorld {
    func record(of target: ReferenceKey, group: Int) -> CombatTargetRecord
    func mergeRecords(of incoming: Int, into receiver: Int)
    func copyRecords(of group: Int, to other: Int)
    /// Whether the newest check of `observer` gave `target` a detection value of 0 or more.
    func notices(_ target: ReferenceKey, by observer: ReferenceKey) -> Bool
    /// Whether the player's newest check of `key` found it.
    func playerDetects(_ key: ReferenceKey) -> Bool
    func sight(of target: ReferenceKey, by observer: ReferenceKey) -> CombatTargetSight
    func place(of target: ReferenceKey, for observer: ReferenceKey) -> CombatTargetPlace
    /// A living, enabled actor in no loaded cell keeps its fight when it is persistent.
    func staysInFight(_ key: ReferenceKey) -> Bool
    /// Restrained or unconscious, so a script cannot send `key` into a fight.
    func isHelpless(_ key: ReferenceKey) -> Bool
    /// A guard on its way to arrest the player, or in the arrest talk.
    func isArrestingPlayer(_ key: ReferenceKey) -> Bool
    /// False when the race of `key` cannot enter the water its target swims in, or cannot
    /// leave the water for a target on land.
    func reaches(targetThatSwims: Bool, _ key: ReferenceKey) -> Bool
    /// Both are members of a faction with the Special Combat flag.
    func shareSpecialCombat(_ one: ReferenceKey, _ other: ReferenceKey) -> Bool
    /// `key` holds a grudge against the player, whatever its Aggression.
    func isAngry(_ key: ReferenceKey) -> Bool
    /// `key` runs from `foe` outside a fight, by a flee package.
    func startFlight(of key: ReferenceKey, from foe: ReferenceKey)
    /// Whether that package still runs.
    func isInFlight(_ key: ReferenceKey) -> Bool
}

extension CombatGroupWorld {
    public func staysInFight(_: ReferenceKey) -> Bool {
        false
    }

    public func isHelpless(_: ReferenceKey) -> Bool {
        false
    }

    public func isArrestingPlayer(_: ReferenceKey) -> Bool {
        false
    }

    public func reaches(targetThatSwims _: Bool, _: ReferenceKey) -> Bool {
        true
    }
}

/// A world without detection, where nobody notices anybody.
public struct NoCombatGroups: CombatGroupWorld {
    public init() {}

    public func record(of _: ReferenceKey, group _: Int) -> CombatTargetRecord {
        CombatTargetRecord()
    }

    public func mergeRecords(of _: Int, into _: Int) {}

    public func copyRecords(of _: Int, to _: Int) {}

    public func notices(_: ReferenceKey, by _: ReferenceKey) -> Bool {
        false
    }

    public func playerDetects(_: ReferenceKey) -> Bool {
        false
    }

    public func sight(of _: ReferenceKey, by _: ReferenceKey) -> CombatTargetSight {
        CombatTargetSight()
    }

    public func place(of _: ReferenceKey, for _: ReferenceKey) -> CombatTargetPlace {
        CombatTargetPlace()
    }

    public func shareSpecialCombat(_: ReferenceKey, _: ReferenceKey) -> Bool {
        false
    }

    public func isAngry(_: ReferenceKey) -> Bool {
        false
    }

    public func startFlight(of _: ReferenceKey, from _: ReferenceKey) {}

    public func isInFlight(_: ReferenceKey) -> Bool {
        false
    }
}
