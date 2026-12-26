// What the quest aliases that hold an actor put ahead of its own packages.
// See docs/skyrim/ai/package-schedules.md#alias-packages.

import OpenSkyConditions
public import OpenSkyFormatsESM
public import OpenSkyWorldInterface
import OpenSkyWorldState

/// The packages one quest alias adds for its actor. An actor in several aliases has one each.
nonisolated public struct PackageAliasStack: Equatable, Sendable {
    public let packages: [FormID]
    /// The quest whose aliases the package locations name.
    public let quest: FormID
    public let alias: UInt32
    public let priority: UInt8
    /// The alias's `FLST` for each situation.
    public let overrides: [PackageSituation: FormID]

    public init(
        packages: [FormID], quest: FormID, alias: UInt32 = 0, priority: UInt8 = 0,
        overrides: [PackageSituation: FormID] = [:]
    ) {
        self.packages = packages
        self.quest = quest
        self.alias = alias
        self.priority = priority
        self.overrides = overrides
    }

    func isSameAlias(as other: Self) -> Bool {
        quest == other.quest && alias == other.alias
    }
}

nonisolated extension [PackageAliasStack] {
    /// The quest whose alias gives `package`: the first, because its list is tried first.
    func owner(of package: FormID) -> FormID? {
        first { $0.packages.contains(package) }?.quest
    }

    /// The aliases of `current`, where those held before keep their order.
    func updated(to current: Self) -> Self {
        var result = filter { current.contains($0) }
        for stack in current where !result.contains(where: stack.isSameAlias) {
            result.insert(stack, at: result.place(forPriority: stack.priority))
        }
        return result
    }

    /// Where an alias that takes the actor now goes: in front of the first alias of its own
    /// priority that halving the list meets.
    private func place(forPriority priority: UInt8) -> Int {
        var low = 0
        var high = count
        while low < high {
            let middle = (low + high) / 2
            if self[middle].priority == priority {
                return middle
            }
            if self[middle].priority > priority {
                low = middle + 1
            } else {
                high = middle
            }
        }
        return low
    }
}

nonisolated extension ActorPackageRuntime {
    /// Puts `stacks` ahead of the actor's own packages and picks one now when they changed.
    mutating func setAliasStacks(
        _ stacks: [PackageAliasStack],
        actor: ReferenceKey,
        clock: GameClock,
        context: () -> ConditionContext
    ) {
        guard let held = actors[actor]?.aliasStacks else { return }
        let ordered = held.updated(to: stacks)
        guard ordered != held else { return }
        actors[actor]?.aliasStacks = ordered
        reevaluate(actor: actor, clock: clock, context: context())
    }
}
