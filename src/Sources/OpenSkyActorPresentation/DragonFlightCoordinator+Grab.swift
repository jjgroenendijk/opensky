// A dragon that catches its target in flight: the path to the approach clip, the events of the
// three clips, and the joint. See docs/skyrim/world/dragon-grab.md.

public import OpenSkyFormatsESM
public import OpenSkyWorldInterface
import simd

/// What a grab reads from and does to the session.
@MainActor
public protocol DragonGrabWorld: AnyObject {
    /// Nil when the target is missing or disabled.
    func grabTarget(_ target: ReferenceKey) -> DragonGrabTarget?
    /// The clips of the flight sequence that the dragon's idle tree picks for the target; nil
    /// when it picks anything else.
    func grabClips(for actor: ReferenceKey, target: ReferenceKey) -> DragonGrabClips?
    func flightIdlePasses(
        _ idle: ResolvedFormID, for actor: ReferenceKey, target: ReferenceKey
    ) -> Bool
    /// The graph bends its clip onto the tweener's place now.
    func grabClipIsTweening(_ actor: ReferenceKey) -> Bool
    /// Kills the target with the dragon as the killer.
    func seizeGrabTarget(_ target: ReferenceKey, by actor: ReferenceKey)
    /// Holds the target's body at the dragon's node, where the node is now.
    func carryGrabTarget(_ target: ReferenceKey, by actor: ReferenceKey, node: String)
    func releaseGrabTarget(_ target: ReferenceKey, by actor: ReferenceKey, node: String)
}

/// One grab of one dragon.
struct DragonGrabRun {
    let grab: PackageGrab
    var clips: DragonGrabClips?
    var plan: DragonGrabPlan?
    /// From the arrival until the approach clip ends.
    var isApproaching = false
    /// The flying state was 6 and has changed again.
    var isOver = false
}

/// A body that hangs from a dragon's node.
struct DragonGrabLoad {
    let target: ReferenceKey
    let node: String
}

extension DragonFlightCoordinator {
    /// Makes `actor` catch `target`, before its fight and its package.
    public func orderGrab(of target: ReferenceKey, for actor: ReferenceKey) {
        grabOrderSerial -= 1
        orders[actor] = nil
        grabOrders[actor] = PackageGrab(target: target, serial: grabOrderSerial)
    }

    /// The target each dragon flies to or carries, for the readout.
    public var grabTargets: [ReferenceKey: ReferenceKey] {
        grabs.compactMapValues { $0.isOver ? nil : $0.grab.target }
    }

    /// A forced grab takes the place of the fight and the package. It ends like the procedure:
    /// without its target before the clips, or after them.
    func withGrabOrder(
        _ candidate: DragonFlightCandidate, world: any DragonFlightWorld
    ) -> DragonFlightCandidate {
        guard let grab = grabOrders[candidate.key] else { return candidate }
        let isLost = phase(of: candidate.key) != .acting
            && world.grabTarget(grab.target)?.isDown != false
        guard !isLost, grabs[candidate.key].map({ $0.grab == grab && $0.isOver }) != true else {
            grabOrders[candidate.key] = nil
            return candidate
        }
        var ordered = candidate
        ordered.fight = nil
        ordered.target = nil
        ordered.packageFlight = .grab(grab)
        return ordered
    }

    /// The clip events change a grab only while it is the dragon's present flight order.
    func followGrab(_ candidate: DragonFlightCandidate) {
        if case let .grab(grab)? = candidate.packageFlight {
            if grabs[candidate.key]?.grab != grab {
                grabs[candidate.key] = DragonGrabRun(grab: grab)
            }
        } else {
            grabs[candidate.key] = nil
        }
    }

    /// The path stays as it was planned. Without one the dragon asks again in each update; on
    /// the ground and on a perch it only takes off.
    func grabGoal(for candidate: DragonFlightCandidate, grab: PackageGrab) -> DragonFlightGoal {
        guard let run = grabs[candidate.key], run.grab == grab, !run.isOver else {
            return .grab(nil)
        }
        let state = flights[candidate.key]
        switch state?.phase {
        case .takingOff, .cruising, .hovering, .landing:
            if run.plan == nil, let state {
                planGrab(of: candidate, from: state.feet)
            }
        case .grounded, .perched, nil:
            grabs[candidate.key]?.plan = nil
        case .acting:
            break
        }
        return .grab(grabs[candidate.key]?.plan)
    }

