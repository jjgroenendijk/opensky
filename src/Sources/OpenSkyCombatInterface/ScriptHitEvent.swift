// One landed blow as script code sees it: the seven `OnHit` parameters from the
// Creation Kit wiki. The runtime that resolved the hit fills it, because only it
// knows the bash flag and the weapon. The reporting method has a do-nothing
// default, so test fakes opt in; it returns the queued-event count so a test can
// check delivery. See docs/skyrim/combat/loop.md.

import Foundation
public import OpenSkyFormatsESM

/// One blow, as `OnHit(ObjectReference akAggressor, Form akSource, Projectile
/// akProjectile, bool abPowerAttack, bool abSneakAttack, bool abBashAttack,
/// bool abHitBlocked)` spells it
/// (<https://www.creationkit.com/index.php?title=OnHit_-_ObjectReference>).
nonisolated public struct ScriptHitEvent: Equatable, Sendable {
    /// What was hit. Not necessarily an actor: the event is declared on
    /// `ObjectReference`, so a scripted crate takes it too.
    public let target: ReferenceKey
    /// Who swung or fired.
    public let aggressor: ReferenceKey
    /// The WEAP, SPEL, EXPL, INGR, ALCH or ENCH behind the hit, or nil where
    /// the path names none — an unarmed blow, above all.
    public let source: FormID?
    /// The spell, the scroll, or the staff enchantment behind a hit of magic. `source` is nil
    /// then, unless the `PROJ` has a default weapon.
    public var magicSource: ReferenceKey?
    /// The PROJ that struck, or nil for a melee hit. `scriptProjectile` is what scripts see.
    public let projectile: FormID?
    public let isPowerAttack: Bool
    public let isSneakAttack: Bool
    public let isBashAttack: Bool
    public let isBlocked: Bool
    /// Health damage the blow did, for the engine's own readers such as the death push
    /// and the hit line threshold. Scripts never see it; 0 where the path does not know.
    public let damage: Float
    /// A blow from a weapon with flags-2 `0x1000`: the target reports no assault.
    public var isNonHostile = false
    /// Nobody is known to have struck: an object fired the shot, such as a trap
    /// (docs/skyrim/physics/traps.md#the-aggressor-of-a-traps-hit). Scripts see no aggressor.
    public var isFromNobody = false
    /// A UseWeapon package made the attack with "Allow Combat Start on hit?" off: no crime
    /// and no reaction (docs/skyrim/ai/use-weapon-procedure.md#the-target).
    public var startsNoFight = false
    /// The hit of an explosion, which no weapon in a hand made.
    public var isBlast = false
    /// False for a hit the fight hears of but scripts do not, such as the second actor that a
    /// cone meets.
    public var tellsScripts = true

    public init(
        target: ReferenceKey,
        aggressor: ReferenceKey,
        source: FormID? = nil,
        projectile: FormID? = nil,
        isPowerAttack: Bool = false,
        isSneakAttack: Bool = false,
        isBashAttack: Bool = false,
        isBlocked: Bool = false,
        damage: Float = 0
    ) {
        self.target = target
        self.aggressor = aggressor
        self.source = source
        self.projectile = projectile
        self.isPowerAttack = isPowerAttack
        self.isSneakAttack = isSneakAttack
        self.isBashAttack = isBashAttack
        self.isBlocked = isBlocked
        self.damage = damage
    }

    /// `akAggressor`: an actor, or nobody for a shot that an object fired.
    public var scriptAggressor: ReferenceKey? {
        isFromNobody ? nil : aggressor
    }

    /// `akProjectile`: None for an arrow that struck an actor, the only ranged weapon hit here.
    public var scriptProjectile: FormID? {
        delivery == .ranged && !isBlast ? nil : projectile
    }

    /// How the blow arrived: magic names its source, a projectile without one is a spell, any other
    /// projectile an arrow or bolt, and no projectile a swing.
    public var delivery: CombatHitDelivery {
        guard magicSource == nil else { return .spell }
        guard projectile != nil else { return .melee }
        return source == nil ? .spell : .ranged
    }
}

/// How a landed blow arrived.
nonisolated public enum CombatHitDelivery: Equatable, Sendable {
    case melee
    case ranged
    case spell
}

/// How a combat runtime tells the script layer that a blow landed.
@MainActor
public protocol ScriptHitReporting: AnyObject {
    /// Delivers one landed blow to the scripts attached to its target.
    ///
    /// - Returns: how many `OnHit` events were queued. Zero is the ordinary
    ///   answer for an unscripted target and for a session with no VM, and is
    ///   never an error.
    @discardableResult
    func reportScriptHit(_ hit: ScriptHitEvent) -> Int
}

nonisolated extension ScriptHitReporting {
    /// A world with no script layer behind it reports nothing, which is what
    /// every acceptance fake wants and what a synthetic scene genuinely is.
    @discardableResult
    public func reportScriptHit(_ hit: ScriptHitEvent) -> Int {
        0
    }
}
