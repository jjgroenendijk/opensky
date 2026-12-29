// How an NPC fighter fills its hands, voice, and potion slot from its scored entries, as
// pure rules (docs/skyrim/combat/equipment.md#classes-and-passes).

/// Where the target stands while a fighter chooses.
nonisolated struct CombatEquipmentSituation: Equatable, Sendable {
    /// The distance now, and the one a second from now.
    var distance: Float
    var distanceSoon: Float
    /// The two bodies' radii together.
    var radii: Float
    /// The target's longest attack range; 0 when it holds nothing to attack with.
    var targetRange: Float
    /// The distance at which the target could not be reached, when it is marked.
    var unreachable: Float?

    /// Within the target's own range and this much more, every entry is near enough.
    static let nearSlack: Float = 512
    /// `distanceSoon` looks this far ahead.
    static let secondsAhead: Float = 1

    var nearest: Float {
        min(distance, distanceSoon)
    }

    var farthest: Float {
        max(distance, distanceSoon)
    }

    var nearBorder: Float {
        (targetRange > 0 ? targetRange + radii : 0) + Self.nearSlack
    }

    var isNear: Bool {
        nearest < nearBorder
    }

    /// 0 near the target; otherwise the range an attack must have to count.
    var distanceLimit: Float {
        isNear ? 0 : nearBorder
    }
}

nonisolated enum CombatEquipmentChoice {
    /// Out of reach or too close, the score keeps this share.
    static let outOfRangeShare: Float = 0.1
    /// The held entry may reach this much further before it counts as out of reach.
    static let heldReachSlack: Float = 384
    /// An entry not held must stand this much further out to not count as too close.
    static let unheldCloseSlack: Float = 256
    static let heldBonus: Float = 0.1
    /// Each place further down the list loses this much.
    static let listPenalty: Float = 0.0001
    /// An attack that does not reach must score this share of the attacks already taken.
    static let furtherAttackShare: Float = 0.1
    /// `fCombatInventoryResourceCurrentRequiredMult` and `...DesiredRequiredMult`.
    static let useNowCostFactor: Float = 1
    static let idealCostFactor: Float = 2
    /// `fCombatInventoryResourceRegenTime`.
    static let regenerationSeconds: Float = 3

    typealias Budgets = [CombatEquipmentResource: CombatEquipmentBudget]

    /// The set the fighter equips: scored for where the target stands now.
    static func useNow(
        _ entries: [CombatEquipmentEntry], situation: CombatEquipmentSituation, budgets: Budgets
    ) -> [CombatEquipmentEntry] {
        fill(
            entries.map { entry in
                var scored = entry
                scored.score = score(of: entry, in: situation)
                return scored
            },
            distanceLimit: situation.distanceLimit, budgets: budgets, costFactor: useNowCostFactor
        )
    }

    /// The set the fighter would hold with no thought for the distance. It guides movement.
    static func ideal(
        _ entries: [CombatEquipmentEntry], budgets: Budgets
    ) -> [CombatEquipmentEntry] {
        fill(
            entries.map { entry in
                var scored = entry
                scored.score += entry.isEquipped ? heldBonus : 0
                return scored
            },
            distanceLimit: 0, budgets: budgets, costFactor: idealCostFactor
        )
    }

    /// The score at the target's distance. An entry that cannot reach past the target's
    /// unreachable mark counts as out of reach.
    static func score(
        of entry: CombatEquipmentEntry, in situation: CombatEquipmentSituation
    ) -> Float {
        let bonus = entry.isEquipped ? heldBonus : 0
        guard let range = entry.range else { return entry.score + bonus }
        let reach = range.maximum + range.slack + situation.radii
        let farthest = reach + (entry.isEquipped ? heldReachSlack : 0)
        let closest = range.minimum + situation.radii + (entry.isEquipped ? 0 : unheldCloseSlack)
        let isCutOff = !strikesPastMark(entry, in: situation)
        var score = entry.score
        if situation.nearest > farthest || isCutOff {
            score *= outOfRangeShare * min(1, reach / max(situation.nearest, 1))
        } else if range.minimum > 0, situation.farthest < closest {
            score *= outOfRangeShare
        }
        return score + bonus
    }

    /// Whether the entry works past the unreachable mark on the target, if there is one.
    static func strikesPastMark(
        _ entry: CombatEquipmentEntry, in situation: CombatEquipmentSituation
    ) -> Bool {
        guard let mark = situation.unreachable, let range = entry.range else { return true }
        return !CombatUnreachableMark.isOutOfRange(
            minimum: range.minimum, reach: range.maximum, distance: mark
        )
    }

    /// The best score first. The higher form ID comes first in the list, and the left copy
    /// before the right one; a later place in the list costs a little.
    static func ordered(_ entries: [CombatEquipmentEntry]) -> [CombatEquipmentEntry] {
        let listed = entries.enumerated().sorted { first, second in
            if first.element.order != second.element.order {
                return first.element.order > second.element.order
            }
            let isLeft = first.element.slots == .leftHand
            if isLeft != (second.element.slots == .leftHand) {
                return isLeft
            }
            return first.offset < second.offset
        }.map(\.element)
        return listed.enumerated()
            .map { (place: $0.offset, score: $0.element.score - Float($0.offset) * listPenalty) }
            .sorted { ($0.score, -$0.place) > ($1.score, -$1.place) }
            .map { listed[$0.place] }
    }

    private static func fill(
        _ entries: [CombatEquipmentEntry], distanceLimit: Float, budgets: Budgets,
        costFactor: Float
    ) -> [CombatEquipmentEntry] {
        var filling = CombatEquipmentFilling(
            distanceLimit: distanceLimit, budgets: budgets, costFactor: costFactor
        )
        let ordered = ordered(entries)
        for pass in CombatEquipmentFilling.passes {
            filling.run(pass, over: ordered)
        }
        filling.takeWhatIsLeft()
        return filling.taken
    }
}

