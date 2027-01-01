// The furniture condition functions an idle tree tests as an actor sits or lies down:
// 49 `GetSleeping`, 159 `GetSitting`, 613 `IsFurnitureAnimType`, 614 `IsFurnitureEntryType`,
// 631 `IsEnteringInteractionQuick`, 644 `IsInFurnitureState`, 162 `IsCurrentFurnitureRef`,
// 163 `IsCurrentFurnitureObj`, 637 `IsExitingInstant`, 703 `IsExitingInteractionQuick`,
// and the graph variables 675 and 447, from xEdit dev-4.1.6 wbDefinitionsTES5.pas.
// See docs/skyrim/scripting/condition-functions.md.

import Foundation
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldState

/// How an actor gets off its furniture. The quick exit is for a seated actor that is
/// attacked, the instant one for an actor that something took off its seat. See
/// docs/skyrim/scripting/condition-functions-states.md#quick-and-instant-exits.
nonisolated public enum FurnitureExit: Equatable, Sendable {
    case normal
    case quick
    case instant
}

/// How one actor uses one furniture marker.
nonisolated public struct FurnitureUse: Equatable, Sendable {
    /// `GetSitting` values, from the Creation Kit wiki page "GetSitting".
    nonisolated public enum SitState: UInt32, Sendable {
        case notSitting = 0
        case loading = 1
        case readyToSit = 2
        case sitting = 3
        case readyToStand = 4
    }

    public var sitState: SitState
    /// xEdit's furniture animation enum: 1 sit, 2 lay, 4 lean.
    public let animationType: UInt32
    /// The one entry the actor uses, in xEdit's entry enum: `0x10000` front,
    /// `0x20000` behind, `0x40000` right, `0x80000` left, `0x100000` up.
    public let entry: UInt32
    /// The furniture reference. An idle tree runs its furniture checks on it as the
    /// Target, such as `HasKeyword FurnitureExecutioner` on the chopping block.
    public let furniture: ReferenceKey?
    /// The quick flag of the instant entry (docs/skyrim/world/furniture-instant-entry.md).
    public var isQuickEntry = false
    /// The graph refused the entry event at once, so the actor waits before its seat.
    public var isRefused = false
    /// xEdit's furniture animation enum: 2 lay, the one of a bed.
    static let lay: UInt32 = 2
    /// A bed answers `GetSleeping`, and any other furniture `GetSitting`.
    var isRest: Bool {
        animationType == Self.lay
    }

    /// What `GetSitting` and `GetSleeping` answer: 1 only after a refused entry, as an idle
    /// that still loads reads as getting ready.
    public var getSittingValue: UInt32 {
        sitState == .loading && !isRefused ? SitState.readyToSit.rawValue : sitState.rawValue
    }

    /// How the actor leaves, set only while its exit idle is picked.
    public var exit: FurnitureExit?

    public init(
        sitState: SitState, animationType: UInt32, entry: UInt32, furniture: ReferenceKey?
    ) {
        self.sitState = sitState
        self.animationType = animationType
        self.entry = entry
        self.furniture = furniture
    }
}

/// Which actors use furniture now. An actor with no entry is not sitting.
nonisolated public struct FurnitureConditionResolution: ConditionResolution {
    public var uses: [ReferenceKey: FurnitureUse] = [:]
    /// Furniture a sit step recorded for an actor that does not use it yet.
    public var records: [ReferenceKey: FurnitureUse] = [:]
    /// False in a context with no furniture seam, so every function fails honestly.
    public var isAvailable = false

    public static let empty = FurnitureConditionResolution()

    public init(
        uses: [ReferenceKey: FurnitureUse] = [:], records: [ReferenceKey: FurnitureUse] = [:],
        isAvailable: Bool = false
    ) {
        self.uses = uses
        self.records = records
        self.isAvailable = isAvailable
    }

    /// The actor lies in a bed; one that lies down or gets up is not asleep.
    public func isAsleep(_ actor: ReferenceKey) -> Bool {
        uses[actor].map { $0.isRest && $0.sitState == .sitting } ?? false
    }

    /// The furniture the actor uses, or else the one its sit step recorded.
    public func recorded(_ actor: ReferenceKey) -> FurnitureUse? {
        uses[actor] ?? records[actor]
    }
}

