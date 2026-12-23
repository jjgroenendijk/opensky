// The cheap procedures that follow, use, or speak to something.

import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldInterface

extension OffscreenStepper {
    /// Walks up when the target is farther than the maximum radius, and stops within the
    /// minimum one.
    mutating func follow(
        _ machine: PackageProcedureMachine, leaf: PackageProcedureLeaf
    ) -> OffscreenEnd? {
        guard
            let target = machine.setup.watched.flatMap(world.offscreenTarget(_:)),
            !target.isDead, !target.isGone
        else { return .failure }
        if
            leaf.kind == .followTo,
            let place = session.place(of: leaf, objectLists: objectLists), here.isInside(place)
        {
            return .success
        }
        let isFar = here.distance(to: target.place) > max(machine.setup.far, machine.setup.near)
        if isFar || walk != nil {
            go(to: target.place, within: machine.setup.near)
        }
        return nil
    }

    /// Waits while the one it escorts is in another space or farther than the distance.
    mutating func escort(
        _ machine: PackageProcedureMachine, leaf: PackageProcedureLeaf
    ) -> OffscreenEnd? {
        guard
            let place = session.place(of: leaf, objectLists: objectLists),
            let charge = machine.setup.watched.flatMap(world.offscreenTarget(_:))
        else { return .failure }
        let follows = !charge.isDead && !charge.isGone
        if here.isInside(place), !follows || charge.place.isInside(place) {
            return .success
        }
        let limit = max(machine.setup.far, PackageProcedureMachine.followSlack)
        if !here.isInside(place), !follows || here.distance(to: charge.place) <= limit {
            go(to: place, within: place.radius < OffscreenPlace.wholeCell ? place.reach : 0)
        }
        return nil
    }

    // MARK: - Activate

    /// docs/skyrim/ai/activate-procedure.md#low-process-levels
    mutating func activate(
        _ machine: inout PackageProcedureMachine, leaf: PackageProcedureLeaf
    ) -> OffscreenEnd? {
        guard machine.activationsLeft > 0 else { return .success }
        let targets = targets(of: machine, leaf: leaf)
        while targets.indices.contains(machine.targetIndex) {
            let key = targets[machine.targetIndex]
            if key == session.actor.key {
                let finds = machine.setup.finds
                let count = finds.indices.contains(machine.targetIndex)
                    ? finds[machine.targetIndex].count : 1
                machine.activations += min(machine.activationsLeft, count)
            } else if
                let target = world.offscreenTarget(key), !target.isGone,
                !hasNoRoute(to: target.place)
            {
                let extra = world.packageExtraReach(of: key)
                guard isInReach(target.place, extra: extra) else {
                    go(
                        to: target.place, within: PackageProcedureMachine.activateReach + extra
                    )
                    return nil
                }
                switch use(key, target: target, isNamed: isNamed(leaf)) {
                case .nothing: return nil
                case .passes: break
                case let .counts(count):
                    machine.activations += min(machine.activationsLeft, count)
                }
            }
            guard machine.activationsLeft > 0 else { return .success }
            machine.targetIndex += 1
        }
        return .failure
    }

    /// The last walk to `place` could not start, so its target is passed over.
    private mutating func hasNoRoute(to place: OffscreenPlace) -> Bool {
        guard let walk, walk.path == .noRoute, walk.leads(to: place) else { return false }
        self.walk = nil
        return true
    }

    private enum Use {
        /// The step goes on without a use.
        case nothing
        /// The next target is taken.
        case passes
        case counts(Int)
    }

    private func use(_ key: ReferenceKey, target: OffscreenTarget, isNamed: Bool) -> Use {
        switch target.place.reference?.kind {
        case .actor where key == .player && isNamed:
            if skip?.kind == .rest {
                world.stopPlayerRest()
            }
            return .nothing
        case .actor where isNamed:
            return .passes
        case .actor where !target.isDead:
            return .nothing
        case .furniture:
            return .counts(1)
        default:
            guard
                case let .activated(count) = world.packageAction(
                    .activate(key), actor: session.actor.key
                )
            else { return .counts(1) }
            return .counts(count)
        }
    }

    /// The step names its target itself; a Find's list holds what carries a wanted object.
    private func isNamed(_ leaf: PackageProcedureLeaf) -> Bool {
        leaf.inputIndexes.first.flatMap(\.self).flatMap { objectLists[$0] } == nil
    }

    private func isInReach(_ place: OffscreenPlace, extra: Float) -> Bool {
        guard here.space == place.space else { return false }
        let offset = here.point - place.point
        return (offset.x * offset.x + offset.y * offset.y).squareRoot()
            <= PackageProcedureMachine.activateReach + extra
            && abs(offset.z) <= PackageProcedureMachine.activateHeight + extra
    }

    // MARK: - Find, speech, and doors

    /// The world is not searched for an object or an object type.
    func find(_ machine: inout PackageProcedureMachine) -> OffscreenEnd? {
        guard let selector = machine.setup.selector else { return .failure }
        guard
            selector.kind != .objectID, selector.kind != .objectType,
            let reference = session.reference(of: selector)
        else { return nil }
        machine.found = [PackageFind(reference: reference)]
        return .success
    }

    func say(_ machine: PackageProcedureMachine) -> OffscreenEnd {
        if let topic = machine.setup.topic {
            world.sayOffscreen(topic, speaker: session.actor.key)
        }
        return .success
    }

    /// Away from its target the actor starts one walk, and the step does not wait for it.
    mutating func greet(_ machine: PackageProcedureMachine) -> OffscreenEnd {
        guard
            let key = machine.setup.targets.first ?? machine.setup.watched,
            let target = world.offscreenTarget(key), !target.isGone
        else { return .success }
        if here.distance(to: target.place) > PackageProcedureMachine.greetDistance {
            go(to: target.place, within: PackageProcedureMachine.greetDistance)
        } else if key != .player {
            _ = world.packageAction(.talk(to: key), actor: session.actor.key)
        }
        return .success
    }

    /// The low levels do not wait for strangers to leave.
    func setDoorsLocked(_ locks: Bool, machine: PackageProcedureMachine) -> OffscreenEnd {
        let result = world.packageAction(
            .setDoorsLocked(
                locks, warns: false, center: machine.center, radius: machine.radius
            ),
            actor: session.actor.key
        )
        return result == .failed ? .failure : .success
    }
}
