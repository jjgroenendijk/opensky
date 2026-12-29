// The close branch of the movement loop: closing in, taking a place, and the moves in range.
// See docs/skyrim/combat/movement.md#close-movement and
// docs/skyrim/formats/combat-style.md#close-range-movement.

import Foundation
import OpenSkyCombatInterface
import OpenSkyConditions
import simd

nonisolated extension CombatMoveLoop {
    /// Out of range, unless the fighter holds a place, stands in range now, and its bearing
    /// lies in that place.
    static func isOutOfRange(_ inputs: CombatBehaviorInputs, rules: Rules) -> Bool {
        let range = inputs.distances.greatest + rules.radii.inner
        guard inputs.distanceAheadInMelee > range else { return false }
        return !(inputs.distance <= range && inputs.place.holds(inputs.bearing, share: 1))
    }

    func closePass(
        _ inputs: CombatBehaviorInputs, rules: Rules, random: inout ConditionRandom
    ) -> [Kind] {
        if Self.isOutOfRange(inputs, rules: rules) {
            return [.fallBackToRanged, .advance, .surround, .distantCircle]
        }
        if inputs.place.isOutOfPosition(inputs.bearing) {
            return [.reposition, .surround]
        }
        let close = rules.settings.closeRange
        var passed: [Kind] = []
        if Self.roll(close.circleChance, &random) {
            passed.append(.circle)
        }
        if Self.roll(close.fallbackChance, &random) {
            passed.append(.fallBack)
        }
        if passed.count == 2, Self.roll(0.5, &random) {
            passed.reverse()
        }
        return passed + [.backOff]
    }

    // MARK: - Out of range, or out of position

    func startOutOfPlace(
        _ kind: Kind, inputs: CombatBehaviorInputs, rules: Rules, random: inout ConditionRandom
    ) -> Start {
        switch kind {
        case .fallBackToRanged:
            guard
                inputs.moves.holdsRangedItem, !inputs.targetMovesCloser, facesToStart(
                    inputs,
                    rules
                ),
                inputs.distance < CombatMoveDistances.rangedDistance else { return .failed }
            let goal = inputs.ownPoint(radius: CombatMoveDistances.rangedDistance)
            return .order(CombatMoveOrder(
                .fallBackToRanged, .straight([goal], leastLength: nil), pace: .fastWalk
            ))
        case .reposition where canBookHere(inputs):
            var step = CombatMoveStep()
            step.booksHere = true
            return .done(step)
        case .surround:
            return surround(inputs, rules: rules)
        case .distantCircle:
            return distantCircle(inputs, rules: rules, random: &random)
        default:
            return asked(kind, inputs: inputs, rules: rules).map { .order($0) } ?? .failed
        }
    }

    private func facesToStart(_ inputs: CombatBehaviorInputs, _ rules: Rules) -> Bool {
        inputs.facesTarget(within: rules.settings.closeRange.startFacingDegrees)
    }

    private func canBookHere(_ inputs: CombatBehaviorInputs) -> Bool {
        inputs.distance <= CombatPlaceInputs.greatestDistance
            && inputs.place.freeArc(at: inputs.bearing, distance: inputs.distance) != nil
    }

    /// The order of a walk that is asked again while it runs.
    func asked(_ kind: Kind, inputs: CombatBehaviorInputs, rules: Rules) -> CombatMoveOrder? {
        let reach = inputs.distances.reach
        switch kind {
        case .advance, .reposition, .chase:
            let distance = kind == .chase ? reach : reach + rules.radii.inner
            var order = CombatMoveOrder(kind, .place(distance: distance), pace: rules.approachPace)
            order.pacesByDistance = true
            return order
        case .surround:
            let ring = rules.settings.movement.surroundRing
            return CombatMoveOrder(
                .surround,
                .path(inputs.ownPoint(
                    radius: reach + rules.radii.inner + (ring.min + ring.max) / 2
                )),
                pace: .run
            )
        case .flank:
            return rules.settings.flank.flatMap { flank(inputs, settings: $0, rules: rules) }
        case .stalk:
            let goal = inputs.targetPoint(bearing: inputs.bearing, radius: reach)
            return CombatMoveOrder(.stalk, .path(goal), pace: .jog)
        default:
            return nil
        }
    }

    /// The pace of a move that follows the distance: only the advance and the chase sprint.
    static func pace(of kind: Kind, rules: Rules) -> CombatPace {
        kind == .flank && rules.approachPace.sprints ? .run : rules.approachPace
    }

    private func surround(_ inputs: CombatBehaviorInputs, rules: Rules) -> Start {
        let inner = inputs.distances.reach + rules.radii.inner
        let ring = rules.settings.movement.surroundRing
        guard
            let order = asked(.surround, inputs: inputs, rules: rules),
            case let .path(middle) = order.way,
            inputs.moves.targetArea?.holds(middle) != false,
            !(inner + ring.min ... inner + ring.max).contains(inputs.distance)
        else { return .failed }
        return .order(order)
    }

    private func distantCircle(
        _ inputs: CombatBehaviorInputs, rules: Rules, random: inout ConditionRandom
    ) -> Start {
        let movement = rules.settings.movement
        guard
            Self.roll(movement.distantCircleChance, &random), !inputs.moves.clipDrives,
            facesToStart(inputs, rules) else { return .failed }
        var degrees = movement.distantCircleAngle.lerp(Self.unit(&random))
        if inputs.targetIsPlayer {
            degrees *= movement.playerAngleMult
        }
        let least = movement.minimumArcRadii * inputs.actorRadius / max(inputs.distance, 1)
        let points = Self.sides(max(degrees * .pi / 180, least), &random).map {
            inputs.ownPoint(turnedBy: $0, radius: inputs.distance)
        }
        return .order(CombatMoveOrder(
            .distantCircle, .straight(points, leastLength: max(inputs.actorRadius, 64)),
            pace: .fastWalk
        ))
    }

    /// `angle` to both sides, the one drawn at even odds first.
    static func sides(_ angle: Float, _ random: inout ConditionRandom) -> [Float] {
        roll(0.5, &random) ? [angle, -angle] : [-angle, angle]
    }

    // MARK: - In range

    func startInRange(
        _ kind: Kind, inputs: CombatBehaviorInputs, rules: Rules, random: inout ConditionRandom
    ) -> Start {
        guard !inputs.moves.clipDrives, facesToStart(inputs, rules) else { return .failed }
        switch kind {
        case .circle:
            return circle(inputs, rules: rules, random: &random)
        case .fallBack:
            return fallBack(inputs, rules: rules)
        default:
            guard Self.roll(rules.settings.closeRange.backOffChance, &random) else {
                return .failed
            }
            return backOff(inputs, rules: rules)
        }
    }

    private func backOff(_ inputs: CombatBehaviorInputs, rules: Rules) -> Start {
        let goal = inputs.distances.reach + rules.radii.inner
        guard !inputs.targetMovesAway, inputs.distance < 0.75 * goal else { return .failed }
        return .order(CombatMoveOrder(
            .backOff, .straight([inputs.ownPoint(radius: goal)], leastLength: 64), pace: .fastWalk
        ))
    }

    func circle(
        _ inputs: CombatBehaviorInputs, rules: Rules, random: inout ConditionRandom
    ) -> Start {
        let close = rules.settings.closeRange
        let radius = max(inputs.distance, inputs.distances.reach)
        let span = max(0, close.circleAngleMax - close.circleAngleMin)
        var degrees = close.circleAngleMin + span * Self.unit(&random)
        if inputs.targetIsPlayer {
            degrees *= close.circleAnglePlayerMult
        }
        let least = inputs.actorRadius * close.circleMinDistanceRadiusMult
            / max(inputs.distance, 1)
        let angle = max(degrees * .pi / 180, least)
        guard angle <= close.circleAngleCap * .pi / 180 else { return .failed }
        let points = Self.sides(angle, &random)
            .map { inputs.ownPoint(turnedBy: $0, radius: radius) }
            .filter {
                inputs.offTargetFacing($0) <= close.circleTargetFacingDegrees * .pi / 180
            }
        guard !points.isEmpty else { return .failed }
        var order = CombatMoveOrder(
            .circle, .straight(points, leastLength: max(inputs.actorRadius, 64)), pace: .fastWalk
        )
        order.needsSight = true
        order.booksGoal = branch != .ranged
        return .order(order)
    }

    private func fallBack(_ inputs: CombatBehaviorInputs, rules: Rules) -> Start {
        let close = rules.settings.closeRange
        let goal = inputs.distances.reach + max(close.fallbackDistance, 2 * inputs.actorRadius)
        guard
            !inputs.targetMovesAway, goal > inputs.distance,
            inputs.offTargetFacing(inputs.actorPosition)
            <= close.fallbackTargetFacingDegrees * .pi / 180
        else { return .failed }
        return .order(CombatMoveOrder(
            .fallBack,
            .straight(
                [inputs.ownPoint(radius: goal)], leastLength: max(inputs.actorRadius, 64)
            ),
            pace: .fastWalk
        ))
    }
}

