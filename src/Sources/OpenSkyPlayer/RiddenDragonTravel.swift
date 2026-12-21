// A world-map fast travel while riding a dragon: the dragon's flight package circles a
// point that moves to the marker. See docs/skyrim/world/dragon-riding.md.

public import OpenSkyFormatsCore
import simd

/// What a fast-travel step reads from the world.
nonisolated public struct RiddenTravelReads: Equatable, Sendable {
    public var player: SIMD3<Float>
    /// The fixed marker the point waits at before the flight; nil when it is not known.
    public var waitMarker: SIMD3<Float>?
    /// References still queued to load.
    public var queuedLoads: Int

    public init(player: SIMD3<Float>, waitMarker: SIMD3<Float>?, queuedLoads: Int) {
        self.player = player
        self.waitMarker = waitMarker
        self.queuedLoads = queuedLoads
    }
}

/// One flight to a map marker, from the order to the arrival.
nonisolated public struct RiddenDragonTravel: Equatable, Sendable {
    public enum Stage: String, Equatable, Sendable {
        /// The point waits at the marker until the player comes close.
        case waiting
        case flying
        /// The point got too far ahead of the player.
        case recovering
    }

    /// The fixed marker the point waits at: Skyrim.esm `00039102`.
    public static let waitMarker: UInt32 = 0x0003_9102
    /// The trip starts at once when the player is this close to the point, flat.
    static let startLeeway: Float = 64
    /// The waiting point starts the flight when the player is this close, flat.
    static let startDistance: Float = 700
    /// The wait marker's height above the player.
    static let waitHeight: Float = 1000
    /// Units per second the point moves at with no loading factor.
    static let pointSpeed: Float = 700
    /// The most the point moves in one frame, and the farthest it may lead the player.
    static let maximumLead: Float = 6144
    /// The trip ends when the point is this close to the destination, flat.
    static let arrivalRadius: Float = 512
    /// The loading factor counts at most this many queued references.
    static let loadQueueCap = 250

    public let destination: SIMD3<Float>
    public private(set) var point: SIMD3<Float>
    public private(set) var stage: Stage
    /// The order resets the mount's AI; its first step does that.
    private var ordered = true

    /// The order, from `home`, the point the dragon circles.
    init(destination: SIMD3<Float>, home: SIMD3<Float>, reads: RiddenTravelReads) {
        self.destination = destination
        if Self.flatDistance(reads.player, home) <= Self.startLeeway {
            point = home
            stage = .flying
        } else {
            var marker = reads.waitMarker ?? reads.player
            marker.z = reads.player.z + Self.waitHeight
            point = marker
            stage = .waiting
        }
    }

    /// The factor the point's speed is multiplied by: 1.5 with nothing to load, less
    /// while references queue.
    static func loadingFactor(queued: Int) -> Float {
        guard queued > 0 else { return 1.5 }
        let count = Float(min(queued, loadQueueCap))
        return 0.25 + 0.75 * (Float(loadQueueCap) - count) / Float(loadQueueCap)
    }

    /// What one step of the trip did.
    enum StepResult: Equatable {
        case going
        /// The mount's AI was reset: the flight started, or the point ran too far ahead.
        case resetAI
        case arrived
    }

    mutating func step(deltaTime: Float, reads: RiddenTravelReads) -> StepResult {
        if ordered {
            ordered = false
            return .resetAI
        }
        switch stage {
        case .waiting:
            guard Self.flatDistance(reads.player, point) <= Self.startDistance else {
                return .going
            }
            stage = .flying
            return .resetAI
        case .recovering:
            // The goal is the player; with the trip under way the point snaps to it.
            point = SIMD3(reads.player.x, reads.player.y, point.z)
            if Self.flatDistance(reads.player, point) <= Self.startDistance {
                stage = .flying
            }
            return .going
        case .flying:
            let flat = SIMD2(destination.x - point.x, destination.y - point.y)
            let left = simd_length(flat)
            let move = min(
                Self.pointSpeed * deltaTime * Self.loadingFactor(queued: reads.queuedLoads),
                Self.maximumLead, left
            )
            if left > 0.001 {
                let moved = SIMD2(point.x, point.y) + flat / left * move
                point = SIMD3(moved, point.z)
            }
            if Self.flatDistance(point, destination) <= Self.arrivalRadius {
                point = destination
                return .arrived
            }
            if Self.flatDistance(point, reads.player) > Self.maximumLead {
                stage = .recovering
                point.z = reads.player.z + Self.waitHeight
                return .resetAI
            }
            return .going
        }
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
    public static let destinationReached: FourCC = "FMDR"
}
