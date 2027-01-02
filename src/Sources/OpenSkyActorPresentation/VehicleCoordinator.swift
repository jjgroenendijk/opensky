// The shell of the vehicle rules in `VehicleCore`: reads live poses, bones, and
// the ground from the session each frame and returns the followers' live poses.
// The player rider is placed, not drawn. See docs/skyrim/world/vehicles.md.

import Foundation
public import OpenSkyFormatsESM
public import OpenSkyPhysics
public import OpenSkyWorldInterface
public import OpenSkyWorldState
public import simd

/// What the vehicle coordinator reads from the session.
@MainActor
public protocol VehicleWorld: AnyObject {
    /// Where the reference is now: a walking actor's live pose, else its placed pose.
    func vehiclePose(of key: ReferenceKey) -> ReferenceTransformOverride?
    /// The FormID the reference is drawn under, while a loaded cell draws it.
    func vehicleFormID(of key: ReferenceKey) -> UInt32?
    /// A bone of the reference's live pose, in its root frame; nil while it loads.
    func vehicleBone(of key: ReferenceKey, named bone: String) -> float4x4?
    /// The way a bone faces now, turned from its bind pose's +Y, in the root frame.
    func vehicleBoneForward(of key: ReferenceKey, named bone: String) -> SIMD3<Float>?
    /// The highest ground at or below `point`: terrain, or a road, bridge, or floor.
    /// The references in `vehicles` are not ground.
    func vehicleGround(at point: SIMD3<Float>, excluding vehicles: Set<ReferenceKey>) -> Float?
    /// The bodies and joints of a cart's model; nil while it loads, and for another model.
    func cartRig(of key: ReferenceKey) -> CartRigDefinition?
    /// What a cart's bodies collide with. The carts in `vehicles`, its own group's, are left out.
    func cartStepWorld(excluding vehicles: Set<ReferenceKey>) -> DynamicStepWorld
    /// How far the idle the rider plays has carried its root since the idle started, from
    /// the motion table; nil when the idle has no root motion.
    func vehicleRiderTravel(of key: ReferenceKey) -> VehicleRiderTravel?
    /// Where the paired clip that `rider` and `mount` play puts the rider now, from where the
    /// mount stood when the clip began; nil while the rider plays no such clip.
    func vehicleClipPlace(of rider: ReferenceKey, on mount: ReferenceKey) -> float4x4?
}

@MainActor
public final class VehicleCoordinator {
    public private(set) var core = VehicleCore()
    public private(set) var lastPoses: [ReferenceKey: ReferenceTransformOverride] = [:]
    /// The horse the player sat on last, kept after they dismount.
    public private(set) var playersLastMount: ReferenceKey?
    /// Each seated rider's body bone in its root frame, read last frame. The exit clip
    /// moves it from the seat to the ground beside the cart.
    private var riderBodies: [ReferenceKey: VehicleRiderBody] = [:]
    /// Each passenger getting off: the seat it left, which its exit clip's travel starts from.
    private var exits: [ReferenceKey: ReferenceTransformOverride?] = [:]
    /// Passengers whose exit clip has motion-table travel; they rest where it ends.
    private var travelled: Set<ReferenceKey> = []
    /// Passengers whose exit ended since the last frame, which gravity takes from here on.
    private var falling: Set<ReferenceKey> = []
    /// The simulated bodies of each towed cart whose model has loaded.
    private var rigs: [ReferenceKey: CartRig] = [:]
    weak let world: (any VehicleWorld)?
    private var hasDeltas = false

    public init(world: any VehicleWorld) {
        self.world = world
    }

    /// Ends every link at once, for a new or a loaded game: nothing rests anywhere, because the
    /// world
    /// state the rest would write has just been cleared.
    public func reset() {
        core = VehicleCore()
        rigs = [:]
        playersLastMount = nil
        lastPoses = [:]
        riderBodies = [:]
        exits = [:]
        travelled = []
        falling = []
    }

    public func resumeLastMount(_ horse: ReferenceKey?) {
        playersLastMount = horse
    }

    /// Puts `rider` in its seat on `vehicle`, as `SetVehicle` does.
    @discardableResult
    public func board(_ rider: ReferenceKey, on vehicle: ReferenceKey) -> Bool {
        lastPoses[rider] = nil
        return core.board(rider, on: vehicle)
    }

    /// `SetVehicle`: `None`, or the rider itself, takes the rider off its vehicle.
    public func setVehicle(_ rider: ReferenceKey, vehicle: ReferenceKey?) -> [VehicleCommand] {
        guard let vehicle, vehicle != rider else { return detach(rider) }
        board(rider, on: vehicle)
        return []
    }

