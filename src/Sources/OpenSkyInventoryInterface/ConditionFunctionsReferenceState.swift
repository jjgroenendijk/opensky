// Reference-state condition functions, indices from xEdit wbDefinitionsTES5.pas: 5
// GetLocked, 65 GetLockLevel, 157 GetOpenState, 624 GetInContainer, 718 IsUnlockedDoor, 726
// DoesNotExist. See docs/skyrim/scripting/condition-functions-world.md#reference-state.

import Foundation
public import OpenSkyConditions
public import OpenSkyFormatsESM

/// One placed reference as these functions see it: plugin baseline plus runtime deltas.
nonisolated public struct ReferenceConditionFacts: Equatable, Sendable {
    /// Nil when the reference has no lock.
    public var lock: ReferenceLockState?
    /// The level a leveled lock shows; nil shows the stored one.
    public var shownLockLevel: UInt8?
    public var isOpen: Bool
    /// A DOOR base.
    public var isDoor: Bool
    /// Picked up or otherwise deleted at runtime.
    public var isDeleted: Bool
    /// An activator, a container, or a door.
    public var canOpen: Bool
    /// The `GetOpenState` code of a door that its mesh moves; nil for any other reference.
    public var movingDoorState: Int32?

    public init(
        lock: ReferenceLockState? = nil,
        shownLockLevel: UInt8? = nil,
        isOpen: Bool = false,
        isDoor: Bool = false,
        isDeleted: Bool = false,
        canOpen: Bool = true
    ) {
        self.lock = lock
        self.shownLockLevel = shownLockLevel
        self.isOpen = isOpen
        self.isDoor = isDoor
        self.isDeleted = isDeleted
        self.canOpen = canOpen
    }

    /// `GetOpenState` codes: 1 open, 2 opening, 3 closed, 4 closing, and 0 for a reference
    /// that cannot open.
    public var openState: Float {
        guard canOpen else { return 0 }
        return movingDoorState.map(Float.init) ?? (isOpen ? 1 : 3)
    }
}

nonisolated public struct ReferenceConditionResolution: ConditionResolution, Sendable {
    public static let empty = ReferenceConditionResolution(facts: nil)

    private let facts: [ReferenceKey: ReferenceConditionFacts]?
    private let lookup: (@MainActor @Sendable (ReferenceKey) -> ReferenceConditionFacts?)?
    private let holders: [ReferenceKey: ReferenceKey]
    /// Whether a holder has the item of a reference that the game still keeps.
    private let keeper: (@MainActor @Sendable (ReferenceKey, ReferenceKey) -> Bool)?

    /// `holders` names the holder of each kept reference.
    public init(
        facts: [ReferenceKey: ReferenceConditionFacts]?, holders: [ReferenceKey: ReferenceKey] = [:]
    ) {
        self.facts = facts
        self.holders = holders
        lookup = nil
        keeper = nil
    }

    /// Reads one reference when a condition asks, so a context build walks no references.
    /// Conditions run on the main actor, as the whole simulation does.
    public init(
        holds: @escaping @MainActor @Sendable (ReferenceKey, ReferenceKey) -> Bool,
        lookup: @escaping @MainActor @Sendable (ReferenceKey) -> ReferenceConditionFacts?
    ) {
        facts = nil
        holders = [:]
        self.lookup = lookup
        keeper = holds
    }

    func holds(_ holder: ReferenceKey, itemOf reference: ReferenceKey) -> Bool {
        guard let keeper else { return holders[reference] == holder }
        return MainActor.assumeIsolated { keeper(holder, reference) }
    }

    func facts(of key: ReferenceKey) -> ReferenceConditionFacts? {
        if let facts {
            return facts[key]
        }
        guard let lookup else { return nil }
        return MainActor.assumeIsolated { lookup(key) }
    }
}

nonisolated public enum ConditionFunctionsReferenceState {
    public static func installReferenceState(_ registry: inout ConditionFunctionRegistry) {
        registry.register(ConditionFunction(index: 5, name: "GetLocked") { call in
            referenceFacts(call) { ConditionFunctions.isTrue($0.lock?.isLocked == true) }
        })
        // The lock a perk question binds wins; any other reference answers from its own
        // state, and 0 with no lock, as the Papyrus native does.
        registry.register(ConditionFunction(index: 65, name: "GetLockLevel") { call in
            call.referenceKey().flatMap { key in
                if let bound = call.context.locks.level(of: key) {
                    return .success(Float(bound))
                }
                return referenceFacts(call) { Float($0.shownLockLevel ?? $0.lock?.level ?? 0) }
            }
        })
        registry.register(ConditionFunction(index: 157, name: "GetOpenState") { call in
            referenceFacts(call) { $0.openState }
        })
        registry.register(ConditionFunction(index: 718, name: "IsUnlockedDoor") { call in
            referenceFacts(call) {
                ConditionFunctions.isTrue($0.isDoor && $0.lock?.isLocked != true)
            }
        })
        registry.register(ConditionFunction(index: 726, name: "DoesNotExist") { call in
            referenceFacts(call) { ConditionFunctions.isTrue($0.isDeleted) }
        })
        registry.register(ConditionFunction(
            index: 624, name: "GetInContainer", parameter1: .formID
        ) { call in
            guard let holder = ConditionFunctions.parameterKey(call, call.parameter1)
            else { return .failure(.unresolvedParameter(624)) }
            return keptReference(call).map { reference in
                ConditionFunctions.isTrue(
                    call.context[resolution: ReferenceConditionResolution.self]
                        .holds(holder, itemOf: reference)
                )
            }
        })
    }

    /// The game keeps a reference in an inventory while its cell is not loaded too.
    private static func keptReference(
        _ call: ConditionCall
    ) -> Result<ReferenceKey, ConditionFailure> {
        let loaded = call.referenceKey()
        guard
            case .failure = loaded, call.condition.runOn == .reference,
            let key = ConditionFunctions.key(of: call.condition.reference, call)
        else { return loaded }
        return .success(key)
    }

    private static func referenceFacts(
        _ call: ConditionCall,
        read: (ReferenceConditionFacts) -> Float
    ) -> Result<Float, ConditionFailure> {
        call.referenceKey().flatMap { key in
            guard
                let facts = call.context[resolution: ReferenceConditionResolution.self]
                    .facts(of: key)
            else {
                return .failure(.unavailableData(.reference))
            }
            return .success(read(facts))
        }
    }
}
