// Picks the take-off and landing clip whose way is clear.
// See docs/skyrim/world/dragon-landing.md.

import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd

extension DragonFlightCoordinator {
    /// The first take-off clip whose way is clear, or else the last. A clip with no flat
    /// travel climbs in place (docs/skyrim/world/dragon-landing.md#take-off).
    func takeOffClip(
        for candidate: DragonFlightCandidate, stopsHover: Bool, world: any DragonFlightWorld
    ) -> DragonLandingClip? {
        guard let state = flights[candidate.key] else { return nil }
        let action = stopsHover
            ? DragonFlightGraphNames.hoverStopAction : DragonFlightGraphNames.takeOffAction
        let clearance = DragonLandingClearance(radius: candidate.flightRadius) { [weak world] in
            world?.flightMaxHeight(at: $0)
        }
        let clip = clearance.takeOff(
            world.takeOffClips(for: candidate.key, action: action),
            from: state.feet, yaw: state.yaw, hoverStop: stopsHover
        )
        if let clip, !stopsHover {
            flights[candidate.key]?.takesOffVertically = clip.flatSpeed == 0
                && simd_length(clip.travel) > 1
        }
        return clip
    }

    /// The first landing clip whose way is clear, or else the last. Before the landing
    /// point is known, the first candidate stands in.
    func landingClip(
        for candidate: DragonFlightCandidate, perch: ReferenceKey?, state: DragonFlightState,
        world: any DragonFlightWorld
    ) -> DragonLandingClip? {
        let clips = world.landingClips(for: candidate.key, perch: perch)
        guard let point = state.landingPoint, let yaw = state.landingYaw else { return clips.first }
        let clearance = DragonLandingClearance(radius: candidate.flightRadius) { [weak world] in
            world?.flightMaxHeight(at: $0)
        }
        return clearance.landing(clips, at: point, yaw: yaw)
    }
}
