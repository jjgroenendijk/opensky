// What `PackageCoordinator` asks of the package runtime, a running procedure, and the
// world, kept on those values so the coordinator only routes.

import OpenSkyConditions
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyWorldConditionFunctions
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

extension ActorPackageRuntime {
    /// True while the actor's current package has the Ignore Combat flag, or is a combat
    /// override package, which gets the flag on its running copy.
    func ignoresCombat(_ actor: ReferenceKey) -> Bool {
        currentPackage(for: actor).map { fights(actor, running: $0) } ?? false
    }

    /// Whether a fighting actor keeps running `package`: it has Ignore Combat, or it came from
    /// the combat override list with interrupt override 4, combat.
    func fights(_ actor: ReferenceKey, running package: ResolvedPackage) -> Bool {
        package.package.general.flags.contains(.ignoreCombat)
            || source(for: actor) == .situation(.combat)
            && package.package.general.isCombatOverride
    }

    nonisolated func mustComplete(_ package: ResolvedPackage) -> Bool {
        package.package.general.flags.contains(.mustComplete)
    }

    /// An own package that ended lets the schedule pick again, for its "Must Complete"
    /// and "Once Per Day" flags.
    func releasesWhenEnded(_ actor: ReferenceKey) -> Bool {
        guard let package = currentPackage(for: actor)?.package else { return false }
        return completing(for: actor) == package.formID
            || package.general.flags.contains(.oncePerDay)
    }

    /// The actors with an override list. Only they are asked for their situation,
    /// because the answer changes nothing for the others.
    func actorsWithOverrideLists(among actors: [ReferenceKey]) -> [ReferenceKey] {
        actors.filter(hasOverrideLists)
    }

    /// Sets each listed actor's situation. A guard warns while its machine has warned;
    /// a guard warn package then runs until its tree ends.
    mutating func setSituations(
        _ found: (actors: [ReferenceKey], situations: [ReferenceKey: PackageSituation]),
        execution: (ReferenceKey) -> PackageOverrideExecution?,
        clock: GameClock, context: () -> ConditionContext
    ) {
        for actor in found.actors {
            let running = execution(actor)
            let warns = running?.isWarning == true
                || (source(for: actor) == .situation(.guardWarn) && running?.runner.isOver != true)
            let situation = warns ? .guardWarn : found.situations[actor]
            setSituation(situation, actor: actor, clock: clock, context: context)
        }
    }

    /// Sets each actor's alias stacks. Every actor reads one context, because the loop
    /// changes only this runtime.
    mutating func setAliasStacks(
        _ stacks: [ReferenceKey: [PackageAliasStack]], actors: [ReferenceKey],
        clock: GameClock, context: () -> ConditionContext
    ) {
        var shared: ConditionContext?
        for actor in actors {
            setAliasStacks(stacks[actor] ?? [], actor: actor, clock: clock) {
                if let shared {
                    return shared
                }
                let live = context()
                shared = live
                return live
            }
        }
    }
}

extension PackageCoordinator {
    public func runsEnginePackage(_ actor: ReferenceKey) -> Bool {
        runtime?.isStanding(actor) == true || bumps.reactingActors.contains(actor)
            || executions[actor]?.isWarning == true
    }
}

extension PackageOverrideExecution {
    /// True while a running guard machine warns an intruder.
    var isWarning: Bool {
        warnedIntruder != nil
    }

    var warnedIntruder: ReferenceKey? {
        runner.runningMachines.lazy.compactMap(\.warnedIntruder).first
    }

    /// The running procedure's destination or centre.
    var runningPlace: SIMD3<Float>? {
        guard let leaf = runner.running.min(by: { $0.key < $1.key })?.value else { return nil }
        return leaf.machine.place.center ?? leaf.setup.setup.destination
            ?? leaf.setup.setup.center
    }

    /// The first running sandbox machine, if any.
    var sandboxMachine: PackageProcedureMachine? {
        runner.runningMachines.first { $0.kind == .sandbox }
    }

    /// The seat a sit command in `leaf` sits on.
    func seat(of leaf: Int) -> PackageSeat? {
        let running = runner.running[leaf]
        return running.map { $0.machine.sandbox.seat ?? $0.setup.seat }
            ?? runner.finishedSeats[leaf]
    }

