// The inputs to a condition: `ConditionContext` (what it may read), `ConditionCall`
// (how a run-on picks its object), and the CTDA function table, keyed by the stored
// function index (the Creation Kit number minus 4096). `ConditionEvaluator.swift`
// holds the machinery: comparison, OR grouping and the tally.

import Foundation
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyWorldState
import Synchronization

/// A feature's condition seam: the state its condition functions read,
/// resolved for one evaluation. A context holds at most one value per type,
/// and a type the caller did not set reads as `empty`.
///
/// `empty` is what a context with no world running carries, and it makes every
/// function that reads it a reason-tagged false rather than a convincing zero.
nonisolated public protocol ConditionResolution: Sendable {
    static var empty: Self { get }
}

/// The quest-alias lookups the core itself needs: the CIS1/CIS2 name
/// overrides and the Quest Alias run-on. The quest module conforms to it.
nonisolated public protocol ConditionAliasResolving: Sendable {
    func aliasID(named name: String, in quest: FormID) -> UInt32?
    func reference(alias aliasID: UInt32, in quest: FormID) -> ReferenceKey?
    func location(alias aliasID: UInt32, in quest: FormID) -> ResolvedFormID?
    /// Whether an alias holding `reference` gives it `keyword`.
    func aliasGivesKeyword(_ keyword: ResolvedFormID, to reference: ReferenceKey) -> Bool
    /// The reference that `key` links to without a keyword, because a running quest's
    /// alias created `key` at it or in it.
    func createdLink(of key: ReferenceKey) -> ReferenceKey?
}

/// The combat-target lookup the Combat Target run-on needs. The actor module
/// conforms to it.
nonisolated public protocol ConditionCombatTargetResolving: Sendable {
    func combatTarget(of key: ReferenceKey) -> ReferenceKey?
}

/// Everything a condition is evaluated against. A cheap value type, so off-main-actor
/// code builds one from a snapshot. Feature seams are stored by type
/// (`ConditionResolution`); each feature adds an accessor such as `context.magic`.
nonisolated public struct ConditionContext: Sendable {
    /// The functions the conditions run on. Empty makes every function unknown.
    public var functions: ConditionFunctionRegistry = .empty
    /// The one seam global values come through (`GlobalResolution`).
    public var globals: GlobalResolution = .empty
    /// Runtime enable overrides for `GetDisabled`. When absent for a key, the
    /// function falls back to the placement record's initial flag.
    public var referenceEnable: ReferenceEnableResolution = .empty
    /// The quest a `questAlias` run-on and a CIS1/CIS2 override resolve against. A CTDA
    /// names no quest; the owning record does. Nil makes every alias path a tagged failure.
    public var aliasQuest: FormID?
    /// From the plugin the conditions were written in to the space the stores use.
    /// Nil when both are the same, as for `Skyrim.esm` records.
    public var formIDTranslation: FormIDTranslation?
    /// Game clock the time functions read. Nil in a context with no world
    /// running, which makes those functions reason-tagged false rather than
    /// wrong.
    public var clock: GameClock?
    /// References the Subject/Target/Reference run-ons resolve against.
    public var references: RuntimeReferenceIndex = .empty
    /// The object the condition is being asked about (run-on 0).
    public var subject: ReferenceKey?
    /// The other party in the interaction (run-on 1).
    public var target: ReferenceKey?
    public var random = ConditionRandom()
    /// The alias seam the core reads. The quest module sets it together with
    /// its own resolution. Nil makes every alias path a reason-tagged failure.
    public var aliasResolver: (any ConditionAliasResolving)?
    /// The combat-target seam the core reads. The actor module sets it
    /// together with its own resolution.
    public var combatTargetResolver: (any ConditionCombatTargetResolving)?
    /// The story-manager event being walked. The Event Data run-on reads it.
    public var event: StoryEventData?

    private var resolutions: [ObjectIdentifier: ConditionResolutionSlot] = [:]

    public init() {}

    public init(functions: ConditionFunctionRegistry) {
        self.functions = functions
    }

    /// This context running on `functions` instead.
    public func using(_ functions: ConditionFunctionRegistry) -> ConditionContext {
        var context = self
        context.functions = functions
        return context
    }

    /// The resolution of `type` this context carries, or `type.empty`. A deferred one
    /// is built on this first read.
    public subscript<Resolution: ConditionResolution>(
        resolution type: Resolution.Type
    ) -> Resolution {
        // Borrowed, so a condition that reads one field does not copy the whole value.
        _read {
            if let box = resolutions[ObjectIdentifier(type)]?.box {
                yield box.narrowed(to: Resolution.self).value
            } else {
                yield.empty
            }
        }
        set { resolutions[ObjectIdentifier(type)] = .value(ResolutionBoxes.of(newValue)) }
    }

    /// Drops the resolution of `type`, so `overlaid(by:)` no longer carries it.
    public mutating func clear(_ type: (some ConditionResolution).Type) {
        resolutions[ObjectIdentifier(type)] = nil
    }

    /// This context with every resolution `other` holds laid over it. A perk lays the
    /// spell or lock it is asked about over the live context. The random stream stays.
    public func overlaid(by other: ConditionContext) -> ConditionContext {
        var merged = self
        merged.resolutions.merge(other.resolutions) { _, new in new }
        return merged
    }

    /// Sets a resolution that `build` makes when a condition first reads it. A live
    /// context holds many views, and one condition list reads few of them.
    @discardableResult
    public mutating func setDeferred<Resolution: ConditionResolution>(
        _ build: @escaping @MainActor () -> Resolution
    ) -> DeferredConditionResolution {
        let source = DeferredConditionResolution { ResolutionBoxes.of(build()) }
        resolutions[ObjectIdentifier(Resolution.self)] = .deferred(source)
        return source
    }

    /// Replaces the resolution of `type` by `change` of it, worked out on the first read.
    public mutating func transform<Resolution: ConditionResolution>(
        _ type: Resolution.Type, _ change: @escaping @MainActor (Resolution) -> Resolution
    ) {
        let base = resolutions[ObjectIdentifier(type)]
        setDeferred { change(base?.box.narrowed(to: Resolution.self).value ?? .empty) }
    }
}

