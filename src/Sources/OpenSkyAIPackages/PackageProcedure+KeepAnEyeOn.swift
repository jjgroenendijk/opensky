// KeepAnEyeOn: a target that goes out of sight is followed until the actor sees it again
// (docs/skyrim/ai/hold-and-watch-procedures.md#keepaneyeon).

public import OpenSkyFormatsESM
import OpenSkyPhysics
import OpenSkyWorldInterface
import simd

/// The observation area or the end pursuit area: a whole cell, or a place with a radius.
nonisolated enum PackageWatchArea: Equatable, Sendable {
    case cell(FormID)
    case place(PackagePlace)
}

/// What an actor knows of another actor by its own detection.
nonisolated public struct PackageSight: Equatable, Sendable {
    /// It detected the target at least once.
    public var wasDetected = false
    public var hasLineOfSight = false
    public var isInViewCone = false

    public init(
        wasDetected: Bool = false, hasLineOfSight: Bool = false, isInViewCone: Bool = false
    ) {
        self.wasDetected = wasDetected
        self.hasLineOfSight = hasLineOfSight
        self.isInViewCone = isInViewCone
    }

    var isInView: Bool {
        hasLineOfSight && isInViewCone
    }
}

/// One target of a KeepAnEyeOn. A target that is dead, disabled, or deleted has none.
nonisolated struct PackageWatchedTarget: Equatable, Sendable {
    let key: ReferenceKey
    let point: SIMD3<Float>
    var isDown = false
    var sight = PackageSight()
    var isInArea = false
    var isInEndArea = false
    /// How near the actor may stand behind the other followers of the target.
    var spacing: Float = 0
}

nonisolated extension PackageProcedureMachine {
    /// How near the actor follows, between the two positions.
    static let pursuitDistance: Float = 150

    mutating func startWatching() -> [PackageProcedureCommand] {
        guard setup.observationArea != nil else {
            state = .failed
            return []
        }
        state = .waiting
        guardSuspects = setup.targets
        return []
    }

    mutating func keepAnEye(
        on targets: [PackageWatchedTarget], from actor: SIMD3<Float>, gait: LocomotionGait?
    ) -> [PackageProcedureCommand] {
        guard let pursued else {
            let lost = targets.first {
                !$0.isDown && $0.isInArea && !$0.isInEndArea && $0.sight.wasDetected
                    && !$0.sight.hasLineOfSight
            }
            guard let lost else { return [] }
            pursued = lost.key
            lastGoal = nil
            pace = nil
            return [.pursue(lost.key)] + walk(after: lost, from: actor, gait: gait)
        }
        guard let target = targets.first(where: { $0.key == pursued }) else {
            return endPursuit()
        }
        if target.sight.isInView {
            return stand()
        }
        if target.isInEndArea || !target.isInArea {
            return endPursuit()
        }
        return walk(after: target, from: actor, gait: gait)
    }

    /// The normal package goes on, and a new pursuit can start at the next update.
    private mutating func endPursuit() -> [PackageProcedureCommand] {
        let ends = pursued.map { [PackageProcedureCommand.endPursuit($0)] } ?? []
        pursued = nil
        return stand() + ends
    }

    private mutating func stand() -> [PackageProcedureCommand] {
        lastGoal = nil
        guard state == .moving else { return [] }
        state = .waiting
        return [.stop]
    }

    private mutating func walk(
        after target: PackageWatchedTarget, from actor: SIMD3<Float>, gait: LocomotionGait?
    ) -> [PackageProcedureCommand] {
        let distance = simd_distance(actor, target.point)
        guard distance > max(Self.pursuitDistance, target.spacing) else { return stand() }
        let next = Self.followGait(distance: distance, targetGait: gait)
        let moved = lastGoal.map { simd_distance($0, target.point) > Self.followSlack } ?? true
        guard moved || (state == .moving && next != pace) else { return [] }
        pace = next
        return [.pace(next)] + move(to: target.point)
    }

    /// Another package runs on top of this one for a while: the sandbox lets go of what it uses.
    mutating func handleInterruption() -> [PackageProcedureCommand] {
        guard kind == .sandbox else { return [] }
        let commands: [PackageProcedureCommand] = if case let .sandboxing(activity) = state {
            endSandboxActivity(activity)
        } else {
            leaveSandboxPlace() + [.stop]
        }
        sandbox.goesBack = nil
        state = .waiting
        return commands
    }

    mutating func handleResumption(at feet: SIMD3<Float>) -> [PackageProcedureCommand] {
        guard kind == .sandbox, state == .waiting else { return [] }
        sandbox.feet = feet
        sandbox.offersSecondsLeft = 0
        return isInPlace(feet) ? seekActivities() : returnToCentre()
    }
}

extension PackageProcedureInputs {
    /// Positions of the two areas in the `PKC2` list of a KeepAnEyeOn.
    private static let observationArea = 1
    private static let pursuitEndArea = 2

    func watchSetup(
        _ base: PackageProcedureSetup, resolver: some PackageInputResolving
    ) -> PackageProcedureSetup {
        var setup = base
        setup.observationArea = watchArea(at: Self.observationArea, resolver: resolver)
        setup.pursuitEndArea = watchArea(at: Self.pursuitEndArea, resolver: resolver)
        return setup
    }

    private func watchArea(
        at position: Int, resolver: some PackageInputResolving
    ) -> PackageWatchArea? {
        if
            case let .location(location)? = value(at: position), location.kind == .inCell,
            let cell = location.formID
        {
            return .cell(cell)
        }
        return place(at: position, resolver: resolver).map { .place($0) }
    }
}