// MARK: - The end of a move

nonisolated extension CombatMoveLoop {
    /// The moves that end by where the target is: closing in, flanking, and standing.
    func approachOutcome(
        of running: Move, inputs: CombatBehaviorInputs, rules: Rules
    ) -> Outcome {
        switch running.kind {
        case .advance, .reposition:
            if let failed = running.failedSince {
                return clock - failed > Self.advanceFailSeconds ? .failedAdvance : .running
            }
            return walkedToPlace(
                running, inputs: inputs, distance: inputs.distances.reach + rules.radii.inner,
                share: CombatPlaceInputs.holdShare
            )
        case .chase:
            return walkedToPlace(
                running, inputs: inputs, distance: inputs.distances.reach, share: 1
            )
        case .flank:
            guard rules.approachPace.brakesHard else { return walked(running, inputs) }
            return walkedToPlace(
                running, inputs: inputs, distance: inputs.distances.reach, share: 1
            )
        case .stalk:
            return stalkOutcome(running, rules: rules)
        case .watch:
            let limit = rules.settings.flank?.watchSeconds ?? 0
            return clock - running.startedAt >= limit ? .ended : .running
        default:
            return walked(running, inputs)
        }
    }

    private func walked(_ running: Move, _ inputs: CombatBehaviorInputs) -> Outcome {
        running.isWalking && inputs.pathPoint == nil ? .ended : .running
    }

    /// The walk ends with its path, or early beside a target that stands, in the fighter's own
    /// place or where it can book one.
    private func walkedToPlace(
        _ running: Move, inputs: CombatBehaviorInputs, distance: Float, share: Float
    ) -> Outcome {
        guard walked(running, inputs) == .running else { return .ended }
        let velocity = SIMD2(inputs.targetVelocity.x, inputs.targetVelocity.y)
        guard
            running.isWalking, simd_length(velocity) < Self.stillTargetSpeed,
            inputs.distance < distance else { return .running }
        if inputs.place.holds(inputs.bearing, share: share) {
            return .ended
        }
        return canBookHere(inputs) ? .booked : .running
    }

    /// The straight moves: they end with their path, or by their own test.
    func stepOutcome(
        of running: Move, inputs: CombatBehaviorInputs, rules: Rules
    ) -> Outcome {
        let close = rules.settings.closeRange
        guard let pathPoint = inputs.pathPoint else {
            return running.kind == .fallBack ? .waits(close.fallbackWaitSeconds) : .ended
        }
        if running.kind == .goToAlly, inputs.moves.unseenSeconds == 0 {
            return .ended
        }
        guard clock >= running.nextCheck else { return .running }
        switch running.kind {
        case .backOff:
            return inputs.movesCloser ? .ended : .running
        case .circle:
            let nearest = SIMD2(
                pathPoint.x - inputs.targetPosition.x, pathPoint.y - inputs.targetPosition.y
            )
            let ends = inputs.distanceAhead3D
                > close.circleBreakDistance + inputs.distances.greatest
                || simd_length(nearest) < close.circlePathReachShare * inputs.distances.reach
            return ends ? .ended : .running
        case .fallBack:
            let isFar = inputs.distanceAhead3D
                > close.fallbackBreakDistance + inputs.distances.greatest
            return cancels(inputs, pathPoint, orWhen: isFar, settings: close)
                ? .waits(close.cancelledFallbackWaitSeconds) : .running
        case .fallBackToRanged:
            return cancels(inputs, pathPoint, orWhen: false, settings: close) ? .ended : .running
        case .toRange:
            return inputs.mayGoOn(toward: pathPoint) ? .running : .ended
        default:
            return .running
        }
    }

    /// A retreat is cancelled only away from its path point: when the fighter moves toward its
    /// target, or its path fails the 20 degree rule.
    private func cancels(
        _ inputs: CombatBehaviorInputs, _ pathPoint: SIMD3<Float>, orWhen isFar: Bool,
        settings: CombatCloseRangeSettings
    ) -> Bool {
        let way = pathPoint - inputs.actorPosition
        guard
            simd_length(SIMD2(way.x, way.y)) > settings.fallbackPathRadii * inputs.actorRadius
        else { return false }
        return isFar || inputs.movesCloser || !inputs.mayGoOn(toward: pathPoint)
    }
}