nonisolated extension ConditionDataResolution: ConditionResolution {}

nonisolated extension ConditionContext {
    /// Load-order keyword, form-list and location stores plus the current and
    /// editor location facts for references. Empty when no data snapshot is
    /// available, so the record-data functions report an honest unavailable
    /// result rather than a convincing zero.
    public var data: ConditionDataResolution {
        _read { yield self[resolution: ConditionDataResolution.self] }
        set { self[resolution: ConditionDataResolution.self] = newValue }
    }
}

/// One stored resolution: a value, or one still to build.
nonisolated enum ConditionResolutionSlot: Sendable {
    case value(any ResolutionBox)
    case deferred(DeferredConditionResolution)

    var box: any ResolutionBox {
        switch self {
        case let .value(box): box
        case let .deferred(source): source.box
        }
    }
}

/// A resolution behind a class reference. The context stores each one under its own
/// type's key, so a read narrows the box without a checked cast of an existential.
nonisolated protocol ResolutionBox: AnyObject, Sendable {
    var anyValue: any ConditionResolution { get }
}

nonisolated enum ResolutionBoxes {
    static func of(_ value: some ConditionResolution) -> any ResolutionBox {
        TypedResolutionBox(value)
    }
}

nonisolated extension ResolutionBox {
    /// The box and not its value, because a returned value is a copy.
    func narrowed<Resolution: ConditionResolution>(
        to _: Resolution.Type
    ) -> TypedResolutionBox<Resolution> {
        unsafe unsafeDowncast(self as AnyObject, to: TypedResolutionBox<Resolution>.self)
    }
}

nonisolated final class TypedResolutionBox<Resolution: ConditionResolution>: ResolutionBox {
    let value: Resolution

    init(_ value: Resolution) {
        self.value = value
    }

    var anyValue: any ConditionResolution {
        value
    }
}

