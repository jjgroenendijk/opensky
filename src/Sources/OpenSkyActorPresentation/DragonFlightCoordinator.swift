// Flies every loaded dragon nobody rides: it follows the fight's air, perch, and ground
// stages, a forced take-off or landing, and the landings Dragonrend, injury, and death
// ask for. The rules live in `DragonFlightRules`; the player's ridden dragon flies in its
// mount drive. See docs/skyrim/world/dragon-flight.md.

import Foundation
public import OpenSkyBehavior
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyWorldInterface
import simd

/// The stage of a flying actor's fight, as the combat loop picked it.
nonisolated public enum DragonFightStage: String, Equatable, Sendable {
    case air
    case perch
    case ground
}

/// One loaded, living actor whose race flies.
nonisolated public struct DragonFlightCandidate: Equatable, Sendable {
    public let key: ReferenceKey
    public let feet: SIMD3<Float>
    /// Walk yaw, counter-clockwise from +X.
    public let yaw: Float
    /// Nil when it is not fighting.
    public var fight: DragonFightStage?
    /// The feet of whoever it fights.
    public var target: SIMD3<Float>?
    public var orbitRadius: Float = 4000
    /// The race's flight radius times the actor's scale.
    public var flightRadius: Float = 0
    /// `SetAllowFlying`; true until a script says otherwise.
    public var isAllowedToFly = true
    /// False in an interior, where no dragon flies.
    public var canFlyHere = true
    /// The player rides it, so the mount drive flies it.
    public var isRidden = false
    /// Health below its race's injured share (`GetIsInjured`).
    public var isInjured = false
    public var isDead = false
    /// Where its package sends it while it does not fight.
    public var packageFlight: PackageFlightTarget?
    /// The package asks for run speed; else its paths are flown at walk speed.
    public var packageRuns = false
    /// `SetForcedLandingMarker`'s marker, used at any distance.
    public var forcedLandingMarker: SIMD3<Float>?
    public var playerFeet: SIMD3<Float>?

    public init(key: ReferenceKey, feet: SIMD3<Float>, yaw: Float) {
        self.key = key
        self.feet = feet
        self.yaw = yaw
    }
}

/// A placed land zone or crash zone marker.
nonisolated public struct DragonLandingMarker: Equatable, Sendable {
    public let position: SIMD3<Float>
    public let isCrash: Bool

    public init(position: SIMD3<Float>, isCrash: Bool) {
        self.position = position
        self.isCrash = isCrash
    }
}

/// What the dragon flight coordinator reads from and does to the session.
@MainActor
public protocol DragonFlightWorld: AnyObject {
    /// The load order's flight numbers, read once.
    var dragonFlightSettings: DragonFlightSettings { get }
    func dragonFlightCandidates() -> [DragonFlightCandidate]
    /// The perches in the loaded cells.
    func dragonPerches() -> [DragonPerch]
    /// The enabled land and crash zone markers in the loaded cells.
    func dragonLandingMarkers() -> [DragonLandingMarker]
    /// The clip of every `ActionFlyStop` idle whose conditions pass, depth first, testing
    /// the perch as the Target. Empty when no tree is loaded. A travel is zero while its
    /// clip still loads.
    func landingClips(for actor: ReferenceKey, perch: ReferenceKey?) -> [DragonLandingClip]
    /// The clip of every passing idle under a take-off action, with no Target.
    func takeOffClips(for actor: ReferenceKey, action: String) -> [DragonLandingClip]
    /// The stored maximum height of the ground and objects under `point`; nil where none
    /// is stored.
    func flightMaxHeight(at point: SIMD2<Float>) -> Float?
    /// Takes the actor from its packages and mover. Nil when it cannot be held.
    func holdForFlight(_ actor: ReferenceKey) -> (feet: SIMD3<Float>, yaw: Float)?
    /// Moves the held actor and writes its graph's flight inputs.
    func moveFlying(
        _ actor: ReferenceKey, state: DragonFlightState,
        inputs: [(name: String, value: BehaviorVariableValue)]
    )
    /// Gives the actor back to its packages and mover where it stands.
    func releaseFromFlight(_ actor: ReferenceKey)
    /// The dragon got where its package sent it.
    func flightReachedPackageTarget(_ actor: ReferenceKey)
    /// The instant entry onto `perch`; false when its activate tree finds no idle.
    func enterPerchInstantly(_ actor: ReferenceKey, on perch: DragonPerch) -> Bool
    /// Ends the seat the instant entry gave, as the dragon takes off.
    func leavePerch(_ actor: ReferenceKey)
    /// The perch the dragon's sit step heads for, or nil to clear it. The furniture
    /// conditions of its landing tree read it before the dragon sits.
    func recordPerch(_ actor: ReferenceKey, on perch: DragonPerch?)
    func flightGroundHeight(at point: SIMD2<Float>) -> Float?
    /// The graph's root travel since the last call, collected while `collecting`; nil
    /// when the actor runs no graph.
    func flightRootTravel(of actor: ReferenceKey, collecting: Bool) -> GraphRootTravel?
    /// The actor's graph is still to start, so it hears no event yet.
    func flightGraphIsStarting(_ actor: ReferenceKey) -> Bool
    func raiseFlightEvent(_ name: String, on actor: ReferenceKey)
    /// A death held while the dragon flew happens now, with the player as killer.
    func killHeldDragon(_ actor: ReferenceKey)
    /// The wing dust of a landing approach, on the ground at `point`.
    func playLandingDust(_ actor: ReferenceKey, at point: SIMD3<Float>)
}

