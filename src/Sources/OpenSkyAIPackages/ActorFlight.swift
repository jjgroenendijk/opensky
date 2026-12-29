// The flight of an actor that is not in combat, such as an NPC criminal that a guard answers.
// See docs/skyrim/combat/fleeing.md#outside-a-fight and
// docs/skyrim/crime/reports.md#npc-criminals.

public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyWorldInterface
import simd

/// A load door near a fleeing actor.
nonisolated public struct FlightDoor: Equatable, Sendable {
    /// Where an actor stands to use the door.
    public let point: SIMD3<Float>
    /// Where the door puts whoever uses it.
    public let arrival: SIMD3<Float>
    public let space: NavigationTargetSpace
    /// The actor's race opens doors, and the door is unlocked or the actor has its key.
    public let isUsable: Bool

    public init(
        point: SIMD3<Float>, arrival: SIMD3<Float>, space: NavigationTargetSpace, isUsable: Bool
    ) {
        self.point = point
        self.arrival = arrival
        self.space = space
        self.isUsable = isUsable
    }
}

/// How a fleeing actor perceives one of its threats now.
nonisolated public struct FlightThreatSense: Equatable, Sendable {
    public let feet: SIMD3<Float>
    public let isDetected: Bool

    public init(feet: SIMD3<Float>, isDetected: Bool) {
        self.feet = feet
        self.isDetected = isDetected
    }
}

/// `fFleeDistanceExterior` and `fFleeDistanceInterior`.
nonisolated public struct FlightDistances: Equatable, Sendable {
    public var exterior: Float = 5000
    public var interior: Float = 3000

    public static let vanilla = FlightDistances()

    public init() {}

    /// How near a foe makes the actor run again.
    func tooNear(isIndoors: Bool) -> Float {
        isIndoors ? interior : exterior
    }

    public static func resolve(store: GameSettingStore) -> Self {
        var distances = vanilla
        store.read("fFleeDistanceExterior", into: &distances, \.exterior)
        store.read("fFleeDistanceInterior", into: &distances, \.interior)
        return distances
    }
}

/// What one update of a flight reads.
nonisolated struct FlightSenses {
    var actor: SIMD3<Float>
    var isIndoors: Bool
    var isHostileToPlayer: Bool
    /// The threats that are alive and enabled.
    var threats: [ReferenceKey: FlightThreatSense]
}

nonisolated enum FlightStep: Equatable {
    case none
    /// Look for a load door first; without one, run away from every threat.
    case run(from: SIMD3<Float>, looksForDoor: Bool)
    case end
}

nonisolated struct ActorFlight: Equatable {
    static let doorReach: Float = 4000
    static let doorSearchSeconds: Float = 20
    static let forgetSeconds: Float = 30
    static let standSeconds: Float = 5
    static let doorFoeDistanceOutdoors: Float = 800
    static let doorFoeDistanceIndoors: Float = 128
    /// A run without a door ends at least this far from where it starts.
    static let runDistanceOutdoors: Float = 2500
    static let runDistanceIndoors: Float = 600

    /// The seconds since the actor last detected each threat.
    private(set) var threats: [ReferenceKey: Float]
    /// Seconds since the last look for a door. Nil before the first.
    private var sinceDoorSearch: Float?
    private var stoodSeconds: Float = 0
    /// It runs to a load door now.
    private(set) var headsForDoor = false
    private(set) var isRunning = false

    static func runDistance(isIndoors: Bool) -> Float {
        isIndoors ? runDistanceIndoors : runDistanceOutdoors
    }

    init(from threat: ReferenceKey) {
        threats = [threat: 0]
    }

    mutating func add(_ threat: ReferenceKey) {
        threats[threat] = 0
    }

    mutating func advance(
        _ senses: FlightSenses, by seconds: Float, distances: FlightDistances
    ) -> FlightStep {
        threats = threats.reduce(into: [:]) { kept, threat in
            guard let sense = senses.threats[threat.key] else { return }
            let unseen = sense.isDetected ? 0 : threat.value + seconds
            if unseen < Self.forgetSeconds {
                kept[threat.key] = unseen
            }
        }
        sinceDoorSearch = sinceDoorSearch.map { $0 + seconds }
        let nearest = threats.keys.sorted().compactMap { senses.threats[$0]?.feet }.min {
            simd_distance_squared($0, senses.actor) < simd_distance_squared($1, senses.actor)
        }
        guard let nearest else {
            stoodSeconds = isRunning ? 0 : stoodSeconds + seconds
            return stoodSeconds >= Self.standSeconds && !senses.isHostileToPlayer ? .end : .none
        }
        stoodSeconds = 0
        let looksForDoor = sinceDoorSearch.map { $0 >= Self.doorSearchSeconds } ?? true
        let safe = distances.tooNear(isIndoors: senses.isIndoors)
        let startsRun = !isRunning && simd_distance(nearest, senses.actor) < safe
        guard startsRun || (looksForDoor && !headsForDoor) else { return .none }
        if looksForDoor {
            sinceDoorSearch = 0
        }
        return .run(from: nearest, looksForDoor: looksForDoor)
    }

    /// What the path search of the next run reads. All threats together shape the path.
    func search(_ senses: FlightSenses, headsForDoor: Bool) -> NavigationFlight {
        NavigationFlight(
            threats: threats.keys.sorted().compactMap { senses.threats[$0]?.feet },
            origin: senses.actor,
            clearance: Self.runDistance(isIndoors: senses.isIndoors),
            headsForDoor: headsForDoor
        )
    }

    mutating func started(toDoor: Bool) {
        isRunning = true
        headsForDoor = toDoor
    }

    mutating func stopped() {
        isRunning = false
        headsForDoor = false
    }

    /// The doors that fit, the nearest first.
    static func doors(
        among doors: [FlightDoor], actor: SIMD3<Float>, foe: SIMD3<Float>, isIndoors: Bool
    ) -> [FlightDoor] {
        let clear = isIndoors ? doorFoeDistanceIndoors : doorFoeDistanceOutdoors
        return doors.filter { door in
            let distance = simd_distance(door.point, actor)
            let foeDistance = simd_distance(door.point, foe)
            return door.isUsable && distance <= doorReach
                && (distance < foeDistance || foeDistance > clear)
        }.sorted { simd_distance($0.point, actor) < simd_distance($1.point, actor) }
    }
}