/// A resolution built on its first read and kept after it. Copies of a context share
/// it, so the live state is read once. The build runs on the main actor, so only
/// main-actor code may read a context that holds one.
nonisolated public final class DeferredConditionResolution: Sendable {
    private enum State: Sendable {
        case pending(@MainActor () -> any ResolutionBox)
        case built(any ResolutionBox)
    }

    private let state: Mutex<State>

    init(_ build: @escaping @MainActor () -> any ResolutionBox) {
        state = Mutex(.pending(build))
    }

    public var value: any ConditionResolution {
        box.anyValue
    }

    var box: any ResolutionBox {
        let build: @MainActor () -> any ResolutionBox
        switch state.withLock({ $0 }) {
        case let .built(box): return box
        case let .pending(pending): build = pending
        }
        // Built outside the lock, because a build may read another deferred resolution.
        let built = MainActor.assumeIsolated { build() }
        state.withLock { $0 = .built(built) }
        return built
    }
}

/// One function invocation: the condition being evaluated plus the context it
/// runs against. Passed `inout` so a function that consumes randomness advances
/// the caller's stream.
nonisolated public struct ConditionCall: Sendable {
    public internal(set) var condition: Condition
    public var context: ConditionContext

    /// Parameter #1, with CIS1 first when present. A CIS1 name resolves to the alias
    /// ID; `aliasReference(_:)` gives the reference. An unmatched or unfilled name is
    /// nil, which becomes `ConditionFailure.unresolvedParameter`.
    public var parameter1: Condition.Parameter? {
        guard let name = condition.parameter1Name else { return condition.parameter1 }
        return aliasParameter(named: name)
    }

    public var parameter2: Condition.Parameter? {
        guard let name = condition.parameter2Name else { return condition.parameter2 }
        return aliasParameter(named: name)
    }

    /// Reference filling the alias `parameter` names on the context's quest, or
    /// nil when there is no quest scope, no such alias, or nothing in it.
    public func aliasReference(_ parameter: Condition.Parameter) -> ReferenceKey? {
        guard let quest = context.aliasQuest else { return nil }
        return context.aliasResolver?.reference(alias: parameter.rawValue, in: quest)
    }

    /// Location filling the alias `parameter` names on the context's quest.
    public func aliasLocation(_ parameter: Condition.Parameter) -> ResolvedFormID? {
        guard let quest = context.aliasQuest else { return nil }
        return context.aliasResolver?.location(alias: parameter.rawValue, in: quest)
    }

    /// One authored alias name as a parameter word, filled aliases only.
    private func aliasParameter(named name: String) -> Condition.Parameter? {
        guard
            let quest = context.aliasQuest,
            let aliases = context.aliasResolver,
            let aliasID = aliases.aliasID(named: name, in: quest),
            aliases.reference(alias: aliasID, in: quest) != nil
            || aliases.location(alias: aliasID, in: quest) != nil
        else {
            return nil
        }
        return Condition.Parameter(rawValue: aliasID)
    }

    /// The reference the run-on names, honouring `swapSubjectAndTarget` (0x10). Fails
    /// as `.unsupportedRunOn` or `.unresolvedReference`. Quest Alias (run-on 5) reads
    /// parameter #3 (CTDA offset 28) against the context's `aliasQuest`.
    public func reference() -> Result<RuntimeReferenceEntry, ConditionFailure> {
        referenceKey().flatMap { key in
            guard let entry = context.references[key] else {
                return .failure(.unresolvedReference(condition.runOn))
            }
            return .success(entry)
        }
    }

    /// Whether this condition's run-on reference is disabled right now.
    /// Runtime state wins; otherwise the REFR/ACHR header's initial flag is the
    /// plugin baseline. A missing placement is not treated as disabled.
    public func referenceIsDisabled() -> Result<Bool, ConditionFailure> {
        referenceKey().flatMap { key in
            if let state = context.referenceEnable[key] {
                return .success(!state.isEnabled)
            }
            guard let entry = context.references[key] else {
                return .failure(.unresolvedReference(condition.runOn))
            }
            switch entry.record {
            case let .reference(reference):
                return .success(reference.isInitiallyDisabled)
            case let .actor(actor):
                return .success(actor.isInitiallyDisabled)
            case let .projectile(projectile):
                return .success(projectile.isInitiallyDisabled)
            }
        }
    }

    /// The identity the run-on names, without a decoded record. `GetIsID` needs the
    /// record; actor functions need only identity, and the player has no record.
    public func referenceKey() -> Result<ReferenceKey, ConditionFailure> {
        let runOn = condition.runOn
        let swapped = condition.flags.contains(.swapSubjectAndTarget)
        switch runOn {
        case .subject:
            return key(swapped ? context.target : context.subject, runOn: runOn)
        case .target:
            return key(swapped ? context.subject : context.target, runOn: runOn)
        case .reference:
            if namesPlayer(condition.reference) {
                return .success(.player)
            }
            guard let entry = referenceEntry(condition.reference) else {
                return .failure(.unresolvedReference(runOn))
            }
            return .success(entry.key)
        case .combatTarget:
            return key(combatTargetKey(swapped: swapped), runOn: runOn)
        case .linkedReference:
            let subject = swapped ? context.target : context.subject
            return key(subject.flatMap { linkedReferences(of: $0).first }, runOn: runOn)
        case .questAlias:
            return key(questAliasKey(), runOn: runOn)
        case .eventData:
            let member = StoryEventData
                .Member(rawValue: UInt16(truncatingIfNeeded: condition.parameter3))
            return key(member.flatMap { context.event?.reference($0) }, runOn: runOn)
        default:
            return .failure(.unsupportedRunOn(runOn))
        }
    }

    /// The reference a null parameter 1 stands for: the other side of the run-on.
    /// See docs/skyrim/scripting/conditions.md#the-other-reference.
    public func otherReference() -> ReferenceKey? {
        let flags = condition.flags
        guard !flags.contains(.useAliases), !flags.contains(.usePackData) else { return nil }
        var pair = (subject: context.subject, target: context.target)
        if flags.contains(.swapSubjectAndTarget), pair.subject != nil, pair.target != nil {
            pair = (pair.target, pair.subject)
        }
        return switch condition.runOn {
        case .subject, .reference: pair.target
        case .target, .combatTarget: pair.subject
        default: nil
        }
    }

    /// True for `PlayerRef` (`00000014`), which no loaded cell holds: the engine knows the
    /// player only as `.player`. `MQ101Scene1` waits on `HasLoaded3D` run on it.
    func namesPlayer(_ formID: FormID) -> Bool {
        guard let target = context.formIDTranslation?.target else {
            // Load-order space: index 00 is `Skyrim.esm`.
            return formID.rawValue == 0x14
        }
        return ReferenceKey.resolve(formID, using: target)?.namingPlayer == .player
    }

    /// True for the player's actor record, `Skyrim.esm:000007`.
    public func namesPlayerBase(_ formID: FormID) -> Bool {
        guard let target = context.formIDTranslation?.target else {
            return formID == MenuRecordData.playerBase
        }
        return ReferenceKey.resolve(formID, using: target)
            == .plugin(name: "skyrim.esm", objectID: MenuRecordData.playerBase.rawValue)
    }

    /// The reference the subject is fighting (run-on type 3), from the actor seam.
    /// Both sides of a fight answer. Nil is `.unresolvedReference`.
    private func combatTargetKey(swapped: Bool) -> ReferenceKey? {
        guard let subject = swapped ? context.target : context.subject else {
            return nil
        }
        return context.combatTargetResolver?.combatTarget(of: subject)
    }

    /// The reference filling the alias this condition's run-on names, or nil
    /// when the index is the unused -1, there is no quest scope, or the alias
    /// is empty. All three are one `.unresolvedReference` — the run-on itself
    /// is supported now, so `.unsupportedRunOn` would be the wrong reason.
    private func questAliasKey() -> ReferenceKey? {
        guard
            condition.parameter3 >= 0,
            let quest = context.aliasQuest
        else {
            return nil
        }
        return context.aliasResolver?.reference(
            alias: UInt32(bitPattern: condition.parameter3), in: quest
        )
    }

    /// The placement `formID` names. A translated ID is in the stores' space, but a
    /// cell index keeps each reference as its own plugin wrote it, so the key is tried first.
    public func referenceEntry(_ formID: FormID) -> RuntimeReferenceEntry? {
        if
            let target = context.formIDTranslation?.target,
            let key = ReferenceKey.resolve(formID, using: target),
            let entry = context.references[key]
        {
            return entry
        }
        return context.references.entry(for: formID)
    }

    /// The game clock, or `.unavailableClock`.
    public func clock() -> Result<GameClock, ConditionFailure> {
        guard let clock = context.clock else { return .failure(.unavailableClock) }
        return .success(clock)
    }

    /// Current value of the global `id` names, or `.unresolvedGlobal`.
    public func global(_ id: FormID) -> Result<Float, ConditionFailure> {
        guard let value = context.globals.floatValue(for: id) else {
            return .failure(.unresolvedGlobal(id))
        }
        return .success(value)
    }

    public mutating func randomPercent() -> Int {
        context.random.percent()
    }

    private func key(
        _ key: ReferenceKey?,
        runOn: Condition.RunOnType
    ) -> Result<ReferenceKey, ConditionFailure> {
        guard let key else { return .failure(.unresolvedReference(runOn)) }
        return .success(key)
    }

    public init(condition: Condition, context: ConditionContext) {
        self.condition = condition
        self.context = context
    }
}

