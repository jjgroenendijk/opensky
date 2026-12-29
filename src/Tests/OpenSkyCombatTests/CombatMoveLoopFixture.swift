// A movement loop that runs alone: a fighter with a sword of reach 141 and radii of 14 each,
// as in the table of docs/skyrim/combat/movement.md#distances.

@testable import OpenSkyCombat
@testable import OpenSkyCombatInterface
import OpenSkyConditions
import simd

@MainActor
struct CombatMoveLoopFixture {
    typealias Kind = CombatMoveOrder.Kind

    var loop = CombatMoveLoop()
    var random = ConditionRandom(seed: 5)
    var settings: CombatBehaviorSettings
    var inputs: CombatBehaviorInputs
    var isAttacking = false

    /// No chance passes unless `edit` raises it. The fighter holds its own place.
    init(
        distance: Float, style: CombatStyleTuning = .neutral,
        edit: (inout CombatBehaviorSettings) -> Void = { _ in }
    ) {
        settings = CombatBehaviorSettings.standard.tuned(by: style)
        settings.closeRange.circleChance = 0
        settings.closeRange.fallbackChance = 0
        settings.closeRange.backOffChance = 0
        settings.movement.distantCircleChance = 0
        settings.strafe.chance = 0
        edit(&settings)
        inputs = CombatBehaviorFixture.inputs(distance: distance)
        inputs.bodyRadii = 28
        inputs.actorRadius = 14
        inputs.targetYaw = 0
        inputs.place.own = CombatPlaceBook.Arc(centre: 0, halfWidth: 0.3)
    }

    /// The bow of an archer of a middle style.
    mutating func holdsBow() {
        inputs.moveDistances = CombatMoveDistances(
            reach: 1308, greatest: 4124, radii: 28, band: CombatRangedBand(low: 284, high: 1308)
        )
    }

    mutating func step(_ seconds: Float = 0.05) -> CombatMoveStep {
        loop.advance(
            by: seconds, inputs: inputs,
            rules: CombatMoveLoop.Rules(
                settings: settings, radii: CombatAdvanceRadii(inner: 0, outer: 128),
                approachPace: .run, isAttacking: isAttacking
            ),
            random: &random
        )
    }

    /// Runs until an order comes, and takes its walk. A refused one goes on to the next.
    mutating func walk(
        _ kind: Kind? = nil, limit: Float = 3
    ) -> CombatMoveOrder? {
        var time: Float = 0
        while time < limit {
            time += 0.05
            guard let order = step().order else { continue }
            guard kind == nil || order.kind == kind else {
                loop.note(accepted: false, retries: true)
                continue
            }
            loop.note(accepted: true, retries: true)
            inputs.pathPoint = order.way == .stand ? nil
                : order.points.first ?? inputs.targetPosition
            return order
        }
        return nil
    }
}

nonisolated extension CombatMoveOrder {
    var points: [SIMD3<Float>] {
        switch way {
        case let .straight(points, _): points
        case let .path(point): [point]
        case let .round(ways): ways.map(\.goal)
        case .place, .spot, .stand: []
        }
    }
}
