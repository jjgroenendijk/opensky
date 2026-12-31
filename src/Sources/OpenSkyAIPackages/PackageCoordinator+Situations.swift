// The situations that pick an override package list, the warnings guards give, and
// the script package slot. See docs/skyrim/ai/package-schedules.md, "Package lists".

import OpenSkyCombatInterface
import OpenSkyConditions
public import OpenSkyFormatsESM
import OpenSkyWorldConditionFunctions
import OpenSkyWorldInterface
import OpenSkyWorldState

extension PackageCoordinator {
    /// Whether `actor` is held out of scheduled selection.
    public func isSuspended(_ actor: ReferenceKey) -> Bool {
        runtime?.isSuspended(actor) ?? false
    }

    /// The counted warnings of each guard that warns an intruder now, for
    /// `GetTrespassWarningLevel`.
    public var trespassWarnings: [ReferenceKey: Int] {
        executions.compactMapValues { execution in
            execution.runner.runningMachines.filter(\.isWarning).map(\.guardWatch.warnings).max()
        }
    }

    /// The NPCs each guard may take for an intruder and each KeepAnEyeOn watches, so detection
    /// tracks the pairs. The player is always tracked.
    public var guardSuspects: [ReferenceKey: [ReferenceKey]] {
        executions.compactMapValues { execution in
            let suspects = execution.runner.runningMachines.flatMap(\.guardSuspects)
                .filter { $0 != .player }
            return suspects.isEmpty ? nil : suspects
        }
    }

    /// Only actors with an override list are asked, because the answer changes nothing
    /// for the others.
    func applySituations(
        to runtime: inout ActorPackageRuntime, clock: GameClock, delta: Float,
        context: () -> ConditionContext
    ) {
        guard let world else { return }
        let listed = runtime.actorsWithOverrideLists(among: registeredActors.keys.sorted())
        guard !listed.isEmpty else { return }
        let situations = spectators.remembering(
            world.packageSituations(of: listed), actors: listed, delta: delta
        )
        runtime.setSituations(
            (listed, situations), execution: { executions[$0] },
            clock: clock, context: context
        )
    }
}