@MainActor
public final class DragonFlightCoordinator {
    public internal(set) var flights: [ReferenceKey: DragonFlightState] = [:]
    public private(set) var orders: [ReferenceKey: DragonFlightOrder] = [:]
    /// Where a forced flight circles: the point it took off from.
    private(set) var homes: [ReferenceKey: SIMD3<Float>] = [:]
    /// Wing dust and touchdowns acted on, for the readout.
    public private(set) var handledEvents = 0
    /// The landing event each landing dragon's graph got, for the readout.
    public private(set) var landingEvents: [ReferenceKey: String] = [:]
    /// The candidates of the last tick: one missing there has just had its 3D attached.
    var attached: Set<ReferenceKey> = []
    /// Whether each dragon of a loaded save flew, until the dragon is there.
    var waitingFlights: [ReferenceKey: Bool] = [:]
    /// The perch each dragon's sit step recorded.
    private var recordedPerches: [ReferenceKey: ReferenceKey] = [:]
    /// Dragons in the air whose cruise start waits for their graph.
    var dueCruises: Set<ReferenceKey> = []
    /// Dragons whose death was tried in the air.
    private var heldDeaths: Set<ReferenceKey> = []
    /// This tick's markers, read only while an injured dragon flies.
    var landingMarkers: [DragonLandingMarker] = []
    /// Each dragon's package point and the circle radius drawn for it.
    var packageCircles: [ReferenceKey: (point: SIMD3<Float>, radius: Float)] = [:]
    /// The hover point each dragon of a Hover package has reached.
    var hoverPoints: [ReferenceKey: SIMD3<Float>] = [:]
    var packageRandom = SplitMix64(seed: 0x4452_4147_4F4E)
    public let settings: DragonFlightSettings
    weak let world: (any DragonFlightWorld)?

    public init(world: any DragonFlightWorld) {
        self.world = world
        settings = world.dragonFlightSettings
    }

    /// `GetFlyingState` of a dragon nobody rides.
    public func phase(of actor: ReferenceKey) -> DragonFlightPhase {
        flights[actor]?.phase ?? .grounded
    }

    /// A death asked for in the air waits until the dragon is on the ground; the attempt
    /// is noted (docs/skyrim/world/dragon-flight.md#phases).
    public func holdsDeath(of actor: ReferenceKey) -> Bool {
        guard phase(of: actor).isFlying else { return false }
        heldDeaths.insert(actor)
        return true
    }

    /// A held dragon that is down dies now, with the player as killer.
    private func endHeldDeaths(world: any DragonFlightWorld) {
        for actor in heldDeaths.sorted() where !phase(of: actor).isFlying {
            heldDeaths.remove(actor)
            world.killHeldDragon(actor)
        }
    }

    /// Every actor in the air, for `GetIsFlying`.
    var flyingActors: Set<ReferenceKey> {
        Set(flights.filter(\.value.phase.isFlying).keys)
    }

    /// The landing each actor was asked for, for `GetIsHastyLandRequest` and
    /// `GetIsCrashLandRequest`.
    public var landingRequests: [ReferenceKey: DragonLandingRequest] {
        flights.compactMapValues { $0.landingRequest == .none ? nil : $0.landingRequest }
    }

    /// Forces a take-off or a landing. A landing order ends once the dragon is down.
    public func order(_ order: DragonFlightOrder, for actor: ReferenceKey) {
        orders[actor] = order
    }