    /// Whether a running procedure follows `leader`.
    func follows(_ leader: ReferenceKey) -> Bool {
        runner.running.values.contains { $0.machine.follows && $0.machine.setup.watched == leader }
    }

    /// A sandboxing leaf takes the idle runtime's marker as its next activity.
    func takesIdleMarkers(_ leaf: Int) -> Bool {
        let running = runner.running[leaf]
        return running?.leaf.kind == .sandbox
            && running?.setup.setup.sandbox?.usesIdleMarkers != false
    }
}

extension PackageProcedureMachine {
    var follows: Bool {
        kind == .follow || kind == .followTo
    }

    var isSandbox: Bool {
        kind == .sandbox
    }

    var isWandering: Bool {
        state == .sandboxing(.wandering)
    }

    /// A walking Travel or UseWeapon whose radius is above the base radius of its place is
    /// done where its path enters the radius. Any other Travel walks to the centre
    /// (docs/skyrim/ai/package-schedules.md#travel-arrival).
    /// A patrol point is reached within the patrol radius plus 50 across and 180 up or
    /// down, so a walker blocked just short of it goes on
    /// (docs/skyrim/ai/navigation.md#blocked-walks).
    func hasReachedArea(_ feet: SIMD3<Float>) -> Bool {
        guard !place.isElsewhere else { return false }
        // A static-pathing patrol is done only when its walk reaches the last marker.
        if kind == .patrol, setup.staticPathing {
            return false
        }
        if kind == .patrol, state == .moving {
            let goal = patrolGoal
            let across = simd_distance(SIMD2(feet.x, feet.y), SIMD2(goal.x, goal.y))
            return across <= radius + Self.patrolArrivalSlack
                && abs(feet.z - goal.z) <= Self.patrolHeightTolerance
        }
        if kind == .sandbox {
            return isBackAtCentre(feet)
        }
        if kind == .activate || kind == .acquire {
            return isInActivateReach(feet)
        }
        if kind == .escort {
            return waitsForGoal && !isOutside(feet)
        }
        let base = placeReference?.kind.smallestRadius ?? 0
        guard
            kind == .travel || kind == .useWeapon, state == .moving,
            radius > base else { return false }
        let goal = destination ?? center
        let across = simd_distance(SIMD2(feet.x, feet.y), SIMD2(goal.x, goal.y))
        return across <= radius - Self.areaMargin
            && abs(feet.z - goal.z) <= Self.areaHeightTolerance
    }

    private static let areaMargin: Float = 1
    static let areaHeightTolerance: Float = 180
    /// How closely the turn at the end of a Travel is asked for: `fDefaultAngleTolerance`.
    static let endHeadingTolerance: Float = 5 * .pi / 180
    static let patrolArrivalSlack: Float = 50
    static let patrolHeightTolerance: Float = 180

    /// The cylinder round the sandbox's place, with `fSandboxCylinderBottom` and
    /// `fSandboxCylinderTop` as its height.
    func idleArea(defaults: SandboxSettings) -> IdleSearchArea {
        let settings = setup.sandbox?.settings ?? defaults
        var area = IdleSearchArea(
            center: center, radius: searchRadius,
            height: settings.cylinderBottom ... max(settings.cylinderBottom, settings.cylinderTop),
            minimumStep: settings.interMarkerMinDistance
        )
        // The actor walks to a marker only after its sandbox picked it.
        area.allowsMarkers = sandbox.marker != nil
        area.wanted = sandbox.marker
        return area
    }
}

extension PackageWorld {
    /// The first location input of `package` that resolves, for `actor`.
    func firstLocation(of package: ResolvedPackage, actor: ReferenceKey) -> SIMD3<Float>? {
        let values = PackageOverrideExecution(package: package).values
        for index in values.keys.sorted() {
            guard
                case let .location(location)? = values[index],
                let place = packagePlace(of: location, actor: actor, aliasQuest: nil)
            else { continue }
            return place.point
        }
        return nil
    }

    /// Runs the package's begin, change, or end fragment.
    func reportProcedure(
        _ kind: PackageScriptEvent.Kind, actor: ReferenceKey, package: Package
    ) {
        packageProcedure(PackageScriptEvent(kind: kind, actor: actor, package: package))
    }
}
