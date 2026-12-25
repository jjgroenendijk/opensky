// Schedule and condition package selection for resident actors. Event-driven: exact
// daily edges, a bounded game-time interval for other changes, and a readout seam.

import Foundation
public import OpenSkyConditions
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyWorldConditionFunctions
public import OpenSkyWorldInterface
public import OpenSkyWorldState

/// The packages a quest alias adds ahead of its actor's own stack, from the
/// highest-priority quest that holds the actor (<https://ck.uesp.net/wiki/Quest_Alias_Tab>).
nonisolated public struct PackageAliasStack: Equatable, Sendable {
    public let packages: [FormID]
    /// The quest whose aliases the package locations name.
    public let quest: FormID

    public init(packages: [FormID], quest: FormID) {
        self.packages = packages
        self.quest = quest
    }
}

nonisolated struct PackageHold: Equatable, Sendable {
    /// The quest whose aliases the package locations name.
    let aliasQuest: FormID?
}

nonisolated public struct ActorPackageRuntime {
    var onSelectionChanged: ((PackageActorReadout) -> Void)?

    let store: PackageStore
    let conditionFunctions: ConditionFunctionRegistry
    var actors: [ReferenceKey: ActorState] = [:]

    public init(store: PackageStore, conditionFunctions: ConditionFunctionRegistry) {
        self.store = store
        self.conditionFunctions = conditionFunctions
    }

    /// The base of each resident actor. A repeated key keeps its first entry,
    /// so the reconcile never traps on plugin data that places one actor twice.
    public static func residentBases(
        _ entries: [RuntimeReferenceEntry]
    ) -> [ReferenceKey: FormID] {
        var bases: [ReferenceKey: FormID] = [:]
        for entry in entries where bases[entry.key] == nil {
            if let actor = entry.placedActor {
                bases[entry.key] = actor.base
            }
        }
        return bases
    }

    /// `roll` is the actor's own leveled roll; nil rolls for its base.
    public mutating func register(
        actor: ReferenceKey, base: FormID, roll: LeveledRoll? = nil
    ) throws {
        actors[actor] = try ActorState(
            base: base, lists: store.packageLists(for: base, roll: roll)
        )
    }

    public mutating func unregister(actor: ReferenceKey) {
        actors.removeValue(forKey: actor)
    }

    /// `frameSeconds` is the real time since the last pass; it runs down each loaded actor's
    /// pick countdown.
    public mutating func advance(
        clock: GameClock,
        frameSeconds: Float = 0,
        context: (ReferenceKey) -> ConditionContext
    ) {
        for actor in actors.keys.sorted() {
            actors[actor]?.secondsUntilPick -= frameSeconds
            guard needsEvaluation(actor, at: clock) else { continue }
            reevaluate(actor: actor, clock: clock, context: context(actor))
        }
    }

    private func needsEvaluation(_ actor: ReferenceKey, at clock: GameClock) -> Bool {
        guard let state = actors[actor], !state.isSuspended, !state.isRidden else { return false }
        return state.needsEvaluation(at: clock)
    }

    /// Holds one actor out of scheduled selection, or releases it. A latch, not a saved
    /// procedure: on release the actor takes the package the schedule names now
    /// (`forceReevaluate(actor:clock:context:)`).
    public mutating func setSuspended(_ suspended: Bool, actor: ReferenceKey) {
        actors[actor]?.isSuspended = suspended
        actors[actor]?.isStanding = false
    }

    func isSuspended(_ actor: ReferenceKey) -> Bool {
        actors[actor]?.isSuspended ?? false
    }

    /// Runs `override`'s packages ahead of the actor's stack and picks one now.
    /// False when the actor is not simulated.
    @discardableResult
    public mutating func setOverride(
        _ override: PackageOverride,
        actor: ReferenceKey,
        clock: GameClock,
        context: ConditionContext
    ) -> Bool {
        guard actors[actor] != nil else { return false }
        guard actors[actor]?.override != override else { return true }
        actors[actor]?.noteReplaced(by: override.owner)
        actors[actor]?.override = override
        actors[actor]?.source = nil
        reevaluate(actor: actor, clock: clock, context: context)
        return true
    }

    /// Hands the actor back to its stack, when `owner` still holds it.
    public mutating func clearOverride(
        owner: PackageOverrideOwner,
        actor: ReferenceKey,
        clock: GameClock,
        context: ConditionContext
    ) {
        actors[actor]?.replacedOwners.removeAll { $0 == owner }
        guard actors[actor]?.override?.owner == owner else { return }
        actors[actor]?.override = nil
        reevaluate(actor: actor, clock: clock, context: context)
    }

    /// Keeps a "Must Complete" package current until its tree ends, whatever the schedule
    /// and conditions say (<https://ck.uesp.net/wiki/Package_Flags>). Nil lets it go.
    mutating func setCompleting(_ package: FormID?, actor: ReferenceKey) {
        actors[actor]?.completing = package
    }

    /// Notes whether the tree of the actor's current package has ended.
    mutating func setFinished(_ finished: Bool, actor: ReferenceKey) {
        actors[actor]?.hasFinished = finished
    }

    func completing(for actor: ReferenceKey) -> FormID? {
        actors[actor]?.completing
    }

    /// The actor's own package ended its tree: a "Must Complete" package lets go, and a
    /// "Once Per Day" package is not picked again within its day.
    mutating func packageEnded(
        actor: ReferenceKey, clock: GameClock, context: ConditionContext
    ) {
        actors[actor]?.completing = nil
        let ended = actors[actor]?.current?.package
        actors[actor]?.noteRan(ended, at: clock)
        if actors[actor]?.source == .script {
            actors[actor]?.scriptPackage = nil
        }
        reevaluate(actor: actor, clock: clock, context: context)
    }

    public func override(for actor: ReferenceKey) -> PackageOverride? {
        actors[actor]?.override
    }

    /// Puts `stack` ahead of the actor's own packages and picks one now when it changed.
    mutating func setAliasStack(
        _ stack: PackageAliasStack?,
        actor: ReferenceKey,
        clock: GameClock,
        context: () -> ConditionContext
    ) {
        guard actors[actor] != nil, actors[actor]?.aliasStack != stack else { return }
        actors[actor]?.aliasStack = stack
        reevaluate(actor: actor, clock: clock, context: context())
    }

    /// Set when a scene or a quest alias gave the actor its current package, so its
    /// procedure runs. Nil for a package of the actor's own.
    func hold(for actor: ReferenceKey) -> PackageHold? {
        guard let state = actors[actor], let current = state.current?.package.formID else {
            return nil
        }
        if let override = state.override {
            return PackageHold(aliasQuest: override.aliasQuest)
        }
        if let alias = state.aliasStack, state.source == .alias, alias.packages.contains(current) {
            return PackageHold(aliasQuest: alias.quest)
        }
        return nil
    }

    /// The quest whose alias holds the actor's package, if one does.
    public func holdingQuest(for actor: ReferenceKey) -> FormID? {
        hold(for: actor)?.aliasQuest
    }

    /// On-demand seam for the AI gate readout.
    public mutating func forceReevaluate(
        actor: ReferenceKey,
        clock: GameClock,
        context: ConditionContext
    ) {
        reevaluate(actor: actor, clock: clock, context: context)
    }

    public func currentPackage(for actor: ReferenceKey) -> ResolvedPackage? {
        actors[actor]?.current
    }

    public func readouts() -> [PackageActorReadout] {
        actors.keys.sorted().compactMap { actors[$0]?.readout(actor: $0) }
    }

    mutating func reevaluate(
        actor: ReferenceKey,
        clock: GameClock,
        context: ConditionContext
    ) {
        guard var state = actors[actor], !state.isRidden else { return }
        guard !state.holdsScenePackage else {
            // The actor makes no pick of its own in a scene.
            state.notePick(at: clock)
            actors[actor] = state
            return
        }
        var evaluationContext = context
        evaluationContext.subject = actor
        evaluationContext.clock = clock
        let before = state.current?.package
        let previous = before?.formID
        state.dropSpentScriptPackage()
        // A "Must Complete" package with a duration is let go when its time is over.
        let timeIsOver = before.map {
            $0.schedule.durationMinutes > 0 && !$0.schedule.matches(clock)
        } ?? false
        // A package the actor may no longer pick, such as one of a cleared alias, is let go.
        let offered = previous.map {
            state.allPackages.contains($0) || state.scriptPackage?.package == $0
        } ?? false
        if
            state.override != nil || state.completing != previous || !offered || timeIsOver
        {
            state.completing = nil
            let pick = choose(
                for: state, clock: clock, context: &evaluationContext,
                ranToday: state.ranToday(at: clock)
            )
            state.current = pick?.package
            state.source = pick?.source
            if pick?.source == .script {
                state.scriptPackage?.isPicked = true
            }
            // A package with a duration has run for the day once its time is over.
            if
                let before, before.schedule.durationMinutes > 0,
                pick?.package.package.formID != previous
            {
                state.noteRan(before, at: clock)
            }
        }
        state.notePick(at: clock)
        actors[actor] = state
        if previous != state.current?.package.formID {
            actors[actor]?.hasFinished = false
            onSelectionChanged?(state.readout(actor: actor))
        }
    }

    struct ActorState {
        let base: FormID
        let lists: ActorPackageLists
        var current: ResolvedPackage?
        var source: PackageSource?
        var situation: PackageSituation?
        var scriptPackage: ScriptPackageSlot?
        var lastEvaluationGameSeconds: Double?
        var secondsUntilPick = ActorPackageRuntime.loadedPickSeconds
        var isSuspended = false
        /// A rider is on it (docs/skyrim/ai/ai-process-levels.md#ridden-mounts).
        var isRidden = false
        /// It stands for the seconds after a conversation, until `EvaluatePackage` or their end.
        var isStanding = false
        /// The procedure tree of the current package has ended. A fight keeps it.
        var hasFinished = false
        var override: PackageOverride?
        /// The scene actions whose package another one replaced.
        var replacedOwners: [PackageOverrideOwner] = []
        var aliasStack: PackageAliasStack?
        var completing: FormID?
        /// The game day on which each "Once Per Day" package last ran
        /// (docs/skyrim/ai/package-schedules.md#when-to-pick-again).
        var oncePerDayDays: [FormID: Int] = [:]

        func ranToday(at clock: GameClock) -> Set<FormID> {
            Set(oncePerDayDays.filter { $0.value == clock.dayNumber }.keys)
        }

        mutating func noteRan(_ package: Package?, at clock: GameClock) {
            guard let package, package.general.flags.contains(.oncePerDay) else { return }
            oncePerDayDays[package.formID] = clock.dayNumber
        }

        /// The scene's package was picked when its action started
        /// (docs/skyrim/dialogue/scene-package-actions.md).
        var holdsScenePackage: Bool {
            override != nil && source == .scene && current != nil
        }

        mutating func noteReplaced(by owner: PackageOverrideOwner) {
            replacedOwners.removeAll { $0 == owner }
            if let old = override?.owner, old != owner {
                replacedOwners.append(old)
            }
        }

        mutating func notePick(at clock: GameClock) {
            lastEvaluationGameSeconds = clock.totalGameSeconds
            secondsUntilPick = ActorPackageRuntime.loadedPickSeconds
        }

        /// Another whole game hour, either way, or 15 real seconds make the actor pick again
        /// (docs/skyrim/ai/package-schedules.md#when-to-pick-again).
        func needsEvaluation(at clock: GameClock) -> Bool {
            guard let last = lastEvaluationGameSeconds else { return true }
            return Self.wholeHour(last) != Self.wholeHour(clock.totalGameSeconds)
                || secondsUntilPick <= 0
        }

        private static func wholeHour(_ seconds: Double) -> Double {
            (seconds / GameClock.secondsPerHour).rounded(.down)
        }

        func readout(actor: ReferenceKey) -> PackageActorReadout {
            PackageActorReadout(
                actor: actor,
                actorBase: base,
                currentPackage: current?.package.formID,
                editorID: current?.package.editorID,
                schedule: current?.package.schedule,
                procedure: current?.procedure,
                lastEvaluationGameSeconds: lastEvaluationGameSeconds,
                isSuspended: isSuspended,
                override: override?.owner
            )
        }
    }
}

