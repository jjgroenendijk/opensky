import Foundation
public import OpenSkyConditions
public import OpenSkyFormatsESM

nonisolated public struct PackageConditionResolution: ConditionResolution, Sendable {
    public static let empty = PackageConditionResolution(facts: nil)

    private let facts: [ReferenceKey: ActorPackageFacts]?

    public init(facts: [ReferenceKey: ActorPackageFacts]?) {
        self.facts = facts
    }

    /// Nil when nothing was wired; an actor with no package reads as `.some(nil)`.
    public func facts(of actor: ReferenceKey) -> ActorPackageFacts?? {
        guard let facts else { return nil }
        return .some(facts[actor])
    }

    /// The same with the packages the game makes itself, which are no forms, in place of the
    /// actor's own. A dead actor has none.
    public func with(
        gameSteps: [ReferenceKey: PackageStepNumber], isDead: (ReferenceKey) -> Bool
    ) -> PackageConditionResolution {
        guard var facts else { return self }
        for (actor, step) in gameSteps {
            facts[actor] = ActorPackageFacts(package: FormID(0), step: step)
        }
        return PackageConditionResolution(facts: facts.filter { !isDead($0.key) })
    }
}

/// The step `GetCurrentAIProcedure` answers. See
/// docs/skyrim/scripting/condition-functions-states.md#the-current-procedure.
nonisolated public enum PackageStepNumber: Int, Equatable, Sendable {
    /// The procedure tree of a plugin package runs.
    case running = -1
    /// A package made by the game walks to its place.
    case travel = 0
    case examineBody = 6
    case watchFight = 9
    case follow = 11
    case pursue = 15
    case flee = 16
    case done = 17
    case vampireFeed = 29
    case cannibalFeed = 50
}

/// The package one actor runs now, as the package functions see it.
nonisolated public struct ActorPackageFacts: Equatable, Sendable {
    public var package: FormID
    public var step: PackageStepNumber
    /// The running package's data inputs, by their `UNAM` index.
    public var dataInputs: [Int8: Package.DataValue]
    /// Data indices whose location the actor stands inside.
    public var withinLocations: Set<Int8>
    /// The `PKDT` interrupt flags.
    public var interruptFlags: UInt16

    public init(
        package: FormID,
        step: PackageStepNumber = .running,
        dataInputs: [Int8: Package.DataValue] = [:],
        withinLocations: Set<Int8> = [],
        interruptFlags: UInt16 = 0
    ) {
        self.package = package
        self.step = step
        self.dataInputs = dataInputs
        self.withinLocations = withinLocations
        self.interruptFlags = interruptFlags
    }

    /// xEdit `wbPKDTInterruptFlags` bit 9, "World Interactions".
    package static let worldInteractions: UInt16 = 0x200
}