/// The state of one choice while its passes run.
nonisolated private struct CombatEquipmentFilling {
    struct Pass {
        let itemClass: CombatEquipmentClass
        var takesOne = true
    }

    static let passes = [
        Pass(itemClass: .restore), Pass(itemClass: .longWard), Pass(itemClass: .longEffect),
        Pass(itemClass: .attack), Pass(itemClass: .protection), Pass(itemClass: .shortEffect),
        Pass(itemClass: .attack, takesOne: false),
        Pass(itemClass: .emptyHandBlock, takesOne: false)
    ]

    let distanceLimit: Float
    var budgets: CombatEquipmentChoice.Budgets
    let costFactor: Float
    private(set) var taken: [CombatEquipmentEntry] = []
    private var usedSlots: CombatEquipmentSlots = []
    private var usedCopies: [CombatEquipmentItem: Int] = [:]
    private var usedResources: Set<CombatEquipmentResource> = []
    private var attackScores: Float = 0
    private var shortestBest: Float?
    /// Entries that failed the range test, and entries that cost too much.
    private var later: [CombatEquipmentEntry] = []
    private var tooDear: [CombatEquipmentEntry] = []

    init(distanceLimit: Float, budgets: CombatEquipmentChoice.Budgets, costFactor: Float) {
        self.distanceLimit = distanceLimit
        self.budgets = budgets
        self.costFactor = costFactor
    }

    mutating func run(_ pass: Pass, over entries: [CombatEquipmentEntry]) {
        for entry in entries where entry.itemClass == pass.itemClass && fits(entry) {
            guard isInRange(entry) else {
                Self.note(entry, in: &later)
                continue
            }
            if takeIfPaid(entry), pass.takesOne {
                return
            }
        }
    }

    /// The entries out of range, then those that cost too much, when a slot is still free.
    mutating func takeWhatIsLeft() {
        for entry in later where fits(entry) {
            _ = takeIfPaid(entry)
        }
        for entry in tooDear where fits(entry) {
            guard let cost = entry.cost, !usedResources.contains(cost.resource) else { continue }
            take(entry)
        }
    }

    private func fits(_ entry: CombatEquipmentEntry) -> Bool {
        guard entry.score > 0, !entry.slots.isEmpty, usedSlots.isDisjoint(with: entry.slots)
        else { return false }
        if entry.itemClass == .emptyHandBlock, !holdsBlockingWeapon {
            return false
        }
        return entry.copies.map { usedCopies[entry.item, default: 0] < $0 } ?? true
    }

    /// The block with an empty left hand needs a melee weapon in the right one.
    private var holdsBlockingWeapon: Bool {
        taken.contains { $0.slots == .rightHand && $0.blocksAlone }
    }

    private func isInRange(_ entry: CombatEquipmentEntry) -> Bool {
        guard let range = entry.range, let shortestBest, range.maximum < shortestBest else {
            return true
        }
        return entry.itemClass == .attack && range.maximum >= distanceLimit
            && entry.score >= CombatEquipmentChoice.furtherAttackShare * attackScores
    }

    private mutating func takeIfPaid(_ entry: CombatEquipmentEntry) -> Bool {
        if let cost = entry.cost, let budget = budgets[cost.resource] {
            let isPaid = budget.amount > cost.amount * costFactor
                || cost.amount < budget.regeneration * CombatEquipmentChoice.regenerationSeconds
            guard isPaid else {
                Self.note(entry, in: &tooDear)
                return false
            }
            budgets[cost.resource]?.amount -= cost.amount
        }
        take(entry)
        return true
    }

    private mutating func take(_ entry: CombatEquipmentEntry) {
        taken.append(entry)
        usedSlots.formUnion(entry.slots)
        usedCopies[entry.item, default: 0] += 1
        if let cost = entry.cost {
            usedResources.insert(cost.resource)
        }
        if entry.itemClass == .attack {
            attackScores += entry.score
            if let best = entry.range?.best {
                shortestBest = min(shortestBest ?? best, best)
            }
        }
    }

    private static func note(_ entry: CombatEquipmentEntry, in list: inout [CombatEquipmentEntry]) {
        if !list.contains(entry) {
            list.append(entry)
        }
    }
}
