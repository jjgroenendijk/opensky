import Foundation
public import OpenSkyActorsInterface
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyMagicInterface

/// One shot, assembled by whichever runtime fired it. A value, because every member is
/// resolved at one moment and must not be mixed with another shot's.
nonisolated public struct ProjectileShot: Equatable, Sendable {
    public let profile: ProjectileProfile
    public let payload: ProjectilePayload
    /// False for a shot whose aim already allows for the drop, such as an NPC's.
    public var tiltsUp = true
    /// A crossbow bolt, which tilts up by the bolt settings instead of the arrow ones.
    public var isBolt = false

    public init(profile: ProjectileProfile, payload: ProjectilePayload) {
        self.profile = profile
        self.payload = payload
    }

    /// A cast spell's shot: full launch speed, straight down the aim ray.
    public static func spell(profile: ProjectileProfile, payload: SpellPayload) -> ProjectileShot {
        ProjectileShot(profile: profile, payload: .spell(payload))
    }

    /// The AMMO this shot spends, or nil when it spends none. Only an arrow
    /// ever does.
    public var consumedAmmunition: FormID? {
        guard let arrow = payload.arrow, arrow.spendsAmmunition else { return nil }
        return arrow.ammunition
    }

    /// What the profile's launch speed is multiplied by. A partial draw slows
    /// an arrow; a spell always leaves at the PROJ's own speed.
    public var speedScale: Float {
        payload.arrow?.damage.launchSpeedShare ?? 1
    }

    /// The profile a weak bow shot flies with: it falls faster.
    public var flightProfile: ProjectileProfile {
        guard let damage = payload.arrow?.damage else { return profile }
        var flight = profile
        flight.gravityFactor = damage.gravity(recordGravity: profile.gravityFactor)
        return flight
    }

    /// Whether the archery tilt-up angle applies to this shot's aim ray.
    public var usesArcheryTilt: Bool {
        payload.arrow != nil && tiltsUp
    }
}

/// What a projectile carries, and therefore what it does when it lands.
nonisolated public enum ProjectilePayload: Equatable, Sendable {
    case arrow(ArrowPayload)
    case spell(SpellPayload)
    /// Nothing of its own, as for a projectile a script places: no weapon, ammunition, or
    /// spell. The explosion of its record still works. Its shooter is its own reference.
    case bare

    /// The arrow half, or nil for anything a quiver did not fire.
    public var arrow: ArrowPayload? {
        guard case let .arrow(payload) = self else { return nil }
        return payload
    }

    /// The spell half, or nil for anything a hand did not cast.
    public var spell: SpellPayload? {
        guard case let .spell(payload) = self else { return nil }
        return payload
    }

    /// What a destructible object it strikes takes: the larger of the shot's own damage and
    /// its spell's. See docs/skyrim/scripting/papyrus-destruction.md#spell-projectiles.
    public var destructionDamage: ObjectHealthDamage {
        switch self {
        case let .arrow(arrow):
            var damage = arrow.enchantment?.destructionDamage ?? ObjectHealthDamage()
            damage.own = arrow.damage.applied
            return damage
        case let .spell(spell): return spell.destructionDamage
        case .bare: return ObjectHealthDamage()
        }
    }

    /// The payload once the UseWeapon package that shot it is over: a normal attack.
    public var afterPackage: Self {
        guard case var .arrow(arrow) = self else { return self }
        arrow.options.remove(.startsNoFight)
        return .arrow(arrow)
    }

    /// Whether a hit by this payload should make its target hostile. An arrow
    /// always; a spell only when its effects are hostile, so a healing spell
    /// cast at a follower does not start a fight.
    public var provokes: Bool {
        switch self {
        case let .arrow(arrow): arrow.options.isDisjoint(with: [.startsNoFight, .dealsNoDamage])
        case let .spell(payload): payload.isHostile
        case .bare: false
        }
    }
}

/// What an arrow carries: the damage the draw earned, the bow that fired it,
/// and the ammunition to spend and to leave standing in the target.
nonisolated public struct ArrowPayload: Equatable, Sendable {
    /// The resolved damage this shot carries. Fixed at launch: the draw is over
    /// by then, and re-deriving it at impact would let a weapon swap mid-flight
    /// change what an arrow already in the air does.
    public let damage: ArcheryDamageResult
    /// The WEAP that fired it; nil for a shot with no bow behind it.
    public let weapon: FormID?
    /// The AMMO consumed. Nil means "consume nothing", which is what the dev
    /// spawn control fires with so that a developer inspecting a trajectory
    /// does not have to keep a quiver stocked.
    public let ammunition: FormID?
    /// The bow's resolved enchantment, or nil. Fixed at launch like `damage`, and dropped
    /// there when the bow cannot pay its charge.
    public var enchantment: ItemEnchantmentProfile?
    /// False for a shot a script fires: it spends no arrow, but one still sticks.
    public var spendsAmmunition = true
    /// The stagger value and the kind of the weapon that fired it, for the hit reaction.
    public var stagger: Float = 0
    public var handType = CombatHandType.bow
    /// The firing weapon's `INAM`: the impact set the arrow's impact resolves through
    /// (docs/opensky/combat/projectiles.md#impact).
    public var impactDataSet: FormID?
    /// What a UseWeapon package changes about the hit, and the target an Always Hit shot
    /// strikes whatever it touches.
    public var options: WeaponUseOptions = []
    public var certainTarget: ReferenceKey?

    public init(
        damage: ArcheryDamageResult,
        weapon: FormID? = nil,
        ammunition: FormID? = nil,
        enchantment: ItemEnchantmentProfile? = nil
    ) {
        self.damage = damage
        self.weapon = weapon
        self.ammunition = ammunition
        self.enchantment = enchantment
    }
}