    private func planGrab(of candidate: DragonFlightCandidate, from feet: SIMD3<Float>) {
        guard
            let world, let grab = grabs[candidate.key]?.grab,
            let target = world.grabTarget(grab.target),
            let clips = world.grabClips(for: candidate.key, target: grab.target)
        else { return }
        let clearance = DragonLandingClearance(radius: candidate.flightRadius) { [weak world] in
            world?.flightMaxHeight(at: $0)
        }
        grabs[candidate.key]?.clips = clips
        grabs[candidate.key]?.plan = DragonGrabRules.plan(
            from: feet, to: target.aim, clips: clips, clearance: clearance,
            skipsLandTests: grab.skipsLandTests
        )
    }

    /// Gives the tweener its place, before the graph reads it: at the arrival, and in each update
    /// of the approach clip that bends.
    func aimGrab(
        _ state: DragonFlightState, of actor: ReferenceKey, arrives: Bool,
        world: any DragonFlightWorld
    ) -> DragonFlightState {
        guard state.phase == .acting, let run = grabs[actor] else { return state }
        let target = world.grabTarget(run.grab.target)
        var place: DragonGrabPlace?
        if arrives {
            grabs[actor]?.isApproaching = true
            place = target.map { DragonGrabPlace(point: $0.feet, from: state) }
                ?? run.plan.map { plan in
                    let way = plan.aim - plan.start
                    return DragonGrabPlace(point: plan.aim, yaw: atan2(way.y, way.x))
                }
        } else if run.isApproaching, world.grabClipIsTweening(actor) {
            place = target.map { DragonGrabPlace(point: $0.aim, from: state) }
        }
        guard let place else { return state }
        var aimed = state
        aimed.grabPlace = place
        aimed.tweenEntryDirection = DragonFlightRules.entryDirection(
            from: state.yaw, to: place.yaw
        )
        return aimed
    }

    /// The event that starts the approach clip.
    func grabEvent(of actor: ReferenceKey) -> String? {
        grabs[actor]?.clips?.approach.clip.event
    }

    /// Acts on one clip event of a grab. `node` is the text after the event's name.
    func handleGrab(
        _ event: String, node: String?, from actor: ReferenceKey, world: any DragonFlightWorld
    ) {
        guard let run = grabs[actor], flights[actor]?.phase == .acting else { return }
        let target = run.grab.target
        switch event {
        case DragonFlightGraphNames.actionEntryEnd:
            guard run.isApproaching, let clips = run.clips else { return }
            grabs[actor]?.isApproaching = false
            let acts = world.flightIdlePasses(clips.action.idle, for: actor, target: target)
            world.raiseFlightEvent((acts ? clips.action : clips.exit).clip.event, on: actor)
        case DragonFlightGraphNames.actionGrab:
            guard let node else { return }
            world.seizeGrabTarget(target, by: actor)
            world.carryGrabTarget(target, by: actor, node: node)
            grabLoads[actor] = DragonGrabLoad(target: target, node: node)
        default:
            dropGrabLoad(of: actor, world: world)
        }
    }

    /// The flying state changed from 6. A missing target fails the procedure by its own test.
    func endGrab(of actor: ReferenceKey, world: any DragonFlightWorld) {
        guard let run = grabs[actor] else { return }
        grabs[actor]?.isOver = true
        if world.grabTarget(run.grab.target) != nil, grabOrders[actor] == nil {
            world.flightReachedPackageTarget(actor)
        }
    }

    /// The node carries the body on, also when the grab is no longer the present order.
    func carryGrabLoads(world: any DragonFlightWorld) {
        for actor in grabLoads.keys.sorted() {
            guard let load = grabLoads[actor] else { continue }
            world.carryGrabTarget(load.target, by: actor, node: load.node)
        }
    }

    func dropGrabLoad(of actor: ReferenceKey, world: any DragonFlightWorld) {
        guard let load = grabLoads.removeValue(forKey: actor) else { return }
        world.releaseGrabTarget(load.target, by: actor, node: load.node)
    }
}
