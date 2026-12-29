// The combat groups: who fights beside whom, and the one target list each group shares.
// See docs/skyrim/combat/groups.md.

import OpenSkyCombatInterface
import OpenSkyFormatsESM

nonisolated struct CombatGroup: Equatable, Sendable {
    let id: Int
    /// In the order they joined.
    fileprivate(set) var members: [ReferenceKey]
    /// In the order they were listed.
    fileprivate(set) var targets: [ReferenceKey] = []
    /// When each target was listed, on the step clock.
    var listedAt: [ReferenceKey: Double] = [:]
    var isSearching = false
    /// The places worth a look, which a witness may add before the search starts.
    var searchPoints = CombatSearchPoints()
    /// Nil while the group does not search.
    var search: CombatGroupSearch?
    /// The last blow of each target against a member.
    var hits: [ReferenceKey: CombatGroupHit] = [:]
    var fairFight = CombatFairFight.undecided
    /// Seconds until the targets are checked again; the first check comes sooner.
    var untilCheck = CombatDropRule.firstCheckSeconds

    /// The members that fight. The player never counts as active, fleeing, or engaged.
    var fighters: [ReferenceKey] {
        members.filter { $0 != .player }
    }
}

/// Every combat group. An actor is in one group at most, and on the list of any number.
nonisolated struct CombatGroupBook: Equatable, Sendable {
    /// A list with this many targets lets no new fight with the player start.
    static let playerTargetLimit = 20

    private(set) var groups: [Int: CombatGroup] = [:]
    private var groupIDs: [ReferenceKey: Int] = [:]
    private var nextID = 1

    var isEmpty: Bool {
        groups.isEmpty
    }

    /// The groups in the order they were made.
    var ordered: [CombatGroup] {
        groups.values.sorted { $0.id < $1.id }
    }

    subscript(id: Int) -> CombatGroup? {
        get { groups[id] }
        set {
            guard groups[id] != nil, let newValue else { return }
            groups[id] = newValue
        }
    }

    func id(of member: ReferenceKey) -> Int? {
        groupIDs[member]
    }

    func group(of member: ReferenceKey) -> CombatGroup? {
        groupIDs[member].flatMap { groups[$0] }
    }

    /// The target list of `member`'s group. Empty outside a group.
    func targets(of member: ReferenceKey) -> [ReferenceKey] {
        group(of: member)?.targets ?? []
    }

    func groups(listing target: ReferenceKey) -> [CombatGroup] {
        ordered.filter { $0.targets.contains(target) }
    }

    /// A new group with one member and one target. The member leaves the group it was in.
    @discardableResult
    mutating func start(_ member: ReferenceKey, against target: ReferenceKey) -> Int {
        leave(member)
        let id = nextID
        nextID += 1
        groups[id] = CombatGroup(id: id, members: [member], targets: [target])
        groupIDs[member] = id
        return id
    }

    /// `member` joins a group and shares its whole list.
    mutating func join(_ member: ReferenceKey, to id: Int) {
        guard groups[id] != nil, groupIDs[member] != id else { return }
        leave(member)
        groups[id]?.members.append(member)
        groups[id]?.targets.removeAll { $0 == member }
        groupIDs[member] = id
    }

    /// Puts `target` on a group's list. A member of the group is never its target.
    /// - Returns: true when it was not listed before.
    @discardableResult
    mutating func list(_ target: ReferenceKey, in id: Int) -> Bool {
        guard
            let group = groups[id], !group.targets.contains(target),
            !group.members.contains(target)
        else { return false }
        groups[id]?.targets.append(target)
        return true
    }

    mutating func drop(_ target: ReferenceKey, from id: Int) {
        groups[id]?.targets.removeAll { $0 == target }
        groups[id]?.listedAt[target] = nil
        groups[id]?.hits[target] = nil
    }

    /// Takes `target` off every list.
    mutating func dropEverywhere(_ target: ReferenceKey) {
        for id in groups.keys {
            drop(target, from: id)
        }
    }

    /// A group ends with its last member.
    mutating func leave(_ member: ReferenceKey) {
        guard let id = groupIDs.removeValue(forKey: member) else { return }
        groups[id]?.members.removeAll { $0 == member }
        if groups[id]?.members.isEmpty == true {
            groups[id] = nil
        }
    }

    /// Every member and target of `incoming` moves to `receiver`. A decided fair fight of
    /// the incoming group replaces the receiver's, and a search only one of them has is
    /// decided by the receiver.
    mutating func merge(_ incoming: Int, into receiver: Int) {
        guard incoming != receiver, let old = groups[incoming], groups[receiver] != nil
        else { return }
        for member in old.members {
            join(member, to: receiver)
        }
        groups[incoming] = nil
        for target in old.targets where list(target, in: receiver) {
            groups[receiver]?.listedAt[target] = old.listedAt[target]
        }
        groups[receiver]?.hits.merge(old.hits) { $0.time < $1.time ? $1 : $0 }
        if old.fairFight.isDecided {
            groups[receiver]?.fairFight = old.fairFight
        }
    }

    /// `traitor` turns on the player it fought beside: it leaves alone against the player, and
    /// the player and `loyal` go on together with a copy of the list plus the traitor.
    mutating func split(_ traitor: ReferenceKey, loyal: [ReferenceKey]) {
        guard let old = group(of: .player), old.members.contains(traitor) else { return }
        start(traitor, against: .player)
        let id = start(.player, against: traitor)
        for member in loyal where member != traitor && old.members.contains(member) {
            join(member, to: id)
        }
        let list = old.targets + [traitor]
        groups[id]?.targets = list
        groups[id]?.listedAt = old.listedAt
    }
}

nonisolated extension CombatFairFight {
    var isDecided: Bool {
        self == .yes || self == .no
    }
}
