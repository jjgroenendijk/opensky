// The area a HoldPosition package gives its actor for a fight. The fight drops the actor's
// tree, so the coordinator keeps the procedure until the package starts again
// (docs/skyrim/ai/hold-and-watch-procedures.md#holdposition).

public import OpenSkyCombatInterface
public import OpenSkyFormatsESM
import OpenSkyWorldInterface

/// A HoldPosition that a fight interrupted.
nonisolated struct PackageHeldPosition: Equatable, Sendable {
    let package: FormID
    let machine: PackageProcedureMachine
}

extension PackageCoordinator {
    /// The area that holds `actor` in a fight, with its centre read now.
    public func combatHoldPlace(of actor: ReferenceKey) -> CombatHoldPlace? {
        guard let world, let held = heldPosition(of: actor) else { return nil }
        let machine = held.machine
        let reference = machine.placeReference?.key
        let centre = reference.map {
            world.packageActorPosition($0)
                ?? CommandSteps(host: self).unloadedPlace(of: machine, actor: actor)
        } ?? machine.center
        return CombatHoldPlace(
            package: held.package, centre: centre, radius: machine.radius, reference: reference
        )
    }

    private func heldPosition(of actor: ReferenceKey) -> PackageHeldPosition? {
        if let execution = executions[actor] {
            return execution.heldPosition
        }
        guard
            let kept = heldPositions[actor],
            runtime?.currentPackage(for: actor)?.package.formID == kept.package
        else { return nil }
        return kept
    }

    func keepHeldPosition(of actor: ReferenceKey, from execution: PackageOverrideExecution) {
        let fights = world?.packageActorActivity(actor) == .fighting
        heldPositions[actor] = fights ? execution.heldPosition : nil
    }
}

extension PackageOverrideExecution {
    var heldPosition: PackageHeldPosition? {
        runner.runningMachines.first { $0.kind == .holdPosition }
            .map { PackageHeldPosition(package: package, machine: $0) }
    }
}
