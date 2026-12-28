// One arrow's hit on an actor: what it struck, and what a shield left of it.
// See docs/skyrim/combat/projectiles.md#an-arrow-on-a-shield.

import OpenSkyActorsInterface
public import OpenSkyCombatInterface
public import OpenSkyFormatsESM
import OpenSkyPhysics
import OpenSkyProgressionInterface
import simd

/// One arrow about to hurt an actor.
nonisolated public struct ArrowBlow: Equatable, Sendable {
    public var amount: Float
    public var target: ReferenceKey
    /// The archer, or the trap that shot.
    public var shooter: ReferenceKey
    public var point: SIMD3<Float>?
    /// Set when the arrow met the target's shield first.
    public var shield: ShieldStrike?

    public init(
        _ amount: Float, to target: ReferenceKey, from shooter: ReferenceKey,
        at point: SIMD3<Float>? = nil
    ) {
        self.amount = amount
        self.target = target
        self.shooter = shooter
        self.point = point
    }
}

nonisolated public struct ArrowBlowResult: Equatable, Sendable {
    /// Whether the target's health could be damaged.
    public let landed: Bool
    public let damage: MeleeDamageResult
    /// The shield turned the arrow away, which does not stop the damage.
    public var isDeflected = false

    public init(landed: Bool, damage: MeleeDamageResult) {
        self.landed = landed
        self.damage = damage
    }
}

extension CombatProjectileWorldPart {
    /// Picks the auto-aim target of a shot and applies the damage of a hit.
    struct AimAndDamage {
        let owner: CombatProjectileWorldPart
    }

    func landArrow(_ blow: ArrowBlow) -> ArrowBlowResult {
        AimAndDamage(owner: self).landArrow(blow)
    }

    func bodyStrike(on target: ReferenceKey, along line: RaySegment) -> ActorBodyStrike? {
        shared.world.bodyStrike(on: target, along: line)
    }

    func shieldBlockMaterial(of target: ReferenceKey) -> FormID? {
        shared.strikes.shieldArmor(of: target)?.details.alternateBlockMaterial
    }
}

extension CombatProjectileWorldPart.AimAndDamage {
    /// A shot no wielder fired, such as a dart trap's, takes no perks or sneak bonus.
    func landArrow(_ arrow: ArrowBlow) -> ArrowBlowResult {
        let shared = owner.shared
        // The guard is read and the deflection rolled before the hit can break either.
        let isDeflected = arrow.shield != nil && shared.perks.deflectsArrow(arrow.target)
        let weapon = shotWeapon(of: arrow.shooter)
        var blow = CombatBlow(
            attacker: arrow.shooter, weapon: weapon?.item, handType: weapon?.handType ?? .bow
        )
        blow.launchDamage = arrow.amount
        var strike = WeaponStrike.plain
        if weapon != nil {
            strike = shared.strikes.strike(blow, on: arrow.target)
            shared.strikes.reportSneakAttack(strike, ranged: true)
            shared.strikes.countCriticalStats(strike, blow: blow, on: arrow.target)
            shared.strikes.reportCriticalStrike(strike, blow: blow, on: arrow.target)
        }
        let damage = damage(of: arrow, strike: strike)
        let landed = shared.damage.applyHealthDamage(
            damage.applied, to: arrow.target, attacker: arrow.shooter, kind: .ranged,
            weapon: weapon?.item, at: arrow.point, isBlocked: damage.wasBlocked
        )
        if landed, weapon != nil {
            shared.perks.applyPerkHitSpell(blow, on: arrow.target)
        }
        if landed, damage.wasBlocked {
            noteBlock(of: arrow, damage: damage)
        }
        var result = ArrowBlowResult(landed: landed, damage: damage)
        result.isDeflected = isDeflected
        return result
    }

    /// Only a shield that is struck and held up blocks, whichever way its holder faces.
    private func damage(of arrow: ArrowBlow, strike: WeaponStrike) -> MeleeDamageResult {
        let strikes = owner.shared.strikes
        let incoming = strike.damage ?? arrow.amount
        var fraction: Float = 0
        var block: MeleeBlockKind?
        if arrow.shield != nil, case let .shield(rating) = strikes.meleeBlock(of: arrow.target) {
            block = .shield(baseArmorRating: rating)
            fraction = MeleeDamage.blockedFraction(
                attackerDamage: 0, block: .shield(baseArmorRating: rating),
                settings: owner.shared.combatSettings, blocker: strikes.blocker(arrow.target)
            ) { owner.shared.perks.blockedShare($0, of: arrow.target) }
        }
        return MeleeDamageResult(
            base: arrow.amount, incoming: incoming, blockedFraction: fraction,
            applied: strike.afterArmour(incoming) * (1 - fraction), strike: strike, block: block
        )
    }

    /// Only an actor's arrow teaches Block.
    private func noteBlock(of arrow: ArrowBlow, damage: MeleeDamageResult) {
        let world = owner.shared.world
        guard arrow.shooter == .player || world.residentActor(key: arrow.shooter) != nil
        else { return }
        let settings = owner.shared.melee?.skillUses ?? .vanilla
        _ = world.reporter.reportSkillUse(SkillUseEvent(
            actor: arrow.target, action: .blockedBlow,
            amount: settings.blocked(damage: damage.incoming - damage.applied)
        ))
    }
}
