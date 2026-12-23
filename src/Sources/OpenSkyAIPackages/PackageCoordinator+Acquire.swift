// An Acquire that fights for its item. The fight drops the actor's tree, and the step goes on
// with the same item after it (docs/skyrim/ai/find-procedure.md#taking-what-it-found).

import OpenSkyFormatsESM
import OpenSkyWorldInterface

extension PackageCoordinator {
    /// Keeps the tree of an actor that a fight takes from its Acquire. True when it is kept.
    func pausesSteps(of actor: ReferenceKey, _ execution: PackageOverrideExecution) -> Bool {
        guard
            world?.packageActorActivity(actor) == .fighting,
            execution.runner.runningMachines.contains(where: { $0.kind == .acquire })
        else { return false }
        var paused = execution
        paused.seat = nil
        pausedSteps[actor] = paused
        return true
    }

    /// The tree that a fight interrupted, when the actor still has its `package`. Another
    /// package loses the steps.
    func resumedSteps(of actor: ReferenceKey, package: FormID) -> PackageOverrideExecution? {
        guard let paused = pausedSteps.removeValue(forKey: actor) else { return nil }
        guard paused.package == package else {
            reportChange(of: paused.package, actor: actor)
            return nil
        }
        return paused
    }
}
