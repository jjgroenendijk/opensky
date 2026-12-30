// Where each loaded dragon flies next: a forced order, the combat land step an injury
// asks for, the fight's stage, or its package. See docs/skyrim/world/dragon-flight.md.

import OpenSkyWorldInterface
import simd

extension DragonFlightCoordinator {
    /// No forced order and no fight comes before the package.
    func fliesPackagePath(_ candidate: DragonFlightCandidate) -> Bool {
        candidate.packageFlight != nil && candidate.target == nil
            && orders[candidate.key] == nil && !candidate.isDead
    }

    /// The forced order, the fight, then the package. Without any the dragon lands. A
    /// death in the air waits until the dragon is down, so a dead dragon is on the ground.
    func goal(
        for candidate: DragonFlightCandidate, perches: [DragonPerch] = []
    ) -> DragonFlightGoal {
        if candidate.isDead {
            return .ground(nil)
        }
        if let order = orders[candidate.key] {
            return goal(for: candidate, order: order, perches: perches)
        }
        guard candidate.isAllowedToFly, candidate.canFlyHere else { return .ground(nil) }
        guard let target = candidate.target else {
            return candidate.packageFlight.map {
                goal(for: candidate, flight: $0, perches: perches)
            } ?? .ground(nil)
        }
        if candidate.isInjured, candidate.fight != nil {
            return combatLanding(for: candidate)
        }
        switch candidate.fight {
        case .air:
            return .circle(center: target, radius: candidate.orbitRadius)
        case .perch:
            let perch = DragonPerchRules.choose(perches, target: target, settings: settings)
            return perch.map(DragonFlightGoal.perch) ?? .hover(facing: target)
        case .ground: return .ground(target, .hasty)
        case nil: return .ground(nil)
        }
    }

    private func goal(
        for candidate: DragonFlightCandidate, order: DragonFlightOrder, perches: [DragonPerch]
    ) -> DragonFlightGoal {
        let home = homes[candidate.key] ?? candidate.feet
        switch order {
        case .takeOff: return .circle(center: home, radius: candidate.orbitRadius)
        case .land: return .ground(nil)
        case .hastyLand: return .ground(nil, .hasty)
        case .crashLand: return .ground(nil, .crash)
        case .perch:
            let perch = DragonPerchRules.nearest(perches, to: candidate.feet, settings: settings)
            return perch.map(DragonFlightGoal.perch) ?? .hover(facing: home)
        }
    }

    /// The combat land step's marker search range, flat: the combat landing-zone distance.
    static let landingZoneDistance: Float = 6000

    /// The forced marker at any distance, then the nearest marker in range of the player
    /// (injured) or the dragon, then the ground under the player or the dragon.
    func combatLanding(for candidate: DragonFlightCandidate) -> DragonFlightGoal {
        if let forced = candidate.forcedLandingMarker {
            return .ground(forced)
        }
        let origin = candidate.isInjured ? candidate.playerFeet ?? candidate.feet : candidate.feet
        func flat(_ point: SIMD3<Float>) -> Float {
            simd_length(SIMD2(point.x - origin.x, point.y - origin.y))
        }
        let nearest = landingMarkers
            .filter { flat($0.position) < Self.landingZoneDistance }
            .min { flat($0.position) < flat($1.position) }
        if let nearest {
            return .ground(nearest.position, nearest.isCrash ? .crash : .none)
        }
        return .ground(candidate.isInjured ? candidate.playerFeet : nil)
    }
}