    /// `ExitCartBegin` stops pinning a passenger to its seat, so its exit clip's travel
    /// carries it off; `ExitCartEnd` takes it off its vehicle.
    public func animationEvent(_ name: String, from actor: ReferenceKey) -> [VehicleCommand] {
        if name.caseInsensitiveCompare(VehicleCore.exitBeginEvent) == .orderedSame {
            if case .fixed? = core.links[actor]?.seat {
                exits[actor] = .some(nil)
            }
            return []
        }
        guard name.caseInsensitiveCompare(VehicleCore.exitEvent) == .orderedSame else { return [] }
        return detach(actor, standing: true)
    }

    /// Seats `rider` on the horse's saddle bone, facing the way the horse faces.
    @discardableResult
    public func seat(
        _ rider: ReferenceKey, on horse: ReferenceKey, bone: String, recordsLastMount: Bool = true
    ) -> Bool {
        lastPoses[rider] = nil
        guard core.seat(rider, on: horse, bone: bone) else { return false }
        if rider == .player, recordsLastMount {
            playersLastMount = horse
        }
        return true
    }

    /// `TetherToHorse`: the horse steps to the front of the cart, facing its way, and the
    /// cart trails it from there.
    public func tow(_ cart: ReferenceKey, by horse: ReferenceKey) -> [VehicleCommand] {
        guard
            let cartPose = currentPose(of: cart),
            let horsePose = currentPose(of: horse)
        else { return [] }
        let hitched = VehicleCore.hitchedPose(of: horsePose, ahead: cartPose)
        guard core.tow(cart, by: horse, followerPose: cartPose) else { return [] }
        rigs[cart] = nil
        return [.carrierHitched(horse, at: hitched)]
    }

    /// `standing` rests a passenger where its exit clip's travel ended; it falls from there
    /// on the next frame. An exit with no travel rests where the clip left the body.
    public func detach(_ follower: ReferenceKey, standing: Bool = false) -> [VehicleCommand] {
        guard core.links[follower] != nil else { return [] }
        let linked = linkedReferences
        let falls = standing && travelled.contains(follower)
        let rest = lastPoses[follower].map { seat in
            guard standing, let world, !falls else { return VehicleCore.upright(seat) }
            guard let body = riderBodies[follower] else { return seat }
            return VehicleCore.standingPose(seat: seat, body: body) {
                world.vehicleGround(at: $0, excluding: linked)
            }
        }
        core.detach(follower)
        rigs[follower] = nil
        lastPoses[follower] = nil
        riderBodies[follower] = nil
        exits[follower] = nil
        travelled.remove(follower)
        guard let rest else { return [] }
        var commands = [VehicleCommand.followerRests(follower, at: rest)]
        if follower == .player {
            if standing {
                commands.append(.turnPlayerView(heading: rest.rotation.z))
            }
        } else if falls {
            falling.insert(follower)
        }
        return commands
    }

    public func followClip(_ rider: ReferenceKey, on mount: ReferenceKey) {
        guard let pose = lastPoses[rider] ?? world?.vehiclePose(of: rider) else { return }
        lastPoses[rider] = nil
        core.followClip(rider, on: mount, from: pose)
    }

    private func clipPlaces(world: any VehicleWorld) -> [ReferenceKey: float4x4] {
        core.links.reduce(into: [:]) { places, link in
            guard case .clip = link.value.seat else { return }
            places[link.key] = world.vehicleClipPlace(of: link.key, on: link.value.carrier)
        }
    }

    /// Ends the ride where the rider's body is now. The rider falls from there.
    public func getOff(_ rider: ReferenceKey) -> [VehicleCommand] {
        guard core.links[rider] != nil else { return [] }
        let linked = linkedReferences
        let seat = lastPoses[rider]
        core.detach(rider)
        lastPoses[rider] = nil
        guard let world, let seat else { return [] }
        let body = bodyPlace(of: rider, world: world) ?? .zero
        falling.insert(rider)
        return [.followerRests(rider, at: VehicleCore.pose(off: seat, body: body) {
            world.vehicleGround(at: $0, excluding: linked)
        })]
    }

    /// Emptied once read. The streamer still carries a rider on the frame its exit ends, so
    /// this goes after the carried poses of the next one.
    private func takeFalls() -> [VehicleCommand] {
        defer { falling = [] }
        return falling.map(VehicleCommand.followerFalls)
    }

    /// Every follower and carrier, read before `core` changes so the ground port
    /// does not read `core` while it is being written.
    private var linkedReferences: Set<ReferenceKey> {
        Set(core.links.flatMap { [$0.key, $0.value.carrier] })
    }