/// How a function reads one of its two 4-byte parameter words. The parameter is
/// stored raw by the decoder, so the function's own declaration is the only
/// thing that says what the bits mean.
nonisolated public enum ConditionParameterType: Equatable, Sendable {
    /// The function ignores this parameter.
    case unused
    case formID
    case integer
}

/// One condition function: what it is called, how its parameters are typed, and
/// how to compute its value.
nonisolated public struct ConditionFunction: Sendable {
    /// Raw on-disk index (Creation Kit number minus 4096).
    public let index: UInt16
    /// Creation Kit name, spelled exactly as the editor spells it.
    public let name: String
    public let parameter1: ConditionParameterType
    public let parameter2: ConditionParameterType
    /// Computes the left-hand side of the comparison, or names why it cannot.
    /// `inout` because a function may consume randomness.
    public let body: @Sendable (inout ConditionCall) -> Result<Float, ConditionFailure>

    public init(
        index: UInt16,
        name: String,
        parameter1: ConditionParameterType = .unused,
        parameter2: ConditionParameterType = .unused,
        body: @escaping @Sendable (inout ConditionCall) -> Result<Float, ConditionFailure>
    ) {
        self.index = index
        self.name = name
        self.parameter1 = parameter1
        self.parameter2 = parameter2
        self.body = body
    }

    /// Creation Kit spelling of the index, 4096 higher than the stored one.
    var creationKitIndex: Int {
        Int(index) + ConditionFunctionRegistry.creationKitOffset
    }
}

