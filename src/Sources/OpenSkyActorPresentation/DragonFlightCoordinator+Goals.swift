// Where each loaded dragon flies next: the landing a death, Dragonrend, or injury asks
// for, a forced order, the fight's stage, or its package. See docs/skyrim/world/dragon-flight.md.

import OpenSkyWorldInterface
import simd

extension DragonFlightCoordinator {
    /// Death, Dragonrend, the forced order, the fight, then the package. Without any the
    /// dragon lands.
    func goal(
        for candidate: DragonFlightCandidate, perches: [DragonPerch] = []
    ) -> DragonFlightGoal {
        if candidate.isDead {
            return .ground(nil, .crash)
        }
        if candidate.isRended {
            return .ground(nil, .hasty)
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
        let landing = DragonFlightGoal.ground(Self.landingPoint(near: target, from: candidate.feet))
        if candidate.isInjured, candidate.fight != nil {
            return landing
        }
        switch candidate.fight {
        case .air: return .circle(center: target, radius: candidate.orbitRadius)
        case .perch:
            let perch = DragonPerchRules.choose(perches, target: target, settings: settings)
            return perch.map(DragonFlightGoal.perch) ?? .hover(facing: target)
        case .ground: return landing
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

    /// Lands beside the target rather than on it, on the side the dragon comes from.
    static let landingDistance: Float = 600

    static func landingPoint(near target: SIMD3<Float>, from feet: SIMD3<Float>)
        -> SIMD3<Float>
    {
        let away = SIMD2(feet.x - target.x, feet.y - target.y)
        let length = simd_length(away)
        let direction = length > 1 ? away / length : SIMD2(1, 0)
        let point = SIMD2(target.x, target.y) + direction * landingDistance
        return SIMD3(point, target.z)
    }
}
