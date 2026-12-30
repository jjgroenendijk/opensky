// The travel point of a ridden dragon, the one order that waits for it, and the flight
// mark. Pure. See docs/skyrim/world/dragon-riding.md#waiting-orders-and-the-travel-point.

public import OpenSkyFormatsCore
public import OpenSkyWorldInterface
import simd

/// What a step of the travel point reads from the world.
nonisolated public struct RiddenTravelReads: Equatable, Sendable {
    public var player: SIMD3<Float>
    /// References still queued to load.
    public var queuedLoads: Int
    /// Some loading work runs, queued or not.
    public var isLoading: Bool
    /// The dragon's health is below its race's injured share.
    public var isInjured: Bool
    /// The worldspace is in `DLC2TameDragonFastFlyingWorldspaces`.
    public var isFastWorldspace = false
    public var isPlayerCellLoaded = true

    public init(player: SIMD3<Float>, queuedLoads: Int, isInjured: Bool) {
        self.player = player
        self.queuedLoads = queuedLoads
        isLoading = queuedLoads > 0
        self.isInjured = isInjured
    }

    /// The speed of a dragon whose travel point is pinned to the player.
    var speedCap: Float {
        isFastWorldspace ? RiddenDragonTravel.fastWorldspaceSpeed
            : RiddenDragonTravel.pointSpeed * loadingFactor
    }

    var loadingFactor: Float {
        RiddenDragonTravel.loadingFactor(queued: queuedLoads, isLoading: isLoading)
    }
}

/// Where the travel point goes while no order waits.
nonisolated enum RiddenTravelGoal: Equatable, Sendable {
    /// Onto the player at once.
    case pinned
    /// Toward a place, at the point's own speed.
    case toward(SIMD3<Float>)
}

nonisolated public struct RiddenDragonTravel: Equatable, Sendable {
    /// A flight waits only when the player is this far from the point or farther, flat.
    static let flightLeeway: Float = 64
    /// A waiting order is carried out when the player is closer than this, flat.
    static let carryOutDistance: Float = 700
    /// The patrol marker's height above the player.
    static let patrolHeight: Float = 1000
    /// Units per second the point moves at with no loading factor.
    static let pointSpeed: Float = 700
    /// The farthest the point moves in one step.
    static let maximumMove: Float = 6144
    static let fastWorldspaceSpeed: Float = 1400
    /// Below this sine of the pitch a capped dragon gains no speed.
    static let steepClimb: Float = 0.25
    /// Farther than this from the point, flat, the game orders the dragon back.
    static let returnDistance: Float = 6144
    /// A flight ends when the point is this close to its centre, flat.
    static let arrivalRadius: Float = 512
    /// The loading factor counts at most this many queued references.
    static let loadQueueCap = 250

    public private(set) var point: SIMD3<Float>
    /// Where the dragon flies while an order waits.
    public private(set) var patrolMarker: SIMD3<Float>
    public private(set) var waiting: RiddenDragonOrder?
    public private(set) var isFlightMarked = false
    private var playerCell: CellCoordinate?

    init(at player: SIMD3<Float>) {
        point = player
        patrolMarker = player
    }

    /// The factor the point's speed is multiplied by: 1.5 with nothing to load, 1 while other
    /// work loads, less while references queue.
    static func loadingFactor(queued: Int, isLoading: Bool) -> Float {
        guard isLoading else { return 1.5 }
        let count = Float(min(queued, loadQueueCap))
        return 0.25 + 0.75 * (Float(loadQueueCap) - count) / Float(loadQueueCap)
    }

    /// The speed of a dragon under a cap. A steep one gets a share of what it wants above it.
    static func speed(wanted: Float, cap: Float, pitch: Float) -> Float {
        let steepness = abs(sin(pitch))
        guard wanted > cap, steepness > steepClimb else { return min(wanted, cap) }
        return cap + (wanted - cap) * steepness
    }

    /// The point sits on the player, whether or not an order waits.
    func isHeldOnPlayer(_ reads: RiddenTravelReads) -> Bool {
        isFlightMarked || reads.isInjured || reads.isFastWorldspace
    }

    /// Gives an order. It replaces the one that waits; a flight close to the point starts at once.
    mutating func give(_ order: RiddenDragonOrder, player: SIMD3<Float>) {
        if order == .flight, Self.flatDistance(player, point) < Self.flightLeeway {
            waiting = nil
            isFlightMarked = true
            return
        }
        waiting = order
        patrolMarker = SIMD3(point.x, point.y, player.z + Self.patrolHeight)
    }

    /// Tests the order against the point of the step before, and then moves the point: toward the
    /// player while an order waits, else to `goal`.
    /// - Returns: the order that is carried out now.
    mutating func step(
        deltaTime: Float, reads: RiddenTravelReads, goal: RiddenTravelGoal
    ) -> RiddenDragonOrder? {
        let cell = CellCoordinate(containing: reads.player)
        let entersUnloadedCell = cell != playerCell && !reads.isPlayerCellLoaded
        playerCell = cell
        let carriedOut = carryOut(player: reads.player)
        let speed = Self.pointSpeed * reads.loadingFactor
        let move = min(speed * deltaTime, Self.maximumMove)
        switch waiting == nil ? goal : .toward(reads.player) {
        case _ where isHeldOnPlayer(reads) || entersUnloadedCell: point = reads.player
        case .pinned: point = reads.player
        case let .toward(place):
            advance(toward: place, by: move)
            point.z = place.z
        }
        return carriedOut
    }

    /// The order that waits, when the player is close to the point.
    private mutating func carryOut(player: SIMD3<Float>) -> RiddenDragonOrder? {
        guard let order = waiting, Self.flatDistance(player, point) < Self.carryOutDistance
        else { return nil }
        waiting = nil
        if order == .flight {
            isFlightMarked = true
        }
        return order
    }

    /// Moves the point flat; within one move it lands on `place`.
    private mutating func advance(toward place: SIMD3<Float>, by move: Float) {
        let offset = SIMD2(place.x - point.x, place.y - point.y)
        let left = simd_length(offset)
        if move >= left {
            point = place
        } else {
            point += SIMD3(offset / left * move, 0)
        }
    }

    /// An attack on a new target: it leaves a land order that waits.
    mutating func clearFlight() {
        isFlightMarked = false
        if waiting == .flight {
            waiting = nil
        }
    }

    mutating func clear() {
        waiting = nil
        isFlightMarked = false
    }

    /// Ends the flight once the point is at `centre`.
    mutating func endFlight(at centre: SIMD3<Float>) {
        guard waiting == nil, Self.flatDistance(point, centre) <= Self.arrivalRadius else { return }
        isFlightMarked = false
    }

    /// The state of a loaded save. The point starts at the player's place again.
    mutating func restore(waiting order: RiddenDragonOrder?, isFlightMarked marked: Bool) {
        waiting = order
        isFlightMarked = marked
        patrolMarker = point + SIMD3(0, 0, Self.patrolHeight)
    }

    static func flatDistance(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Float {
        simd_distance(SIMD2(a.x, a.y), SIMD2(b.x, b.y))
    }
}

/// The ridden dragon's order lines, as `DIAL` subtype codes.
nonisolated public enum RiddenDragonLine: Sendable {
    public static let land: FourCC = "FMLX"
    public static let cancelLand: FourCC = "FMXL"
    public static let acceptTarget: FourCC = "FMAT"
    public static let rejectTarget: FourCC = "FMRT"
    public static let noTarget: FourCC = "FMNT"
}
