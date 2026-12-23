// What the running package of an actor says about its look and its body
// (docs/skyrim/animation/head-tracking.md, docs/skyrim/animation/body-turn.md).

public import OpenSkyFormatsESM
public import OpenSkyWorldInterface

extension PackageCoordinator {
    public func packageLook(of actor: ReferenceKey) -> PackageLook {
        (executions[actor]?.runner.runningMachines ?? []).reduce(into: .none) { look, machine in
            look.exact = look.exact ?? machine.exactLookTarget
            look.actor = look.actor ?? machine.lookActor
            if look.bodyTurn == .always {
                look.bodyTurn = machine.bodyTurn
                look.place = machine.setup.placeReference?.key
            }
        }
    }
}

nonisolated extension PackageProcedureMachine {
    /// The target of a shout or spell step. A weapon step sets its look itself.
    var exactLookTarget: ReferenceKey? {
        switch kind {
        case .shout, .useMagic: setup.targets.first
        default: nil
        }
    }

    /// The leader of a Follow, or the target of an Activate.
    var lookActor: ReferenceKey? {
        switch kind {
        case .follow, .followTo: setup.watched
        case .activate: setup.targets.indices.contains(targetIndex)
            ? setup.targets[targetIndex] : nil
        default: nil
        }
    }

    var bodyTurn: PackageBodyTurn {
        switch kind {
        case .activate, .dialogueActivate, .useWeapon: .never
        case .find, .escort, .wander: .whileStill
        case .sandbox: sandbox.seat == nil ? .whileStill : .never
        case .travel, .patrol, .guardArea: .unlessPlaceHolds
        default: .always
        }
    }
}