/// One actor's running behaviour graph, read by variable name. Nil when the graph
/// declares no such variable.
nonisolated public protocol GraphVariableReading: Sendable {
    func graphVariableInt(_ name: String) -> Int?
    func graphVariableFloat(_ name: String) -> Float?
}

/// Behavior-graph variables per actor. An actor with no graph, or a name its graph does
/// not declare, reads 0. `graphs` holds the running graphs, and the last ones of corpses.
nonisolated public struct GraphVariableResolution: ConditionResolution {
    public var values: [ReferenceKey: [String: Int]] = [:]
    public var floats: [ReferenceKey: [String: Float]] = [:]
    public var graphs: [ReferenceKey: any GraphVariableReading] = [:]
    /// The graph of a reference that is no actor, such as a door. Conditions run on the main
    /// actor, as the whole simulation does.
    public var objectGraph: (
        @MainActor @Sendable (ReferenceKey) -> (any GraphVariableReading)?
    )?

    public static let empty = GraphVariableResolution()

    public init(
        values: [ReferenceKey: [String: Int]] = [:],
        floats: [ReferenceKey: [String: Float]] = [:],
        graphs: [ReferenceKey: any GraphVariableReading] = [:]
    ) {
        self.values = values
        self.floats = floats
        self.graphs = graphs
    }

    /// The integer value, from a running graph before a listed table.
    public func int(_ name: String, of actor: ReferenceKey) -> Float {
        if let graph = graph(of: actor) {
            return Float(graph.graphVariableInt(name) ?? 0)
        }
        return Float(values[actor]?[name] ?? 0)
    }

    public func float(_ name: String, of actor: ReferenceKey) -> Float {
        if let graph = graph(of: actor) {
            return graph.graphVariableFloat(name) ?? 0
        }
        return floats[actor]?[name] ?? 0
    }

    private func graph(of reference: ReferenceKey) -> (any GraphVariableReading)? {
        graphs[reference] ?? objectGraph.flatMap { lookup in
            MainActor.assumeIsolated { lookup(reference) }
        }
    }
}

nonisolated extension ConditionContext {
    public var furniture: FurnitureConditionResolution {
        _read { yield self[resolution: FurnitureConditionResolution.self] }
        set { self[resolution: FurnitureConditionResolution.self] = newValue }
    }
}