    /// `dt` moves the bodies of each towed cart. With zero they stay.
    public func advance(dt: Float = 0) -> [VehicleCommand] {
        guard let world else { return [] }
        guard !core.links.isEmpty else {
            guard hasDeltas else { return [] }
            hasDeltas = false
            return [.publishVehiclePoses([:]), .publishCarriedPoses([:]), .publishLinks([:])]
                + takeFalls()
        }
        loadRigs(world: world)
        readRiderBodies(world: world)
        let ownCarts = core.ownCarts
        lastPoses = core.advance(
            base: { world.vehiclePose(of: $0) },
            bone: { world.vehicleBone(of: $0, named: $1) },
            tow: { frame in
                let own = ownCarts[frame.follower] ?? [frame.follower]
                rigs[frame.follower]?.advance(
                    by: dt, spine: frame.bone, world: world.cartStepWorld(excluding: own)
                )
                return rigs[frame.follower]?.root ?? frame.pose
            },
            clip: clipPlaces(world: world)
        )
        applyExitTravel(world: world)
        var commands: [VehicleCommand] = []
        var placements: [UInt32: float4x4] = [:]
        var unscaled: Set<UInt32> = []
        for (key, pose) in lastPoses {
            if key == .player {
                commands.append(.placePlayer(pose))
            } else if let formID = world.vehicleFormID(of: key) {
                commands.append(.followerMoved(key, to: pose))
                placements[formID] = core.matrix(of: key, pose)
                if core.unscaledRiders.contains(key) {
                    unscaled.insert(formID)
                }
            }
        }
        commands += rigs.map { .movePartsOfCart($0.key, moves: $0.value.partMoves) }
        commands += harnesses(world: world)
        commands += [
            .publishVehiclePoses(placements, unscaled: unscaled),
            .publishCarriedPoses(lastPoses.filter { $0.key != .player }),
            .publishLinks(core.ownCarts.mapValues { Set($0.compactMap(world.vehicleFormID)) })
        ] + takeFalls()
        hasDeltas = true
        return commands
    }

    private func harnesses(world: any VehicleWorld) -> [VehicleCommand] {
        rigs.compactMap { cart, rig in
            let places = rig.harnessPlaces
            guard
                !places.isEmpty, let horse = core.links[cart]?.carrier,
                let pose = lastPoses[horse] ?? world.vehiclePose(of: horse)
            else { return nil }
            let toHorse = core.matrix(of: horse, pose).inverse
            return .hangHarness(horse, bones: places.mapValues { toHorse * $0 })
        }
    }

    /// A towed cart moves once its model has loaded.
    private func loadRigs(world: any VehicleWorld) {
        for (key, link) in core.links {
            guard
                case let .towed(pose) = link.seat, rigs[key] == nil,
                let definition = world.cartRig(of: key),
                let formID = world.vehicleFormID(of: key)
            else { continue }
            let identity = CartRigIdentity(key: key, reference: FormID(formID))
            rigs[key] = CartRig(definition, as: identity, at: pose)
        }
    }

    /// A towed cart's collision where its bodies are now; empty before its model has loaded.
    public func cartShapes(of cart: ReferenceKey) -> [StaticCollisionShape] {
        rigs[cart]?.placedShapes ?? []
    }

    /// Riders on a fixed seat: cart passengers, whose exit idles walk them off the cart.
    private func readRiderBodies(world: any VehicleWorld) {
        var bodies: [ReferenceKey: VehicleRiderBody] = [:]
        for (key, link) in core.links {
            guard
                case .fixed = link.seat,
                let position = bodyPlace(of: key, world: world)
            else { continue }
            bodies[key] = VehicleRiderBody(
                position: position,
                forward: world.vehicleBoneForward(of: key, named: VehicleCore.bodyBone)
            )
        }
        riderBodies = bodies
    }

    private func bodyPlace(of rider: ReferenceKey, world: any VehicleWorld) -> SIMD3<Float>? {
        world.vehicleBone(of: rider, named: VehicleCore.bodyBone).map {
            SIMD3($0.columns.3.x, $0.columns.3.y, $0.columns.3.z)
        }
    }

    /// A passenger getting off leaves its seat where the exit began and follows its
    /// clip's travel from there, with no ground test: nothing holds it up or pulls it down.
    private func applyExitTravel(world: any VehicleWorld) {
        for (key, start) in exits {
            guard let seat = lastPoses[key] else { continue }
            let from = start ?? VehicleCore.upright(seat)
            exits[key] = from
            guard let travel = world.vehicleRiderTravel(of: key) else {
                lastPoses[key] = from
                continue
            }
            travelled.insert(key)
            lastPoses[key] = VehicleCore.travelled(from, by: travel)
        }
    }

    private func currentPose(of key: ReferenceKey) -> ReferenceTransformOverride? {
        lastPoses[key] ?? world?.vehiclePose(of: key)
    }
}
