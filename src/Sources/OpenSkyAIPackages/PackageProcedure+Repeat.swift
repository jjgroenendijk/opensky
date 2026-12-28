// What the last step of a tree does after it succeeded: it keeps its state and is tested again
// at each update (docs/skyrim/ai/package-steps.md#a-repeat-of-the-last-step).

import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd

nonisolated extension PackageProcedureMachine {
    /// Kinds that walk back to their place once the actor is outside it.
    private static let returning: Set<PackageProcedureKind> = [
        .travel, .escort, .useWeapon, .useIdleMarker
    ]
    /// The smallest radius a Travel ends in (docs/skyrim/ai/package-schedules.md#travel-arrival).
    private static let smallestReach: Float = 35
    private static let smallestHeight: Float = 100

    /// Whether the machine must hear where its actor is after its success.
    var isRepeated: Bool {
        switch state {
        case .complete:
            Self.returning.contains(kind) || kind == .find || activatesActor
        case .seated:
            kind == .sit || kind == .sleep
        default:
            false
        }
    }

    /// The events that count after a success. Any other changes nothing.
    mutating func hearAfterSuccess(
        _ event: PackageProcedureEvent
    ) -> [PackageProcedureCommand] {
        guard state == .complete else { return [] }
        switch event {
        case let .repeated(feet, _):
            return repeatStep(at: feet)
        case let .placed(point, actor):
            return handlePlace(point, actor: actor)
        case let .sensed(senses):
            return repeatWatch(senses)
        case let .tick(delta):
            walkSeconds += delta
            return []
        case let .targetMoved(point) where activatesActor:
            movedTarget = point
            return []
        default:
            return []
        }
    }

    /// An actor that is out of its seat or bed walks back to it.
    mutating func sitAgain(sits: Bool) -> [PackageProcedureCommand] {
        isRepeated && !sits ? move(to: goal) : []
    }

    private mutating func repeatStep(at feet: SIMD3<Float>) -> [PackageProcedureCommand] {
        if activatesActor {
            return activateActorAgain(from: feet)
        }
        if kind == .find {
            state = .ready
            found = []
            return start()
        }
        guard Self.returning.contains(kind) else { return [] }
        if isOutside(feet) {
            return asksToWalkBack ? move(to: goal) : []
        }
        place.walkIsDone = false
        guard kind == .travel, let heading = placeReference?.endHeading else { return [] }
        return [.face(heading: heading)]
    }

    /// An escort asks again after a second. The others ask only once something moved the actor
    /// after its last walk ended.
    private var asksToWalkBack: Bool {
        kind == .escort ? walkSeconds >= Self.escortWalkSeconds : !place.walkIsDone
    }

    /// An escort whose walk ended is done once it stands in its goal.
    var waitsForGoal: Bool {
        kind == .escort && state == .waiting && place.walkIsDone
    }

    /// Only a place that the package names can be left.
    func isOutside(_ feet: SIMD3<Float>) -> Bool {
        guard setup.walks, setup.destination != nil || placeReference != nil else { return false }
        guard !place.isElsewhere else { return true }
        let offset = feet - goal
        let base = placeReference?.kind.smallestRadius ?? Self.smallestReach
        let reach = max(radius, base, Self.smallestReach)
        return simd_length(SIMD2(offset.x, offset.y)) > reach
            || abs(offset.z) > max(Self.smallestHeight, radius)
    }

    /// The target came near again, or went away.
    private mutating func repeatWatch(_ senses: PackageSenses) -> [PackageProcedureCommand] {
        guard let watched = senses.watched else { return [] }
        let distance = simd_distance(senses.actor, watched)
        let goesOn = switch kind {
        case .flee: setup.flag && distance < max(setup.far, Self.followSlack)
        case .escort: distance > max(setup.far, Self.followSlack)
        case .followTo: distance > max(setup.far, setup.near)
        default: false
        }
        guard goesOn else { return [] }
        state = .waiting
        return handleSenses(senses)
    }
}
