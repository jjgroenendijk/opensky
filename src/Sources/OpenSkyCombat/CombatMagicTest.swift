// Whether an NPC fighter has a use for a magic item now: the test of each kind
// (docs/skyrim/combat/magic-choice.md#the-test-of-each-kind).

/// What the tests read of the combat target.
nonisolated struct CombatMagicTarget: Equatable, Sendable {
    /// How far the attack it holds reaches; nil when it holds nothing to attack with. Bare
    /// hands count.
    var range: Float?
    /// The distance it likes to attack from.
    var preferred: Float = 0
    /// It holds a weapon that a disarm can take.
    var holdsWeapon = false
    /// It looks at the caster within `CombatMagicTest.wardAngle` to each side.
    var facesCaster = false
    /// It swings or casts now.
    var isAttacking = false
    var isStaggered = false
}

/// What the tests read of the caster and of the ground between the two.
nonisolated struct CombatMagicSituation: Equatable, Sendable {
    var target = CombatMagicTarget()
    var distance: Float = 0
    /// The two bodies' radii together.
    var radii: Float = 0
    /// The distance the target could not be reached at, when it is marked.
    var unreachable: Float?
    /// How far the target stands outside the combat area; 0 inside it.
    var outsideArea: Float = 0
    /// The seconds since the caster saw the target.
    var unseenSeconds: Float = 0
    /// The caster's group detects the target now.
    var isDetectedByGroup = true
    var flees = false
    /// In the bleedout an actor gets up from.
    var bleedsOut = false
    var isSearching = false
    var isDark = false
    var healthShare: Float = 1
    var magickaShare: Float = 1
    /// The present `Magicka`.
    var magicka: Float = 0
    var staffCharge: Float = .infinity
    var isReanimated = false
    /// Below these shares of the maximum a restore is of use.
    var restoreLimits = CombatRestoreLimits(defensive: 0)
    /// The seconds until a kind may be used again.
    var pauses: [CombatMagicKind: Float] = [:]
    /// The best attack in the list for the distance now.
    var bestAttack: CombatEquipmentEntry?
    /// The seconds since something a ward would stop was on its way or about to start.
    var secondsSinceThreat: Float = .infinity

    var pausesRestore: Bool {
        (pauses[.restoreHealth] ?? 0) > 0
    }
}

/// The shares of the maximum below which a fighter restores a value
/// (docs/skyrim/combat/npc-potions.md#restoring).
nonisolated struct CombatRestoreLimits: Equatable, Sendable {
    var health: Float
    var magicka: Float

    init(defensive: Float) {
        let share = defensive.isFinite ? min(max(defensive, 0), 1) : 0
        health = 0.5 * share
        magicka = 0.25 + 0.15 * share
    }
}

