@testable public import OpenSkyActorsInterface
@testable public import OpenSkyBehavior
@testable public import OpenSkyCombat
@testable public import OpenSkyCombatInterface
@testable public import OpenSkyFormatsESM
@testable public import OpenSkyMagicInterface
@testable public import OpenSkyPhysics
@testable public import OpenSkyProgressionInterface
import simd

/// A `MeleeCombatWorld` that records rather than acts, so the runtime can be
/// driven with no renderer, no window, and no game data.
@MainActor
public final class FakeMeleeWorld: MeleeCombatWorld {
    public var attacker = MeleeAttacker(key: .generated(0), feet: SIMD3<Float>(), facing: 0)
    public var targets: [MeleeTarget] = []
    public var blocks: [ReferenceKey: MeleeBlockKind] = [:]
    /// The fortify multiplier the runtime asks for. 1 is what the
    /// formula reduces to for a character with no fortify effect.
    public var attackMultiplier: Float = 1
    /// The player's stamina; nil pays for everything without counting.
    public var stamina: Float?
    public private(set) var staminaPaid: [Float] = []
    /// The AACT action of each kill move asked for, in order.
    public private(set) var killMoveActions: [String] = []
    public var ownsPowerBash = false
    /// Whether the attacker's perks make a swing hit every actor it reaches.
    public var sweeps = false
    public var shieldRating: Float?
    /// Targets behind a wall.
    public var shielded: Set<ReferenceKey> = []
    /// The race attack data by start event.
    public var attacks: [String: RaceAttack.Properties] = [:]

    /// Skill uses the runtime reported, recorded rather than
    /// converted.
    public private(set) var skillUses: [SkillUseEvent] = []

    /// Each hit the runtime asked to carry the weapon's poison.
    public private(set) var poisonHits: [WeaponPoisonHit] = []

    /// What each target blocks with.
    public var blockGear = MeleeBlockGear(wearsShield: false)

    public init() {}

    public func meleeBlockGear(of _: ReferenceKey) -> MeleeBlockGear {
        blockGear
    }

    public func applyWeaponPoison(_ hit: WeaponPoisonHit) {
        poisonHits.append(hit)
    }

    @discardableResult
    public func reportSkillUse(_ use: SkillUseEvent) -> Float {
        skillUses.append(use)
        return 0
    }

    public private(set) var damage: [ReferenceKey: Float] = [:]
    public private(set) var raised: [String] = []
    public var playsKillMoves = false
    /// The predicted hit of each swing weighed for a kill move, by target.
    public private(set) var killMoveDamage: [ReferenceKey: Float] = [:]
    public private(set) var raisedOnTarget: [ReferenceKey: [String]] = [:]
    public private(set) var variables: [String: BehaviorVariableValue] = [:]
    public private(set) var impacts: [ResolvedMeleeImpact] = []
    /// Enchanted hits the runtime handed out, recorded rather than
    /// applied: what the melee suites need is that the swing reached the seam with
    /// the struck target and the contact point, and `EnchantmentRuntimeTests` asks
    /// what applying one does against a real effect runtime.
    public private(set) var enchantedHits: [WeaponEnchantmentHit] = []
    /// Variable names written before the first event of the session was
    /// raised, so a test can pin the write-then-raise order.
    public private(set) var writesBeforeFirstRaise: Set<String> = []

    public var meleeAttacker: MeleeAttacker {
        attacker
    }

    public func meleeTargets() -> [MeleeTarget] {
        targets
    }

    public var meleeView: (origin: SIMD3<Float>, direction: SIMD3<Float>)? =
        (SIMD3(0, 0, 112), SIMD3(1, 0, 0))
    public var ghosts: Set<ReferenceKey> = []
    /// The object each swing at a surface strikes.
    public var struckObject: ReferenceKey?
    public private(set) var surfaceSwings: [SurfaceSwing] = []
    /// The attackers whose grips a swing noted, in order.
    public private(set) var notedGrips: [ReferenceKey] = []
    public private(set) var objectDamage: [ReferenceKey: Float] = [:]

    public func noteGrips(of attacker: ReferenceKey) {
        notedGrips.append(attacker)
    }

    public func strikeSurface(_ swing: SurfaceSwing) -> ReferenceKey? {
        surfaceSwings.append(swing)
        return struckObject
    }

    public func isGhost(_ key: ReferenceKey) -> Bool {
        ghosts.contains(key)
    }

    public func damageMeleeDestructible(_ object: ReferenceKey, amount: Float) {
        objectDamage[object, default: 0] += amount
    }

    public func meleeSweeps(_: CombatBlow) -> Bool {
        sweeps
    }

    public func meleeBlock(of target: ReferenceKey) -> MeleeBlockKind? {
        blocks[target]
    }

    public func meleeAttackMultiplier(handType: CombatHandType) -> Float {
        attackMultiplier
    }

    @discardableResult
    public func applyWeaponEnchantment(_ hit: WeaponEnchantmentHit) -> WeaponEnchantmentReport? {
        enchantedHits.append(hit)
        return WeaponEnchantmentReport(
            name: hit.profile.name,
            charge: hit.profile.fullCharge,
            didFire: true,
            entryCount: hit.profile.entries.count,
            storedCount: 0,
            adjustments: []
        )
    }

    @discardableResult
    public func applyMeleeDamage(_ amount: Float, to target: ReferenceKey) -> Bool {
        damage[target, default: 0] += amount
        return true
    }

    public func playMeleeImpact(_ impact: ResolvedMeleeImpact, at position: SIMD3<Float>) {
        impacts.append(impact)
    }

    public func startMeleeKillMove(on target: ReferenceKey, damage: Float, action: String) -> Bool {
        killMoveDamage[target] = damage
        killMoveActions.append(action)
        return playsKillMoves
    }

    @discardableResult
    public func raiseCombatEvent(_ name: String, on target: ReferenceKey?) -> Bool {
        guard let target else {
            raised.append(name)
            return true
        }
        raisedOnTarget[target, default: []].append(name)
        return true
    }

    /// What the graph did with the last equip or unequip, and with any other event.
    public var drawClip = WeaponDrawClip.playing
    public var tookEvents: [String: Bool] = [:]

    public func meleeDrawClip(after _: String) -> WeaponDrawClip {
        drawClip
    }

    public func meleeGraphTook(_ event: String) -> Bool? {
        tookEvents[event]
    }

    public func payMeleeStamina(_ cost: Float) -> Bool {
        if let current = stamina {
            guard current >= 1 else { return false }
            stamina = current - cost
        }
        staminaPaid.append(cost)
        return true
    }

    public func meleeHasClearLine(to target: MeleeTarget) -> Bool {
        !shielded.contains(target.key)
    }

    public func meleeAttackData(event: String) -> RaceAttack.Properties? {
        attacks[event]
    }

    public func canPowerBash() -> Bool {
        ownsPowerBash
    }

    public func meleeBashSource() -> (blockSkill: Float, shieldRating: Float?) {
        (50, shieldRating)
    }

    public func writeCombatVariable(_ value: BehaviorVariableValue, named name: String) {
        variables[name] = value
        if raised.isEmpty, raisedOnTarget.isEmpty {
            writesBeforeFirstRaise.insert(name)
        }
    }
}
