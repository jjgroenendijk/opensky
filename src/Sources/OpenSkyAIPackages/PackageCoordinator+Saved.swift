// The running packages in a save. See docs/opensky/formats/save-actor-chunks.md.

public import OpenSkyFormatsESM
import OpenSkyWorldInterface
public import OpenSkyWorldState

extension PackageCoordinator {
    /// Where each loaded actor is in its package, for a save.
    public func savedRuns() -> [ReferenceKey: SavedPackageRun] {
        let running = executions.compactMapValues { $0.runner.progress(of: $0.package) }
        return waitingRuns.merging(running) { _, running in running }
    }

    /// A loaded save gives each actor its place in its package. The actor takes it when that
    /// package is its current one. Call it after `sessionReplaced()`.
    public func resumeRuns(_ runs: [ReferenceKey: SavedPackageRun]) {
        waitingRuns = runs
    }

    /// The execution a save left the actor in, or nil when the actor now has another package.
    func resumedExecution(
        of actor: ReferenceKey, as fresh: PackageOverrideExecution,
        host session: inout PackageTreeSession
    ) -> PackageOverrideExecution? {
        guard
            let saved = waitingRuns.removeValue(forKey: actor), saved.package == fresh.package
        else { return nil }
        var execution = fresh
        return execution.runner.resume(saved, host: &session) ? execution : nil
    }

    /// The actors of the replaced world leave before those of the save come. An actor of both
    /// keeps its place for the second time.
    func keepRun(of actor: ReferenceKey, from execution: PackageOverrideExecution) {
        if let run = execution.runner.progress(of: execution.package) {
            waitingRuns[actor] = run
        }
    }
}