nonisolated extension ActorPackageRuntime {
    /// A ridden mount makes no pick. Its next pass after the ride picks.
    mutating func setRidden(_ ridden: Bool, actor: ReferenceKey) {
        guard actors[actor] != nil, actors[actor]?.isRidden != ridden else { return }
        actors[actor]?.isRidden = ridden
        actors[actor]?.lastEvaluationGameSeconds = nil
    }

    /// A loaded actor checks its package list again this many real seconds after its last
    /// pick (docs/skyrim/ai/package-schedules.md#when-to-pick-again).
    static let loadedPickSeconds: Float = 15

    /// The same for one actor, for a pass that spreads its actors over frames.
    public mutating func advance(actor: ReferenceKey, clock: GameClock, context: ConditionContext) {
        guard needsEvaluation(actor, at: clock) else { return }
        reevaluate(actor: actor, clock: clock, context: context)
    }
}

nonisolated extension ActorPackageRuntime {
    /// A held actor now only stands: the next forced pick releases it.
    mutating func stand(_ actor: ReferenceKey) {
        actors[actor]?.isSuspended = true
        actors[actor]?.isStanding = true
    }

    func isStanding(_ actor: ReferenceKey) -> Bool {
        actors[actor]?.isStanding ?? false
    }

    /// The first package of `stack` whose schedule and conditions pass. A package of kind 18
    /// or 19 with a template also needs the template's conditions to pass.
    func select(
        stack: [FormID],
        clock: GameClock,
        context: inout ConditionContext,
        ranToday: Set<FormID>
    ) -> ResolvedPackage? {
        for id in stack where !ranToday.contains(id) {
            guard
                let package = attempt({ try store.resolve(id) }),
                package.package.schedule.matches(clock) else { continue }
            if passesConditions(package, context: &context) {
                return package
            }
        }
        return nil
    }

    /// The package's own conditions, and those of its template where they count.
    func passesConditions(
        _ package: ResolvedPackage, context: inout ConditionContext
    ) -> Bool {
        var evaluator = ConditionEvaluator(context: context)
        evaluator.context.functions = conditionFunctions
        evaluator.context.formIDTranslation = store.translation(of: package.package.formID)
        var outcome = evaluator.evaluate(package.package.conditions)
        if outcome.isTrue, let template = package.conditionTemplate {
            evaluator.context.formIDTranslation = store.translation(of: template.formID)
            outcome = evaluator.evaluate(template.conditions)
        }
        evaluator.context.formIDTranslation = context.formIDTranslation
        context = evaluator.context
        return outcome.isTrue
    }
}