nonisolated extension ConditionFunctions {
    nonisolated public enum ConditionFunctionsFurniture {
        public static func installFurniture(_ registry: inout ConditionFunctionRegistry) {
            registerFurniture(&registry, index: 49, name: "GetSleeping") { use, _ in
                Float(use.flatMap { $0.isRest ? $0.getSittingValue : nil } ?? 0)
            }
            registerFurniture(&registry, index: 159, name: "GetSitting") { use, _ in
                Float(use.flatMap { $0.isRest ? nil : $0.getSittingValue } ?? 0)
            }
            registerFurniture(&registry, index: 613, name: "IsFurnitureAnimType") { use, call in
                ConditionFunctions.isTrue(use?.animationType == call.condition.parameter1.rawValue)
            }
            registerFurniture(&registry, index: 614, name: "IsFurnitureEntryType") { use, call in
                ConditionFunctions.isTrue(use?.entry == call.condition.parameter1.rawValue)
            }
            registerFurniture(&registry, index: 631, name: "IsEnteringInteractionQuick") { use, _ in
                guard let use, use.isQuickEntry else { return 0 }
                return ConditionFunctions.isTrue(
                    [.loading, .readyToSit, .sitting].contains(use.sitState)
                )
            }
            registerFurniture(&registry, index: 637, name: "IsExitingInstant") { use, _ in
                ConditionFunctions.isTrue(use?.exit == .instant)
            }
            registerFurniture(&registry, index: 703, name: "IsExitingInteractionQuick") { use, _ in
                ConditionFunctions.isTrue(use?.exit == .quick)
            }
            registerFurniture(&registry, index: 644, name: "IsInFurnitureState") { use, call in
                ConditionFunctions.isTrue(
                    use?.sitState == .sitting
                        && use?.animationType == call.condition.parameter1.rawValue
                )
            }
            registry.register(ConditionFunction(index: 675, name: "GetGraphVariableInt") { call in
                graphVariable(call, index: 675) { graph, actor, name in
                    graph.int(name, of: actor)
                }
            })
            registry.register(ConditionFunction(
                index: 447, name: "GetGraphVariableFloat"
            ) { call in
                graphVariable(call, index: 447) { graph, actor, name in
                    graph.float(name, of: actor)
                }
            })
            installCurrentFurniture(&registry)
        }

        /// `CIS1` names the variable.
        private static func graphVariable(
            _ call: ConditionCall,
            index: UInt16,
            read: (GraphVariableResolution, ReferenceKey, String) -> Float
        ) -> Result<Float, ConditionFailure> {
            guard let name = call.condition.parameter1Name else {
                return .failure(.unresolvedParameter(index))
            }
            return call.referenceKey().map { actor in
                read(call.context[resolution: GraphVariableResolution.self], actor, name)
            }
        }

        /// `ptReference` names the furniture reference; `ptFurniture` names its base form.
        private static func installCurrentFurniture(_ registry: inout ConditionFunctionRegistry) {
            registry.register(ConditionFunction(
                index: 162, name: "IsCurrentFurnitureRef", parameter1: .formID
            ) { call in
                guard let wanted = ConditionFunctions.referenceParameterKey(call) else {
                    return .failure(.unresolvedParameter(162))
                }
                return currentFurniture(call).map { ConditionFunctions.isTrue($0 == wanted) }
            })
            registry.register(ConditionFunction(
                index: 163, name: "IsCurrentFurnitureObj", parameter1: .formID
            ) { call in
                guard let wanted = ConditionFunctions.parameterKey(call, call.parameter1) else {
                    return .failure(.unresolvedParameter(163))
                }
                return currentFurniture(call).flatMap { furniture in
                    guard let entry = furniture.flatMap({ call.context.references[$0] }) else {
                        return .success(0)
                    }
                    guard
                        let base = call.context.data.keywords?.resolvedID(
                            ConditionFunctions.baseForm(of: entry),
                            fromPlugin: ConditionFunctions.ConditionFunctionsData
                                .basePlugin(of: entry.key)
                        ) else { return .failure(.unavailableData(.keyword)) }
                    return .success(
                        ConditionFunctions
                            .isTrue(ReferenceKey(resolved: base) == wanted)
                    )
                }
            })
        }

        /// The furniture reference the run-on uses, nil when it uses none.
        private static func currentFurniture(
            _ call: ConditionCall
        ) -> Result<ReferenceKey?, ConditionFailure> {
            let furniture = call.context.furniture
            guard furniture.isAvailable else { return .failure(.unavailableData(.furniture)) }
            return call.referenceKey().map { furniture.recorded($0)?.furniture }
        }

        private static func registerFurniture(
            _ registry: inout ConditionFunctionRegistry,
            index: UInt16,
            name: String,
            value: @escaping @Sendable (FurnitureUse?, ConditionCall) -> Float
        ) {
            let parameter: ConditionParameterType = [613, 614, 644]
                .contains(index) ? .integer : .unused
            registry
                .register(ConditionFunction(
                    index: index,
                    name: name,
                    parameter1: parameter
                ) { call in
                    let furniture = call.context.furniture
                    guard furniture.isAvailable
                    else { return .failure(.unavailableData(.furniture)) }
                    let snapshot = call
                    // These read the recorded furniture at any sit state.
                    let readsRecord = [613, 614].contains(index)
                    return call.referenceKey().map { actor in
                        value(
                            readsRecord ? furniture.recorded(actor) : furniture.uses[actor],
                            snapshot
                        )
                    }
                })
        }
    }
}