    public func tick(deltaTime: Float) {
        guard let world, deltaTime > 0 else { return }
        let candidates = world.dragonFlightCandidates().sorted { $0.key < $1.key }
        let present = Set(candidates.map(\.key))
        for key in flights.keys.sorted() where !present.contains(key) {
            drop(key, world: world)
        }
        for key in recordedPerches.keys.sorted() where !present.contains(key) {
            recordedPerches[key] = nil
            world.recordPerch(key, on: nil)
        }
        let fliers = candidates.filter { !$0.isRidden }
        let perches = fliers.isEmpty ? [] : world.dragonPerches()
        landingMarkers = fliers.contains { $0.isInjured } ? world.dragonLandingMarkers() : []
        for candidate in fliers where !waitsForLoad(candidate.key) {
            recordPerch(candidate, perches: perches, world: world)
            if !attached.contains(candidate.key) {
                enterPerchInstantly(candidate, perches: perches, world: world)
                if !resumeFlight(candidate, world: world) {
                    startInTheAir(candidate, world: world)
                }
            }
            guard !holdsStill(candidate.key, world: world) else { continue }
            fly(candidate, perches: perches, deltaTime: deltaTime, world: world)
        }
        attached = present
        orders = orders.filter { present.contains($0.key) }
        endHeldDeaths(world: world)
    }

    /// Acts on a dragon clip event. True when the engine reads `name`.
    @discardableResult
    public func handle(_ name: String, from actor: ReferenceKey) -> Bool {
        typealias Names = DragonFlightGraphNames
        let matches: (String) -> Bool = { $0.caseInsensitiveCompare(name) == .orderedSame }
        guard let event = Names.observedEvents.first(where: matches) else { return false }
        handledEvents += 1
        guard let world, let state = flights[actor] else { return true }
        let below = SIMD2(state.feet.x, state.feet.y)
        let floor = world.flightGroundHeight(at: below) ?? state.feet.z
        switch event {
        case Names.landingEffect:
            world.playLandingDust(actor, at: SIMD3(below, floor))
        case Names.cruising:
            flights[actor] = DragonFlightRules.enterCruiseState(state)
        case Names.landed:
            guard state.phase == .landing, !state.awaitsPerchState else { break }
            touchDown(actor, state: state, floor: state.perch?.feet.z ?? floor, world: world)
        case Names.perching:
            let seated = DragonFlightRules.enterPerchState(state)
            guard !seated.events.isEmpty else { break }
            flights[actor] = seated.state
            world.moveFlying(
                actor, state: seated.state,
                inputs: DragonFlightGraphNames.inputs(seated.state, settings: settings)
            )
        case Names.forcefulLandStart, Names.crashLandStart, Names.crashLandEnd:
            guard state.phase == .landing, state.perch == nil else { break }
            touchDown(actor, state: state, floor: floor, world: world)
        default:
            break
        }
        return true
    }

    /// The sit step records its perch on every pass, so the landing tree reads it
    /// (docs/skyrim/world/dragon-flight.md#landings).
    private func recordPerch(
        _ candidate: DragonFlightCandidate, perches: [DragonPerch], world: any DragonFlightWorld
    ) {
        var perch: DragonPerch?
        if case let .perch(furniture)? = candidate.packageFlight {
            perch = perches.first { $0.reference == furniture }
        }
        guard recordedPerches[candidate.key] != perch?.reference else { return }
        recordedPerches[candidate.key] = perch?.reference
        world.recordPerch(candidate.key, on: perch)
    }

    /// A flyer whose 3D has just been attached, not in the air, with a Sit package on a
    /// loaded perch takes the instant entry and starts on the perch
    /// (docs/skyrim/world/furniture-instant-entry.md).
    private func enterPerchInstantly(
        _ candidate: DragonFlightCandidate, perches: [DragonPerch], world: any DragonFlightWorld
    ) {
        guard
            !candidate.isDead, flights[candidate.key] == nil,
            case let .perch(furniture)? = candidate.packageFlight,
            let perch = perches.first(where: { $0.reference == furniture }),
            world.enterPerchInstantly(candidate.key, on: perch),
            world.holdForFlight(candidate.key) != nil
        else { return }
        var state = DragonFlightState(feet: perch.feet, yaw: perch.yaw, phase: .perched)
        state.perch = perch
        flights[candidate.key] = state
        let inputs = DragonFlightGraphNames.inputs(state, settings: settings)
        world.moveFlying(candidate.key, state: state, inputs: inputs)
    }

    // MARK: - Flying