/// Lookup from raw function index to implementation.
nonisolated public struct ConditionFunctionRegistry: Sendable {
    /// The Creation Kit displays every condition function index 4096 higher
    /// than the plugin stores it (UESP "CTDA Field").
    public static let creationKitOffset = 4096

    /// The set the engine evaluates with. Built once; adding to it is an
    /// `install` call in `ConditionFunctions`, never a mutation from a caller.
    /// Deliberately empty, for tests that need every index to be unknown.
    public static let empty = ConditionFunctionRegistry()

    private var functions: [UInt16: ConditionFunction] = [:]

    public init() {}

    /// Last registration wins, so a later install can override an earlier one.
    public mutating func register(_ function: ConditionFunction) {
        functions[function.index] = function
    }

    public subscript(index: UInt16) -> ConditionFunction? {
        functions[index]
    }

    var count: Int {
        functions.count
    }

    var isEmpty: Bool {
        functions.isEmpty
    }

    /// Implemented indices in ascending order.
    var indices: [UInt16] {
        functions.keys.sorted()
    }

    /// Report name for an index: the Creation Kit name when the function is
    /// implemented, and the bare Creation Kit number when it is not.
    public func name(for index: UInt16) -> String {
        functions[index]?.name ?? "function \(Int(index) + Self.creationKitOffset)"
    }

    /// Implemented functions in index order, for inspection surfaces.
    func sortedFunctions() -> [ConditionFunction] {
        indices.compactMap { functions[$0] }
    }
}
