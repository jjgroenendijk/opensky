// When an NPC fighter looks for a weapon to pick up, and which one it takes, as pure rules
// (docs/skyrim/combat/weapon-pickup.md).

public import OpenSkyFormatsESM
import simd

/// A weapon that lies near a fighter, in a container or on a dead actor too.
nonisolated public struct CombatWeaponPlace: Equatable, Sendable {
    /// Arrows on the ground near a bow.
    public struct Arrows: Equatable, Sendable {
        public let reference: ReferenceKey
        public let item: FormID
        public let point: SIMD3<Float>
        public let radius: Float

        public init(
            reference: ReferenceKey, item: FormID, point: SIMD3<Float>, radius: Float
        ) {
            self.reference = reference
            self.item = item
            self.point = point
            self.radius = radius
        }
    }

    /// The weapon itself on the ground, or what holds it.
    public let reference: ReferenceKey
    public let item: FormID
    public let point: SIMD3<Float>
    public let isOnGround: Bool
    /// Half the horizontal diagonal of the bounds of what the fighter walks to.
    public var radius: Float = 0
    public var arrows: Arrows?
    /// The charge left on a staff; nil for one that needs none.
    public var charge: Float?

    public init(
        reference: ReferenceKey, item: FormID, point: SIMD3<Float>, isOnGround: Bool
    ) {
        self.reference = reference
        self.item = item
        self.point = point
        self.isOnGround = isOnGround
    }
}

/// One of them as the fighter could use it.
nonisolated public struct CombatFoundWeapon: Equatable, Sendable {
    enum Gear: Equatable, Sendable {
        case weapon(CombatCarriedWeapon)
        case staff(CombatMagicItem)
    }

    let place: CombatWeaponPlace
    let gear: Gear

    var isMelee: Bool {
        guard case let .weapon(weapon) = gear else { return false }
        return !weapon.isRanged
    }
}

/// What decides whether a fighter may look, and how far.
nonisolated struct WeaponSearchFacts: Equatable, Sendable {
    var secondsSinceDisarm: Float = .infinity
    var holdsSomething = true
    var targetDistance: Float = 0
    var targetIsUnreachable = false
    /// How far the item in hand reaches.
    var heldReach: Float = 0

    static let disarmedSeconds: Float = 2
    static let nearTarget: Float = 384
    static let farReach: Float = 1024
    static let farSearch: Float = 2048
    static let nearSearch: Float = 768

    var isFreshlyDisarmed: Bool {
        secondsSinceDisarm < Self.disarmedSeconds
    }

    /// A near target holds back only a fighter that has something in a hand.
    var mayLook: Bool {
        isFreshlyDisarmed || !holdsSomething || targetDistance > Self.nearTarget
    }

    var greatestDistance: Float {
        let looksFar = isFreshlyDisarmed || targetIsUnreachable || heldReach > Self.farReach
            || !holdsSomething
        return looksFar ? Self.farSearch : Self.nearSearch
    }
}

nonisolated enum WeaponPickup {
    /// A weapon further than this from the fighter is skipped when it lies nearer than this to
    /// the target.
    static let targetCircle: Float = 256
    static let groundMeleeShare: Float = 0.5
    static let leastGain: Float = 1.5
    static let leastCasts: Float = 3
    /// What a weapon that scores nothing beside the one before it costs more to walk to.
    static let scoreCost: Float = 4096

    static func isInReach(
        _ point: SIMD3<Float>, of feet: SIMD3<Float>, target: SIMD3<Float>, within limit: Float
    ) -> Bool {
        let distance = simd_distance(point, feet)
        guard distance <= limit else { return false }
        return distance <= targetCircle || simd_distance(point, target) >= targetCircle
    }

    /// The score a found weapon is compared with: one on the ground for a hand-to-hand fight
    /// counts half.
    static func score(_ score: Float, of found: CombatFoundWeapon) -> Float {
        found.place.isOnGround && found.isMelee
            ? score * groundMeleeShare : score
    }

    /// Whether a staff has the charge for enough casts.
    static func hasCharge(_ charge: Float?, cost: Float) -> Bool {
        charge.map { $0 >= leastCasts * cost } ?? true
    }

    static func isWorthIt(_ score: Float, over current: Float) -> Bool {
        score > current * leastGain
    }

    /// The index of the weapon with the lowest walk plus cost. `walk` is nil for a weapon that no
    /// path reaches.
    static func chosen(scores: [Float], walk: (Int) -> Float?) -> Int? {
        var cost: Float = 0
        var last: Float?
        var best: (index: Int, sum: Float)?
        for index in scores.indices.sorted(by: { (scores[$0], $1) > (scores[$1], $0) }) {
            if let last {
                cost += (1 - scores[index] / last) * scoreCost
            }
            last = scores[index]
            guard let way = walk(index) else { continue }
            if way + cost < best?.sum ?? .infinity {
                best = (index, way + cost)
            }
        }
        return best?.index
    }
}
