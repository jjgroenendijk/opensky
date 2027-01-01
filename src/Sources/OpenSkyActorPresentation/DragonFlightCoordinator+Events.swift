// The clip events a flying dragon's graph sends back
// (docs/skyrim/world/dragon-flight.md).

import Foundation
import OpenSkyBehavior
public import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd

extension DragonFlightCoordinator {
    /// Acts on a dragon clip event. True when the engine reads `name`.
    @discardableResult
    public func handle(_ name: String, from actor: ReferenceKey) -> Bool {
        typealias Names = DragonFlightGraphNames
        let parts = name.split(separator: ".", maxSplits: 1).map(String.init)
        let matches: (String) -> Bool = {
            $0.caseInsensitiveCompare(parts.first ?? name) == .orderedSame
        }
        guard let event = Names.observedEvents.first(where: matches) else { return false }
        handledEvents += 1
        if let world, event == Names.takingOff {
            leaveGround(actor, world: world)
        }
        guard let world, let state = flights[actor] else { return true }
        let below = SIMD2(state.feet.x, state.feet.y)
        let floor = world.flightGroundHeight(at: below) ?? state.feet.z
        switch event {
        case Names.landingEffect:
            world.playLandingDust(actor, at: SIMD3(below, floor))
        case Names.cruising:
            cruise(actor, state: state, world: world)
        case Names.landed:
            guard state.phase == .landing, !state.awaitsPerchState else { break }
            touchDown(actor, state: state, floor: state.perch?.feet.z ?? floor, world: world)
        case Names.perching:
            sitDown(actor, state: state, world: world)
        case Names.forcefulLandStart, Names.crashLandStart, Names.crashLandEnd:
            guard state.phase == .landing, state.perch == nil else { break }
            touchDown(actor, state: state, floor: floor, world: world)
        case Names.actionEntryEnd, Names.actionGrab, Names.actionRelease:
            handleGrab(event, node: parts.dropFirst().first, from: actor, world: world)
        default:
            break
        }
        return true
    }

    private func cruise(
        _ actor: ReferenceKey, state: DragonFlightState, world: any DragonFlightWorld
    ) {
        flights[actor] = DragonFlightRules.enterCruiseState(state)
        if state.phase == .acting {
            endGrab(of: actor, world: world)
        }
    }

    private func sitDown(
        _ actor: ReferenceKey, state: DragonFlightState, world: any DragonFlightWorld
    ) {
        let seated = DragonFlightRules.enterPerchState(state)
        guard !seated.events.isEmpty else { return }
        flights[actor] = seated.state
        world.moveFlying(
            actor, state: seated.state,
            inputs: DragonFlightGraphNames.inputs(seated.state, settings: settings)
        )
    }
}