    private func fly(
        _ candidate: DragonFlightCandidate, perches: [DragonPerch], deltaTime: Float,
        world: any DragonFlightWorld
    ) {
        let key = candidate.key
        if let state = flights[key], walksOffPerch(candidate) {
            world.leavePerch(key)
            return touchDown(key, state: state, floor: state.feet.z, world: world)
        }
        let goal = goal(for: candidate, perches: perches)
        var state = flights[key] ?? DragonFlightState(feet: candidate.feet, yaw: candidate.yaw)
        if state.phase == .grounded {
            guard goal.isAirborne, !candidate.isDead, let hold = world.holdForFlight(key) else {
                finishOrder(of: key)
                return
            }
            state = DragonFlightState(feet: hold.feet, yaw: hold.yaw)
            homes[key] = hold.feet
        }
        // The landing path ends where the landing clip starts, so the clip is picked
        // before the fly stop. The idle tree reads the request of the stored state.
        if state.phase == .cruising || state.phase == .takingOff || state.phase == .hovering {
            state.landingClip = goal.isAirborne && goal.perchReference == nil ? nil
                : landingClip(
                    for: candidate, perch: goal.perchReference, state: state, world: world
                ) ?? state.landingClip
        }
        var settings = settings
        settings.flightRadius = candidate.flightRadius
        settings.isWalkGait = fliesPackagePath(candidate) && !candidate.packageRuns
        let step = DragonFlightRules.step(
            (state, goal), settings: settings, deltaTime: deltaTime,
            heights: DragonFlightHeights(
                ground: { [weak world] in world?.flightGroundHeight(at: $0) },
                maxHeight: { [weak world] in world?.flightMaxHeight(at: $0) }
            ),
            rootTravel: world.flightRootTravel(of: key, collecting: true)
        )
        // Stored first, so the landing tree's request conditions read this step.
        flights[key] = step.state
        if state.phase == .perched, step.state.phase != .perched {
            world.leavePerch(key)
        }
        for event in step.events {
            if let name = graphEvent(for: event, state: step.state, of: candidate, world: world) {
                world.raiseFlightEvent(name, on: key)
            }
        }
        world.moveFlying(
            key, state: step.state,
            inputs: DragonFlightGraphNames.inputs(step.state, settings: settings)
        )
        if
            let flight = candidate.packageFlight,
            Self.reached(
                flight, state: step.state,
                radius: packageCircles[key]?.radius ?? Self.packageRadii.upperBound
            )
        {
            world.flightReachedPackageTarget(key)
            if case .orbit = flight {
                packageCircles[key] = nil
            }
        }
        if !step.state.phase.isFlying {
            land(key, world: world)
        }
    }

    /// The approach event comes from the landing idle tree; the rest are fixed.
    private func graphEvent(
        for event: DragonFlightEvent, state: DragonFlightState, of candidate: DragonFlightCandidate,
        world: any DragonFlightWorld
    ) -> String? {
        if event == .takeOff || event == .stopHover {
            return takeOffClip(for: candidate, stopsHover: event == .stopHover, world: world)?
                .event ?? DragonFlightGraphNames.event(for: event)
        }
        guard event == .beginApproach else { return DragonFlightGraphNames.event(for: event) }
        // A hasty or crash request is set in this step, so the tree is asked again.
        let name = landingClip(
            for: candidate, perch: state.perch?.reference, state: state, world: world
        )?.event ?? DragonFlightGraphNames.landingEvent(for: state.landingRequest)
        landingEvents[candidate.key] = name
        return name
    }

    private func touchDown(
        _ actor: ReferenceKey, state: DragonFlightState, floor: Float,
        world: any DragonFlightWorld
    ) {
        var landed = state
        landed.feet.z = floor
        landed.phase = .grounded
        landed.speed = 0
        landed.verticalSpeed = 0
        landed.landingPoint = nil
        world.moveFlying(
            actor, state: landed, inputs: DragonFlightGraphNames.inputs(landed, settings: settings)
        )
        land(actor, world: world)
    }

    private func land(_ actor: ReferenceKey, world: any DragonFlightWorld) {
        _ = world.flightRootTravel(of: actor, collecting: false)
        flights[actor] = nil
        dueCruises.remove(actor)
        landingEvents[actor] = nil
        homes[actor] = nil
        finishOrder(of: actor)
        world.releaseFromFlight(actor)
    }

    private func finishOrder(of actor: ReferenceKey) {
        if orders[actor]?.endsOnLanding == true {
            orders[actor] = nil
        }
    }

    /// An actor that unloaded in the air drops to the ground under it.
    func drop(_ actor: ReferenceKey, world: any DragonFlightWorld) {
        guard let state = flights[actor] else { return }
        if state.phase == .perched {
            world.leavePerch(actor)
        }
        let floor = world.flightGroundHeight(at: SIMD2(state.feet.x, state.feet.y))
        touchDown(actor, state: state, floor: floor ?? state.feet.z, world: world)
    }
}
