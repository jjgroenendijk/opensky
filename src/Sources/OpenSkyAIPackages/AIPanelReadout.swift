// The AI readout's lines, formatted in the engine target so a unit test can check them
// without a window. One namespace per provider seam; per-pair detection lines are
// `DetectionPairReadout.summaryLine`. See docs/skyrim/ai/navigation.md,
// docs/skyrim/ai/package-schedules.md and docs/skyrim/ai/detection.md.

import Foundation
import OpenSkyFormatsESM
import OpenSkyPhysics
import OpenSkyWorldInterface

/// The `AIActorStatsLabel` and `AIMovementStatsLabel` lines.
nonisolated enum AINavigationReadout: Sendable {
    /// What one move request answered, in the words the readout shows.
    static func moveResultText(_ result: NPCMoveCommandResult, actor: String) -> String {
        switch result {
        case .started:
            "Move: \(actor) is pathing to the crosshair point."
        case .actorNotResident:
            "Cannot move \(actor): it is no longer resident."
        case .immobile:
            "Cannot move \(actor): its race cannot move."
        case let .noPath(reason):
            "Cannot move \(actor): no navmesh path — \(missText(reason))."
        case .ridden:
            "Cannot move \(actor): the player rides it."
        case .dead:
            "Cannot move \(actor): it is dead."
        }
    }

    static func missText(_ miss: NavigationPathMiss) -> String {
        switch miss {
        case .startProjection: "the actor is not standing on the navmesh"
        case .targetProjection: "the crosshair point is not on the navmesh"
        case .disconnected: "no corridor connects the two"
        }
    }
}

/// The `AIPackageStatsLabel` lines: which package the schedule chose, and when.
nonisolated enum AIPackageReadout: Sendable {
    /// Where the current package's procedure is, such as
    /// `Procedure: patrol, moving, point 3 of 32`.
    static func procedureStateText(for machine: PackageProcedureMachine) -> String {
        var state = stateText(for: machine.state)
        if case .sandboxing = machine.state {
            unsafe state += String(format: ", %.2f game hours left", machine.sandbox.hoursLeft)
        }
        guard !machine.path.isEmpty else { return "Procedure: \(machine.kind.name), \(state)" }
        return "Procedure: \(machine.kind.name), \(state), point \(machine.pathIndex + 1) of "
            + "\(machine.path.count + 1)"
    }

    /// The tree's procedures that run at once, such as `Running: sit, wait`; nil for one.
    static func runningText(for machines: [PackageProcedureMachine]) -> String? {
        guard machines.count > 1 else { return nil }
        return "Running: " + machines.map { "\($0.kind.name) (\(stateText(for: $0.state)))" }
            .joined(separator: ", ")
    }

    static func stateText(for state: PackageProcedureState) -> String {
        switch state {
        case .complete: "done"
        case .failed: "failed"
        default: activeText(for: state)
        }
    }

    private static func activeText(for state: PackageProcedureState) -> String {
        switch state {
        case .ready: "ready"
        case .moving: "moving"
        case .idleStop: "pausing"
        case .eating: "eating"
        case .seated: "seated"
        case .waiting: "waiting"
        case .searching: "searching"
        case .acting, .preparing, .facing, .sittingDown: "acting"
        case let .sandboxing(activity): activity.rawValue
        case .rewalking, .blocked: "blocked"
        case .leavingPlace: "getting up"
        case .complete, .failed: "ended"
        }
    }

    /// Which package won for one actor, and which procedure it runs.
    static func selectionText(for package: PackageActorReadout) -> String {
        guard let current = package.currentPackage else {
            return "Package: none selected (base \(package.actorBase))"
        }
        let name = package.editorID ?? current.description
        let procedure = package.procedure.map(procedureText(for:)) ?? "no procedure"
        let evaluated = package.lastEvaluationGameSeconds.map {
            unsafe String(format: ", evaluated at %.0f game seconds", $0)
        } ?? ""
        let held = package.override.map { ", held by scene \($0.source) action \($0.slot)" } ?? ""
        return "Package: \(name) (\(current)), \(procedure)\(evaluated)\(held)"
    }

    static func procedureText(for procedure: PackageProcedureKind) -> String {
        if case let .unsupported(name) = procedure {
            return "unsupported (\(name))"
        }
        return procedure.name
    }
}
