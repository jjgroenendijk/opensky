// The start of a summon as pure rules: the portal that lets the creature in, and the arrival
// clip it cannot act in. See docs/skyrim/magic/archetypes.md#the-start-of-a-summon.

public import OpenSkyFormatsESM
import OpenSkyMagicInterface
import simd

/// The Hit Effect Art of a summon effect, and the plugin its link is written in.
nonisolated public struct SummonPortalArt: Equatable, Sendable {
    public let art: FormID
    public let plugin: String

    public init(art: FormID, plugin: String) {
        self.art = art
        self.plugin = plugin
    }
}

/// What the graph of a portal's art has sent so far.
nonisolated public struct SummonPortalEvents: Equatable, Sendable {
    /// `PlaceActor`.
    public var placesActor: Bool
    /// `EndAnim`.
    public var hasEnded: Bool

    public init(placesActor: Bool = false, hasEnded: Bool = false) {
        self.placesActor = placesActor
        self.hasEnded = hasEnded
    }
}

/// The creature a portal lets in.
nonisolated struct SummonArrival: Equatable {
    let base: FormID
    let spot: SIMD3<Float>
    let caster: ReferenceKey
}

/// A portal as a save keeps it. The running effect tells the rest.
nonisolated public struct KeptSummonPortal: Equatable, Sendable {
    /// The effect that opened the portal: the actor it runs on and its sequence.
    public let holder: ReferenceKey
    public let sequence: UInt64
    public let spot: SIMD3<Float>

    public init(holder: ReferenceKey, sequence: UInt64, spot: SIMD3<Float>) {
        self.holder = holder
        self.sequence = sequence
        self.spot = spot
    }
}

nonisolated struct SummonPortal: Equatable {
    struct Step: Equatable {
        var arrival: SummonArrival?
        var closes = false
    }

    /// The creature appears after this many seconds at the latest.
    static let longestWait: Float = 4
    /// The art stays this many seconds once the effect has ended.
    static let closeDelay: Float = 2

    /// The live effect that draws the art.
    let artID: Int
    /// The running effect that opened the portal: the actor it runs on and its sequence.
    let holder: ReferenceKey
    let sequence: UInt64
    let spot: SIMD3<Float>
    private(set) var arrival: SummonArrival?
    private var waited: Float = 0
    /// The time since the effect ended.
    private var ended: Float?

    /// `waited` is above 0 for a portal of a load, which has no `arrival` when its creature
    /// came before the save.
    init(
        artID: Int, holder: ReferenceKey, sequence: UInt64, spot: SIMD3<Float>,
        arrival: SummonArrival?, waited: Float = 0
    ) {
        self.waited = waited
        self.artID = artID
        self.holder = holder
        self.sequence = sequence
        self.spot = spot
        self.arrival = arrival
    }

    var kept: KeptSummonPortal {
        KeptSummonPortal(holder: holder, sequence: sequence, spot: spot)
    }

    /// The effect ended: nothing comes through any more.
    mutating func effectEnded() {
        arrival = nil
        ended = ended ?? 0
    }

    mutating func advance(by seconds: Float, events: SummonPortalEvents) -> Step {
        var step = Step()
        waited += seconds
        if events.placesActor || waited >= Self.longestWait {
            step.arrival = arrival
            arrival = nil
        }
        ended = ended.map { $0 + seconds }
        step.closes = events.hasEnded || (ended ?? 0) >= Self.closeDelay
        return step
    }
}

/// The summons that may still play their arrival clip.
nonisolated struct SummonArrivalClips: Equatable {
    enum Phase: Equatable {
        /// The body has not loaded.
        case loading
        /// The graph has the start event, and has not updated since.
        case asked
        case playing
    }

    private(set) var phases: [ReferenceKey: Phase] = [:]

    mutating func begin(_ actor: ReferenceKey) {
        phases[actor] = .loading
    }

    mutating func end(_ actor: ReferenceKey) {
        phases[actor] = nil
    }

    /// Whether the clip holds `actor` still.
    func holds(_ actor: ReferenceKey) -> Bool {
        phases[actor].map { $0 != .loading } ?? false
    }

    /// `start` sends the start event, and `isTaken` tells whether the graph took it. Both
    /// answer nil while they cannot know yet.
    mutating func advance(
        start: (ReferenceKey) -> Bool?, isTaken: (ReferenceKey) -> Bool?
    ) {
        for (actor, phase) in phases {
            switch phase {
            case .loading:
                guard let started = start(actor) else { continue }
                phases[actor] = started ? .asked : nil
            case .asked:
                guard let taken = isTaken(actor) else { continue }
                phases[actor] = taken ? .playing : nil
            case .playing:
                continue
            }
        }
    }
}
