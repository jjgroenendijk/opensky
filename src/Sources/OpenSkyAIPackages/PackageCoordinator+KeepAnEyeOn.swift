// What a KeepAnEyeOn senses of its targets, and the pursuit that runs on top of the actor's
// package (docs/skyrim/ai/hold-and-watch-procedures.md#keepaneyeon).

import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldInterface
import simd

/// An actor that follows a target its KeepAnEyeOn lost from sight.
nonisolated struct PackagePursuit: Equatable, Sendable {
    let actor: ReferenceKey
    let target: ReferenceKey
}

extension PackageCoordinator.CommandSteps {
    func watchSenses(
        of actor: ReferenceKey, machine: PackageProcedureMachine
    ) -> PackageSenses? {
        guard let world = host.world, let feet = world.packageActorPosition(actor) else {
            return nil
        }
        var senses = PackageSenses(
            actor: feet, watched: nil,
            watchedGait: machine.pursued.flatMap(world.packageActorGait)
        )
        senses.watchTargets = machine.setup.targets.compactMap { key in
            guard
                key != actor, world.packageReferenceKind(key) == .actor,
                world.packageActorActivity(key) != .dead,
                let point = world.packageActorPosition(key)
            else { return nil }
            var target = PackageWatchedTarget(key: key, point: point)
            target.isDown = world.packageActorIsDown(key)
            target.sight = world.packageSight(of: actor, toward: key)
            target.isInArea = isInside(machine.setup.observationArea, key, at: point)
            target.isInEndArea = isInside(machine.setup.pursuitEndArea, key, at: point)
            target.spacing = spacing(of: actor, behind: key, at: point)
            return target
        }
        return senses
    }

    private func isInside(
        _ area: PackageWatchArea?, _ target: ReferenceKey, at point: SIMD3<Float>
    ) -> Bool {
        guard let world = host.world else { return false }
        let space = world.packageActorSpace(target)
        switch area {
        case let .cell(cell)?:
            return space == .interior(cell)
        case let .place(place)?:
            guard SceneSpace.match(place.space, space) else { return false }
            let centre = place.reference
                .flatMap { world.packageActorPosition($0.key) } ?? place.point
            let radius = place.radius > 0
                ? Float(place.radius) : place.reference?.kind.smallestRadius ?? 0
            return simd_distance(point, centre) <= radius
        case nil:
            return false
        }
    }

    /// The distance of the follower before `actor`, both bodies, and the gap between two.
    private func spacing(
        of actor: ReferenceKey, behind target: ReferenceKey, at point: SIMD3<Float>
    ) -> Float {
        let line = host.pursuits.filter { $0.target == target }.map(\.actor)
        let place = line.firstIndex(of: actor) ?? line.endIndex
        guard
            place > 0, let world = host.world,
            let before = world.packageActorPosition(line[place - 1])
        else { return 0 }
        return simd_distance(before, point) + world.packageActorRadius(line[place - 1])
            + world.packageActorRadius(actor) + host.settings.follow.spaceBetweenFollowers
    }

    /// The sandbox beside the procedure stops for the pursuit, and picks anew after it.
    func answerPursuit(_ tagged: PackageTreeCommand, actor: ReferenceKey) {
        if case let .pursue(target) = tagged.command {
            host.pursuits.append(PackagePursuit(actor: actor, target: target))
            _ = host.world?.packageAction(.lookAt(target), actor: actor)
            stepOthers(than: tagged.leaf, of: actor, with: .interrupted)
        }
        if case .endPursuit = tagged.command {
            host.endPursuit(of: actor)
            guard let feet = host.world?.packageActorPosition(actor) else { return }
            stepOthers(than: tagged.leaf, of: actor, with: .resumed(at: feet))
        }
    }

    private func stepOthers(
        than leaf: Int, of actor: ReferenceKey, with event: PackageProcedureEvent
    ) {
        for other in host.executions[actor]?.runner.runningNodes ?? [] where other != leaf {
            host.step(actor, with: event, leaf: other)
        }
    }

    /// The pursuit goes with its procedure, whatever stopped that.
    func dropPursuit(of actor: ReferenceKey) {
        let runs = host.executions[actor]?.runner.runningMachines
            .contains { $0.kind == .keepAnEyeOn } == true
        if !runs {
            host.endPursuit(of: actor)
        }
    }
}

extension PackageCoordinator {
    func endPursuit(of actor: ReferenceKey) {
        guard let index = pursuits.firstIndex(where: { $0.actor == actor }) else { return }
        let pursuit = pursuits.remove(at: index)
        _ = world?.packageAction(.endLook(pursuit.target), actor: actor)
    }
}

extension PackageOverrideExecution {
    /// The procedure that pursues now; the others wait.
    var pursuingLeaf: Int? {
        runner.running.first { $0.value.machine.pursued != nil }?.key
    }
}
