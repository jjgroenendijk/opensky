// The Acquire procedure: it goes through what a Find listed and takes what it may, until it
// has the wanted number (docs/skyrim/ai/find-procedure.md#taking-what-it-found).

import OpenSkyFormatsESM
import OpenSkyPhysics
import OpenSkyWorldInterface

/// What an Acquire lets its actor do to get an item.
nonisolated struct PackageAcquireRules: Equatable, Sendable {
    var steals = false
    var pickpockets = false
    var kills = false

    enum Way: Equatable, Sendable {
        /// The actor has it already.
        case has
        case walk
        case sneak
        case fight
    }

    /// Nil for a thing the actor may not take.
    func way(to find: PackageFind) -> Way? {
        switch find.place {
        case .ownInventory: .has
        case .free, .openHolder: .walk
        case .owned: steals ? .sneak : nil
        case .carried where pickpockets: .sneak
        case .carried: kills ? .fight : nil
        case .worn where kills: pickpockets ? .sneak : .fight
        case .worn: nil
        case .closedContainer: pickpockets || kills ? .walk : nil
        }
    }
}

nonisolated extension PackageProcedureMachine {
    /// Goes for the first thing from `first` on that the actor may take.
    mutating func acquire(from first: Int = 0) -> [PackageProcedureCommand] {
        for index in setup.finds.indices.dropFirst(first) where activationsLeft > 0 {
            let find = setup.finds[index]
            guard let way = setup.acquireRules.way(to: find) else { continue }
            if way == .has {
                countAcquired(find.count)
                continue
            }
            guard hasPoint(index) else { continue }
            targetIndex = index
            movedTarget = nil
            guard way != .fight else { return act(.attack(find.reference)) }
            return [.pace(way == .sneak ? .sneak : nil)] + move(to: goal)
        }
        state = activationsLeft > 0 ? .failed : .complete
        return []
    }

    private func hasPoint(_ index: Int) -> Bool {
        setup.targetPoints.indices.contains(index)
            ? setup.targetPoints[index] != nil : setup.destination != nil
    }

    private mutating func countAcquired(_ count: Int) {
        activations += min(activationsLeft, max(0, count))
    }

    /// The act at the end of the walk.
    mutating func takeFind() -> [PackageProcedureCommand] {
        guard setup.finds.indices.contains(targetIndex) else {
            state = .failed
            return []
        }
        return act(.take(setup.finds[targetIndex]))
    }

    mutating func acquireAnswered(_ result: PackageActionResult) -> [PackageProcedureCommand] {
        switch result {
        case .done:
            // The fight for the item has begun, and it replaces this package.
            state = .waiting
            return []
        case let .activated(count):
            countAcquired(count)
        default:
            break
        }
        return acquire(from: targetIndex + 1)
    }

    /// The next thing the actor may take, else the same walk again.
    mutating func acquireAfterBlockedWalk() -> [PackageProcedureCommand] {
        let (index, goal) = (targetIndex, lastGoal)
        let commands = acquire(from: targetIndex + 1)
        guard state == .failed else { return commands }
        targetIndex = index
        state = goal.map { .rewalking($0) } ?? .waiting
        return []
    }
}
