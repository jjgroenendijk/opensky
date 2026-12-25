// A change of process level keeps the running package: each step goes on in its other version,
// with its counts and timers (docs/skyrim/ai/ai-process-levels.md#choosing-the-level).

import OpenSkyWorldInterface

@MainActor extension PackageTreeRunner {
    /// Hands the running procedures to `host`: from the cheap versions to the full ones, or
    /// back. The places are read again, because each version sees other cells.
    mutating func changeLevel(host: inout some PackageTreeHost) -> [PackageTreeCommand] {
        mover = nil
        finishedSeats = [:]
        running.merge(held) { live, _ in live }
        held = [:]
        for node in runningNodes {
            guard let old = running[node] else { continue }
            let setup = old.machine.kind == .patrol
                ? old.setup : host.setup(for: old.leaf, objectLists: objectLists)
            var machine = PackageProcedureMachine(setup: setup.setup)
            machine.takeProgress(of: old.machine)
            guard old.machine.state != .complete else {
                machine.state = .complete
                running[node] = PackageRunningLeaf(leaf: old.leaf, machine: machine, setup: setup)
                continue
            }
            let produced = host.startsProcedures ? machine.goOn() : []
            running[node] = PackageRunningLeaf(leaf: old.leaf, machine: machine, setup: setup)
            collect(produced, from: node)
        }
        for node in runningNodes {
            settle(node, host: &host)
        }
        balance(host: &host)
        return drain()
    }
}

nonisolated extension PackageProcedureMachine {
    fileprivate mutating func takeProgress(of old: PackageProcedureMachine) {
        walksBack = old.walksBack
        pathIndex = old.pathIndex
        targetIndex = old.targetIndex
        activations = old.activations
        found = old.found
        random = old.random
        takenFood = old.takenFood
        barrage = old.barrage
        timer = old.timer
        place.reference = old.place.reference
        place.center = old.place.reference == nil ? nil : old.place.center
        if kind == .sandbox, old.sandbox.isRestored {
            sandbox = old.sandbox
            sandbox.isRestored = false
        } else if kind == .sandbox {
            sandbox.meals = old.sandbox.meals
            sandbox.nights = old.sandbox.nights
            sandbox.slotDay = old.sandbox.slotDay
            sandbox.servedSlot = old.sandbox.servedSlot
        }
        if kind == .wait, old.state == .waiting {
            state = .waiting
        }
    }

    /// Starts the full version where the cheap one stopped.
    fileprivate mutating func goOn() -> [PackageProcedureCommand] {
        switch kind {
        case .wait where state == .waiting: []
        case .sandbox where sandbox.resumes != nil: resumeSandbox()
        case .patrol where !setup.staticPathing: move(to: patrolGoal)
        default: start()
        }
    }
}
