// The behaviour machines of the fight, held by reference. A machine is a large value and one
// step reads its phase many times, so the runtime reads and changes it in place.

import OpenSkyCombatInterface
public import OpenSkyFormatsESM

/// Holds one actor's machine.
@MainActor
final class CombatMachineBox {
    var machine: CombatBehaviorMachine

    init(_ machine: CombatBehaviorMachine) {
        self.machine = machine
    }

    // Read here, because a read through the box from outside copies the whole machine.

    var phase: CombatBehaviorPhase {
        machine.phase
    }

    var isEngaged: Bool {
        machine.phase.isEngaged
    }

    var isBashing: Bool {
        machine.isBashing
    }

    var pendingCast: CombatSpellOption? {
        machine.pendingCast
    }

    func chargedAttack(after seconds: Float) -> CombatSpellOption? {
        machine.chargedAttack(after: seconds)
    }
}

/// Puts the keys of one step in order, and sorts again only when they change.
struct CombatStepOrder {
    private var keys: [ReferenceKey] = []
    private var ordered: [ReferenceKey] = []

    mutating func sorted(_ current: [ReferenceKey]) -> [ReferenceKey] {
        if current != keys {
            keys = current
            ordered = current.sorted()
        }
        return ordered
    }
}

extension CombatLoopRuntime {
    /// One machine per actor that is fighting or has fought, keyed by actor. It copies every
    /// machine, so a step reads `machines` instead.
    public internal(set) var behaviors: [ReferenceKey: CombatBehaviorMachine] {
        get { machines.mapValues { $0.machine } }
        set { machines = newValue.mapValues { CombatMachineBox($0) } }
    }

    /// Changes `key`'s machine in place. An actor without one stays without.
    @discardableResult
    func updateBehavior<Result>(
        of key: ReferenceKey, _ change: (inout CombatBehaviorMachine) -> Result
    ) -> Result? {
        guard let box = machines[key] else { return nil }
        playerGroup = nil
        return change(&box.machine)
    }
}