nonisolated enum CombatMagicTest {
    static let wardMagickaShare: Float = 0.5
    static let wardReachSlack: Float = 384
    static let wardAngle: Float = 60 * .pi / 180
    /// A ward up to this long needs a target that faces the caster.
    static let shortWardSeconds: Float = 15
    static let seenSeconds: Float = 3
    static let armourSlack: Float = 256
    /// A cloak works this near: its area, in feet, times the first, plus the second.
    static let cloak = (perFoot: Float(22), slack: Float(128))
    static let boundWeaponSlack: Float = 1024
    static let hiddenDistance: Float = 1024
    static let paralysisSlack: Float = 384
    static let disarmSlack: Float = 256

    /// Whether `item` is of use now. A torch, a shield, and a weapon have no test here.
    static func passes(_ item: CombatMagicItem, in now: CombatMagicSituation) -> Bool {
        let kind = item.use.kind
        guard !now.flees || kind.worksInFlight, (now.pauses[kind] ?? 0) <= 0 else { return false }
        switch kind {
        case .attack, .stagger:
            return true
        case .restoreHealth, .restoreMagicka:
            return canStart(item, now) && item.conditionsPass && needsRestore(kind, now)
        case .ward:
            return now.magickaShare > wardMagickaShare && isIdle(item) && item.conditionsPass
                && wardHelps(item, now)
        case .armour:
            return canStart(item, now) && armourHelps(item, now)
        case .cloak:
            return canStart(item, now) && cloakHelps(item, now)
        case .boundWeapon:
            return canStart(item, now) && item.conditionsPass && isReachable(item, now)
                && boundWeaponHelps(item, now)
        case .summon:
            return canStart(item, now) && item.conditionsPass && knowsTarget(item, now)
        case .reanimate:
            return !now.isReanimated && canStart(item, now) && item.conditionsPass
        case .light, .invisibility, .paralysis, .disarm, .command, .banish, .turnUndead, .script:
            return passesControl(item, in: now)
        }
    }

    /// The kinds that hide the fighter or hold its target back.
    private static func passesControl(
        _ item: CombatMagicItem, in now: CombatMagicSituation
    ) -> Bool {
        switch item.use.kind {
        case .light:
            return now.isSearching && canStart(item, now) && now.isDark
        case .invisibility:
            return canStart(item, now) && hidingHelps(item, now)
        case .paralysis:
            let reach = max(now.target.range ?? 0, now.bestAttack?.range?.maximum ?? 0)
            return canStart(item, now) && item.conditionsPass
                && now.distance < reach + now.radii + paralysisSlack
        case .disarm:
            return canPay(item, now) && item.conditionsPass && now.target.holdsWeapon
                && now.distance < (now.target.range ?? 0) + now.radii + disarmSlack
        default:
            return canStart(item, now) && item.conditionsPass
        }
    }

    static let staggerDistance: Float = 256
    /// How far past the start distance a short armour or a cloak still runs.
    static let armourStopSlack: Float = 512
    static let cloakStopSlack: Float = 384
    static let wardStopShare: Float = 0.25
    static let wardTailSeconds: Float = 1
    static let restoreSlack: Float = 0.25
    /// A fighter looks for dangerous projectiles at least this often.
    static let shotLookSeconds: Float = 0.25

    /// Whether the loop of a hand or of the voice may start `item`: the test of the choice,
    /// with the threat a ward waits for and what a stagger is good for
    /// (docs/skyrim/combat/npc-casting.md#kinds-of-spells).
    static func mayCast(_ item: CombatMagicItem, in now: CombatMagicSituation) -> Bool {
        switch item.use.kind {
        case .attack:
            !now.flees && canPay(item, now) && item.conditionsPass
        case .stagger:
            passes(item, in: now) && canStart(item, now) && item.conditionsPass
                && !now.target.isStaggered
                && (now.target.isAttacking || now.distance < now.radii + staggerDistance)
        case .ward:
            now.magickaShare > wardMagickaShare && isIdle(item) && item.conditionsPass
                && now.secondsSinceThreat <= 0
        default:
            passes(item, in: now) && item.conditionsPass
        }
    }

    /// Whether a running concentration spell still has its reason.
    static func goesOn(
        _ item: CombatMagicItem, for seconds: Float, in now: CombatMagicSituation
    ) -> Bool {
        switch item.use.kind {
        case .restoreHealth:
            seconds < 2 || !now.pausesRestore
                && now.healthShare < now.restoreLimits.health + restoreSlack
        case .restoreMagicka:
            seconds < 2 || !now.pausesRestore
                && now.magickaShare < now.restoreLimits.magicka + restoreSlack
        case .ward:
            now.secondsSinceThreat <= wardTailSeconds && now.magickaShare >= wardStopShare
        case .armour:
            now.distance < (now.target.range ?? 0) + now.radii + armourStopSlack
        case .cloak:
            now.distance < item.use.area * cloak.perFoot + cloakStopSlack
        case .light:
            now.isSearching
        case .stagger:
            !now.target.isStaggered
        default:
            true
        }
    }

    // MARK: - The terms

    static func canPay(_ item: CombatMagicItem, _ now: CombatMagicSituation) -> Bool {
        switch item.item {
        case .scroll, .potion, .shout: true
        case .staff: item.cost < now.staffCharge
        default: item.cost < now.magicka
        }
    }

    private static func isIdle(_ item: CombatMagicItem) -> Bool {
        item.isConcentration || !item.isActive
    }

    private static func canStart(_ item: CombatMagicItem, _ now: CombatMagicSituation) -> Bool {
        canPay(item, now) && isIdle(item)
    }

    private static func isReachable(
        _ item: CombatMagicItem, _ now: CombatMagicSituation
    ) -> Bool {
        let range = item.boundWeapon == nil ? item.range?.maximum ?? 0 : item.boundReach
        let isCutOff = now.unreachable.map {
            CombatUnreachableMark.isOutOfRange(reach: range, distance: $0)
        } ?? false
        return !isCutOff && now.outsideArea <= range
    }

    private static func needsRestore(
        _ kind: CombatMagicKind, _ now: CombatMagicSituation
    ) -> Bool {
        kind == .restoreHealth
            ? now.bleedsOut || now.healthShare < now.restoreLimits.health
            : now.magickaShare < now.restoreLimits.magicka
    }

    private static func wardHelps(_ item: CombatMagicItem, _ now: CombatMagicSituation) -> Bool {
        guard
            let range = now.target.range,
            now.distance < range + now.radii + wardReachSlack
        else { return false }
        let duration = item.isConcentration ? 0 : item.use.duration
        if duration <= shortWardSeconds {
            return now.target.facesCaster
        }
        return knowsTarget(duration: duration, now)
    }

    private static func armourHelps(_ item: CombatMagicItem, _ now: CombatMagicSituation) -> Bool {
        guard let range = now.target.range else { return false }
        return item.use.duration >= CombatMagicKind.longSeconds
            || now.distance < range + now.radii + armourSlack
    }

    private static func cloakHelps(_ item: CombatMagicItem, _ now: CombatMagicSituation) -> Bool {
        let limit = item.use.area * cloak.perFoot + cloak.slack
        return now.distance < limit
            || item.use.duration >= CombatMagicKind.longSeconds && now.target.preferred < limit
    }

    private static func boundWeaponHelps(
        _ item: CombatMagicItem, _ now: CombatMagicSituation
    ) -> Bool {
        item.boundWeapon != nil && item.boundScore > (now.bestAttack?.score ?? 0)
            && now.distance < item.boundReach + boundWeaponSlack
    }

    private static func hidingHelps(_ item: CombatMagicItem, _ now: CombatMagicSituation) -> Bool {
        if now.flees {
            return true
        }
        guard let best = now.bestAttack, best.isMelee else { return false }
        return now.distance > hiddenDistance && isReachable(item, now)
    }

    private static func knowsTarget(_ item: CombatMagicItem, _ now: CombatMagicSituation) -> Bool {
        knowsTarget(duration: item.use.duration, now)
    }

    /// A short effect needs a target seen of late, a long one a target the group detects.
    private static func knowsTarget(duration: Float, _ now: CombatMagicSituation) -> Bool {
        duration <= CombatMagicKind.longSeconds
            ? now.unseenSeconds <= seenSeconds : now.isDetectedByGroup
    }
}
