// The lists ahead of and behind the actor's own stack: a script package, the
// override list of a code-driven situation, and the default list
// (<https://ck.uesp.net/wiki/AI_Packages_Tab>, <https://ck.uesp.net/wiki/AddScriptPackage>).

import OpenSkyConditions
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyWorldConditionFunctions
public import OpenSkyWorldInterface
import OpenSkyWorldState

/// The one package `AddScriptPackage` gave the actor.
nonisolated struct ScriptPackageSlot: Equatable, Sendable {
    let package: FormID
    /// A package without "Must Complete" goes at the next evaluation after it was picked.
    let isConstrained: Bool
    var isPicked = false
}

nonisolated extension ActorPackageRuntime {
    /// Gives the actor a package that outranks all others until it is done. A second
    /// call replaces the first; nil removes it. False when the actor or package is unknown.
    @discardableResult
    mutating func setScriptPackage(
        _ package: FormID?, actor: ReferenceKey, clock: GameClock, context: ConditionContext
    ) -> Bool {
        guard actors[actor] != nil else { return false }
        if let package {
            guard let resolved = attempt({ try store.resolve(package) }) else { return false }
            actors[actor]?.scriptPackage = ScriptPackageSlot(
                package: package,
                isConstrained: resolved.package.general.flags.contains(.mustComplete)
            )
            actors[actor]?.completing = nil
        } else {
            actors[actor]?.scriptPackage = nil
        }
        reevaluate(actor: actor, clock: clock, context: context)
        return true
    }

    func scriptPackage(for actor: ReferenceKey) -> FormID? {
        actors[actor]?.scriptPackage?.package
    }

    /// Enters or leaves a code-driven situation. The actor picks again only when an
    /// override list could change its package.
    mutating func setSituation(
        _ situation: PackageSituation?, actor: ReferenceKey, clock: GameClock,
        context: () -> ConditionContext
    ) {
        guard let state = actors[actor], state.situation != situation else { return }
        actors[actor]?.situation = situation
        let listed = [state.situation, situation].compactMap(\.self)
            .contains { !overrideLists(of: state, in: $0).isEmpty }
        if listed {
            reevaluate(actor: actor, clock: clock, context: context())
        }
    }

    func situation(for actor: ReferenceKey) -> PackageSituation? {
        actors[actor]?.situation
    }

    public func source(for actor: ReferenceKey) -> PackageSource? {
        actors[actor]?.source
    }

    func packageLists(for actor: ReferenceKey) -> ActorPackageLists? {
        actors[actor]?.lists
    }

    /// A scene override is all the actor may run. Otherwise the script package, the
    /// situation's list, the alias stacks, the own stack, then the default list.
    func choose(
        for state: ActorState, clock: GameClock, context: inout ConditionContext,
        ranToday: Set<FormID>
    ) -> (package: ResolvedPackage, source: PackageSource)? {
        if let override = state.override {
            return select(
                stack: override.packages, clock: clock, context: &context, ranToday: ranToday
            ).map { ($0, .scene) }
        }
        if
            let script = state.scriptPackage,
            let package = attempt({ try store.resolve(script.package) })
        {
            return (package, .script)
        }
        let overrides = state.situation.map { situation in
            overrideLists(of: state, in: situation).map { ($0, PackageSource.situation(situation)) }
        } ?? []
        if state.situation == .combat, !overrides.isEmpty {
            // The combat list replaces the normal pick, unless that one ignores combat.
            let normal = choose(
                in: normalLists(of: state), clock: clock, context: &context, ranToday: ranToday
            )
            if normal?.package.package.general.flags.contains(.ignoreCombat) == true {
                return normal
            }
            return choose(in: overrides, clock: clock, context: &context, ranToday: ranToday)
                ?? normal
        }
        return choose(
            in: overrides + normalLists(of: state), clock: clock, context: &context,
            ranToday: ranToday
        )
    }

    /// The override lists of a situation in the order they are asked: each alias, then the
    /// actor's own.
    func overrideLists(of state: ActorState, in situation: PackageSituation) -> [[FormID]] {
        let aliases = state.aliasStacks.map { store.entries(of: $0.overrides[situation]) }
        return (aliases + [state.lists.overrides[situation] ?? []]).filter { !$0.isEmpty }
    }

    func hasOverrideLists(_ actor: ReferenceKey) -> Bool {
        actors[actor].map {
            !$0.lists.overrides.isEmpty || $0.aliasStacks.contains { !$0.overrides.isEmpty }
        } ?? false
    }

    private func normalLists(of state: ActorState) -> [([FormID], PackageSource)] {
        state.aliasStacks.map { ($0.packages, .alias) }
            + [(state.lists.own, .own), (state.lists.defaults, .defaults)]
    }

    private func choose(
        in lists: [([FormID], PackageSource)], clock: GameClock, context: inout ConditionContext,
        ranToday: Set<FormID>
    ) -> (package: ResolvedPackage, source: PackageSource)? {
        for (list, source) in lists where !list.isEmpty {
            if
                let package = select(
                    stack: list, clock: clock, context: &context, ranToday: ranToday
                )
            {
                return (package, source)
            }
        }
        return nil
    }
}

nonisolated extension ActorPackageRuntime.ActorState {
    /// Every package the actor may pick, for the next schedule edge.
    var allPackages: [FormID] {
        (override?.packages ?? []) + aliasStacks.flatMap(\.packages) + lists.own + lists.defaults
            + (situation.flatMap { lists.overrides[$0] } ?? [])
    }

    /// An unconstrained script package lasts until the next evaluation after it was picked.
    mutating func dropSpentScriptPackage() {
        guard let script = scriptPackage, script.isPicked, !script.isConstrained else { return }
        scriptPackage = nil
    }
}
