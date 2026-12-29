// What the movement loop of a fighter asks the world for, and the distances it works with.
// See docs/skyrim/combat/movement.md.

public import OpenSkyCombatInterface
import simd

/// The ranges a fighter moves by, with the radii of both bodies added.
nonisolated struct CombatMoveDistances: Equatable, Sendable {
    /// The best range of its items: where it wants to stand.
    var reach: Float
    /// The greatest range of its items.
    var greatest: Float
    /// Both radii, which the two others already hold.
    var radii: Float
    /// The band of a fighter whose items reach further than `rangedDistance`.
    var band: CombatRangedBand?

    /// A greatest range beyond this, less the radii, makes the movement ranged.
    static let rangedDistance: Float = 1024
    /// The share of a melee weapon's reach that is its best range.
    static let bestShare: Float = 0.75

    init(reach: Float, greatest: Float, radii: Float, band: CombatRangedBand? = nil) {
        self.reach = reach
        self.greatest = greatest
        self.radii = radii
        self.band = band
    }

    /// The distances of a melee weapon that strikes `weaponReach` far.
    static func melee(weaponReach: Float, radii: Float) -> Self {
        Self(
            reach: bestShare * weaponReach + radii, greatest: weaponReach + radii, radii: radii
        )
    }

    var isRanged: Bool {
        greatest - radii > Self.rangedDistance && band != nil
    }
}

/// The distances an archer or a mage moves between, with the radii added
/// (docs/skyrim/combat/ranged-movement.md#the-loop).
nonisolated struct CombatRangedBand: Equatable, Sendable {
    var low: Float
    var high: Float

    static let belowLow: Float = 256
    static let aboveHigh: Float = 512

    func holds(_ distance: Float, greatest: Float) -> Bool {
        distance >= max(low - Self.belowLow, 0)
            && distance <= min(high + Self.aboveHigh, greatest)
    }
}

/// One move the loop asks for. The world part starts it, or refuses it.
nonisolated struct CombatMoveOrder: Equatable, Sendable {
    enum Kind: String, Equatable, Sendable {
        case advance, reposition, surround, distantCircle, fallBackToRanged
        case circle, fallBack, backOff
        case stalk, flank, chase, flankDistant, watch
        case toRange, strafe, stepAside, searchPath, goToAlly
        case toCover, leaveCover
    }

    enum Way: Equatable, Sendable {
        /// A walk straight over the navmesh to the first point that passes its tests. At a
        /// wall the walk ends short of it, while `leastLength` is left; nil needs the whole
        /// line.
        case straight([SIMD3<Float>], leastLength: Float?)
        /// A path to a free place this far from the target.
        case place(distance: Float)
        /// A path to a point.
        case path(SIMD3<Float>)
        /// Paths round the target, tried in order, each to a place that is booked.
        case round([CombatFlankPath])
        /// A path to the first navmesh spot the search accepts.
        case spot(CombatSpotSearch)
        /// No walk: the fighter stands.
        case stand
    }

    var kind: Kind
    var way: Way
    var pace: CombatPace?
    /// The pace follows the distance to the target.
    var pacesByDistance = false
    /// The goal must see the target, when the fighter sees it now.
    var needsSight = false
    /// The place at the goal must be free, and is booked.
    var booksGoal = false
    /// The move under way asks for a new path.
    var asksAgain = false

    init(_ kind: Kind, _ way: Way, pace: CombatPace? = nil) {
        self.kind = kind
        self.way = way
        self.pace = pace
    }
}

/// A search over the navmesh for the first spot that fits.
nonisolated public struct CombatSpotSearch: Equatable, Sendable {
    /// No spot lies nearer to the target than this, and the way there costs `zoneCost`.
    public var leastDistance: Float
    /// Nil closes the ground round the target for the way.
    public var zoneCost: Float?
    /// The spot lies on the other side of the target than `awayFrom`.
    public var awayFrom: SIMD3<Float>?
    public var target: SIMD3<Float>
    /// The way keeps within this distance from its start.
    public var searchLimit: Float?
    /// The ground the way keeps to.
    public var area: CombatWalk.Zone?
    /// The spot needs a clear shot at the target, from at most this far.
    public var shotRange: Float?

    public init(
        leastDistance: Float, target: SIMD3<Float>, awayFrom: SIMD3<Float>? = nil,
        searchLimit: Float? = nil, shotRange: Float? = nil, zoneCost: Float? = nil
    ) {
        self.zoneCost = zoneCost
        self.leastDistance = leastDistance
        self.target = target
        self.awayFrom = awayFrom
        self.searchLimit = searchLimit
        self.shotRange = shotRange
    }

    /// A walk to `goal` by the rules of this search.
    public func walk(to goal: SIMD3<Float>, pace: CombatPace? = nil) -> CombatWalk {
        var walk = CombatWalk(to: goal, pace: pace)
        walk.avoids = [
            zoneCost.map { .init(centre: target, radius: leastDistance, cost: $0) }
                ?? .closed(round: target, radius: leastDistance)
        ]
        walk.searchLimit = searchLimit
        return walk
    }

    /// Whether a spot passes every rule but the shot.
    public func accepts(_ spot: SIMD3<Float>) -> Bool {
        let offset = SIMD2(spot.x - target.x, spot.y - target.y)
        let distance = simd_length(offset)
        guard distance > leastDistance else { return false }
        if let shotRange, distance > shotRange {
            return false
        }
        guard let awayFrom else { return true }
        return simd_dot(offset, SIMD2(awayFrom.x - target.x, awayFrom.y - target.y)) < 0
    }
}

/// What the loop wants in one step.
nonisolated struct CombatMoveStep: Equatable, Sendable {
    var order: CombatMoveOrder?
    /// The walk under way ends.
    var stops = false
    /// A new pace for the walk under way.
    var pace: CombatPace?
    /// The fighter books the place where it stands.
    var booksHere = false
    /// The place it holds is given back.
    var freesPlace = false
    /// The advance has failed: the distance a weapon must reach past.
    var failedAdvance: Float?
}
