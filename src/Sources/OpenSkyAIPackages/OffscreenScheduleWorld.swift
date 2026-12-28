// What the off-screen schedule reads from the session and writes to it.

public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyWorldInterface
import OpenSkyWorldState

/// A persistent actor with packages and the place it stands now.
nonisolated public struct OffscreenActor: Equatable, Sendable {
    public let key: ReferenceKey
    public let base: FormID
    public var place: OffscreenPlace
    /// The quest whose alias gave the actor its present package.
    public var aliasQuest: FormID?

    public init(key: ReferenceKey, base: FormID, place: OffscreenPlace) {
        self.key = key
        self.base = base
        self.place = place
    }
}

/// A reference a procedure acts on, loaded or not.
nonisolated public struct OffscreenTarget: Equatable, Sendable {
    /// Its `reference` says what kind of thing it is.
    public let place: OffscreenPlace
    public var isDead = false
    /// Deleted or disabled.
    public var isGone = false

    public init(place: OffscreenPlace, isDead: Bool = false, isGone: Bool = false) {
        self.place = place
        self.isDead = isDead
        self.isGone = isGone
    }
}

/// One marker of a patrol and the seconds the actor waits there.
nonisolated public struct OffscreenPatrolStop: Equatable, Sendable {
    public let place: OffscreenPlace
    public let seconds: Float

    public init(place: OffscreenPlace, seconds: Float = 0) {
        self.place = place
        self.seconds = seconds
    }
}

/// What one actor's last update did, for `state packages`.
nonisolated public struct OffscreenStep: Equatable, Sendable {
    public enum Kind: String, Sendable {
        /// Stands where it is.
        case stays
        /// Put straight at a place.
        case placed
        /// On its way along a path.
        case walks
        /// On a straight leg through the air.
        case flies
    }

    public let kind: Kind
    public let package: FormID?
    /// Where the actor stands after the update.
    public let place: OffscreenPlace?
    public let gameSeconds: Double

    /// Such as `placed package 00000102 in exterior(40, -24) RiftenWorld at 10.5`.
    public var readout: String {
        let hour = gameSeconds.truncatingRemainder(dividingBy: 86400) / 3600
        let package = package.map { "package \($0) " } ?? "no package "
        let place = place.map { "in \($0.location) \($0.worldspace ?? "interior") " } ?? ""
        return "\(kind.rawValue) \(package)\(place)at \((hour * 100).rounded() / 100)"
    }
}

@MainActor
public protocol OffscreenScheduleWorld: PackageWorld {
    /// Every living, enabled persistent actor with packages, and where it stands now.
    func offscreenActors() -> [OffscreenActor]
    /// A living, enabled actor outside that list whose cell just loaded, or nil.
    func offscreenArrival(_ actor: ReferenceKey) -> OffscreenActor?
    /// The place a package location names for an actor that is not loaded, or nil.
    func offscreenPlace(of location: Package.Location, actor: OffscreenActor) -> OffscreenPlace?
    /// A reference and where it stands now. Nil when OpenSky cannot find it.
    func offscreenTarget(_ reference: ReferenceKey) -> OffscreenTarget?
    /// The markers a patrol walks, from its start along the linked references.
    func offscreenPatrol(
        from start: Package.Target, actor: OffscreenActor
    ) -> [OffscreenPatrolStop]
    /// The path from where the actor stands, through doors it may pass. Nil without a route.
    func offscreenPath(of actor: OffscreenActor, to goal: OffscreenPlace) -> [OffscreenPathPoint]?
    /// Whether the navmesh still joins each of `points` to the one before it.
    func offscreenPathConnects(_ points: [OffscreenPathPoint], of actor: OffscreenActor) -> Bool
    /// Whether a navmesh covers `place`.
    func hasOffscreenNavmesh(at place: OffscreenPlace) -> Bool
    /// The plain speed of the actor's race, in units a second.
    func offscreenSpeed(of actor: OffscreenActor, runs: Bool) -> Float
    /// The plain speed of the race in flight; nil for an actor that may not fly.
    func offscreenFlightSpeed(of actor: OffscreenActor, runs: Bool) -> Float?
    /// Runs the script parts of a line, with no sound.
    func sayOffscreen(_ topic: FormID, speaker: ReferenceKey)
    /// True when the cell of `place` is loaded now.
    func isLoaded(_ place: OffscreenPlace) -> Bool
    func placeOffscreenActor(_ actor: ReferenceKey, at place: OffscreenPlace)
    /// Ends the walk of an actor whose cell is no longer loaded. Returns where it was, or nil
    /// when it did not walk.
    func haltDeparted(_ actor: ReferenceKey) -> SIMD3<Float>?
    /// Drops the pose an actor held before it left, now that its cell is loaded again.
    func standArrived(_ actor: ReferenceKey)
    /// True while a loading screen covers the world.
    var isWorldCovered: Bool { get }
    /// The game's `TimeScale` now.
    var offscreenTimescale: Float { get }
    /// A reading of milliseconds spent since the call, for the frame budget.
    func offscreenStopwatch() -> () -> Double
    /// Brings back each dead persistent actor whose respawn time passed.
    func respawnOffscreenActors(gameSeconds: Double)
    /// Walks each loaded actor on along the path it has, with no collision.
    func skipLoadedWalks(seconds: Float)
    /// Ends the walk of a loaded actor and puts it on the navmesh, at a random point of
    /// `spread` or at the nearest one, clear of the others. False when it finds no point.
    func placeOnNavmesh(
        _ actor: ReferenceKey, spread: NavigationSpread?, heading: Float?
    ) -> Bool
    /// An actor reached the player in a rest, which ends the rest.
    func stopPlayerRest()
    /// The process level of an actor no loaded cell holds: Middle-low or Low.
    func offscreenLevel(of actor: OffscreenActor) -> AIProcessLevel
}

extension OffscreenScheduleWorld {
    public var isWorldCovered: Bool {
        false
    }

    public var offscreenTimescale: Float {
        GameClock.defaultTimescale
    }

    /// A session without a clock never runs over its budget.
    public func offscreenStopwatch() -> () -> Double {
        { 0 }
    }
}
