// Record-data snapshot for condition functions. The evaluator can run off the
// main actor, so a condition body never loads plugins or reads a live streamer.

import Foundation
public import OpenSkyFormatsESM
public import OpenSkyGameData
import Synchronization

nonisolated public struct ConditionDataResolution: Sendable {
    public let keywords: KeywordStore?
    public let formLists: FormListStore?
    public let locations: LocationStore?
    public private(set) var sourcePlugin: String?

    private var keywordLookups = KeywordLookups()
    private var currentLocations: [ReferenceKey: ResolvedFormID]
    private let editorLocations: [ReferenceKey: ResolvedFormID]
    private let interiors: [ReferenceKey: Bool]
    private let cells: [ReferenceKey: ReferenceCell]
    /// The location of each cell in memory, wherever the player is.
    public let loadedLocations: Set<ResolvedFormID>
    /// The blank object a search tests its conditions on, in place of a real reference.
    public var standIn: ConditionStandIn?
    /// The forms that scripts added to each form list.
    public var addedListEntries: [ReferenceKey: [ReferenceKey]] = [:]
    /// Where a reference outside the loaded cells is. Only for main-actor reads.
    public var unloadedPlaces: (@MainActor @Sendable (ReferenceKey) -> UnloadedPlace?)?

    public static let empty = ConditionDataResolution()

    public init(
        keywords: KeywordStore? = nil,
        formLists: FormListStore? = nil,
        locations: LocationStore? = nil,
        sourcePlugin: String? = nil,
        currentLocations: [ReferenceKey: ResolvedFormID] = [:],
        editorLocations: [ReferenceKey: ResolvedFormID] = [:],
        interiors: [ReferenceKey: Bool] = [:],
        cells: [ReferenceKey: ReferenceCell] = [:],
        loadedLocations: Set<ResolvedFormID> = []
    ) {
        self.keywords = keywords
        self.formLists = formLists
        self.locations = locations
        self.sourcePlugin = sourcePlugin
        self.currentLocations = currentLocations
        self.editorLocations = editorLocations
        self.interiors = interiors
        self.cells = cells
        self.loadedLocations = loadedLocations
    }

    /// `id`, as a condition spells it, as a keyword identity.
    public func keywordID(_ id: FormID) -> ResolvedFormID? {
        guard let sourcePlugin, let keywords else { return nil }
        return keywordLookups.value(of: id) { keywords.resolvedID(id, fromPlugin: sourcePlugin) }
    }

    /// The same, or nil when the load order has no such keyword.
    public func keyword(_ id: FormID) -> ResolvedFormID? {
        guard let keyword = keywordID(id), keywords?.keyword(keyword) != nil else { return nil }
        return keyword
    }

    public func currentLocation(of reference: ReferenceKey) -> ResolvedFormID? {
        if let standIn, standIn.key == reference {
            return standIn.location
        }
        return currentLocations[reference] ?? unloadedPlace(of: reference)?.location
    }

    public func editorLocation(of reference: ReferenceKey) -> ResolvedFormID? {
        editorLocations[reference]
    }

    /// Whether the cell that holds `reference` is an interior; nil when it is not loaded.
    func isInInterior(_ reference: ReferenceKey) -> Bool? {
        interiors[reference]
    }

    /// The loaded cell that holds `reference`; nil when it is not loaded.
    public func cell(of reference: ReferenceKey) -> ReferenceCell? {
        cells[reference]
    }

    /// Where `reference` is when no loaded cell holds it.
    func unloadedPlace(of reference: ReferenceKey) -> UnloadedPlace? {
        guard let unloadedPlaces else { return nil }
        return MainActor.assumeIsolated { unloadedPlaces(reference) }
    }

    /// Whether `cell` is an interior; nil when no loaded reference sits in it.
    public func isInterior(cell: FormID) -> Bool? {
        cells.values.first { $0.cell == cell }.map { $0.worldspace == nil }
    }

    /// `Cell.IsAttached`: true while a loaded reference sits in `cell`.
    public func isAttached(cell: FormID) -> Bool {
        cells.values.contains { $0.cell == cell }
    }

    /// A copy that reads FormIDs from `plugin`.
    public func with(sourcePlugin plugin: String?) -> Self {
        var copy = self
        copy.sourcePlugin = plugin
        copy.keywordLookups = KeywordLookups()
        return copy
    }

    /// A copy that reads FormIDs from `plugin` and puts `reference` in `location`,
    /// for a check about a place the reference is going to.
    public func with(
        sourcePlugin plugin: String?,
        location: ResolvedFormID?,
        of reference: ReferenceKey
    ) -> Self {
        var copy = with(sourcePlugin: plugin)
        copy.currentLocations[reference] = location
        return copy
    }
}

/// The identities of the FormIDs asked so far, because a search asks about one keyword for
/// each candidate.
nonisolated private final class KeywordLookups: Sendable {
    private let known = Mutex<[FormID: ResolvedFormID?]>([:])

    func value(of id: FormID, resolve: () -> ResolvedFormID?) -> ResolvedFormID? {
        known.withLock { known in
            if let value = known[id] { return value }
            let value = resolve()
            known[id] = .some(value)
            return value
        }
    }
}

/// A blank object with no cell and no worldspace, which is alive and enabled
/// (docs/skyrim/quests/alias-search.md#dead-and-disabled-outside-the-loaded-area).
nonisolated public struct ConditionStandIn: Equatable, Sendable {
    public let key: ReferenceKey
    public let location: ResolvedFormID?
    public let position: SIMD3<Float>

    /// The key of a stand-in for no reference. No spawn gets this number.
    public static let blankKey = ReferenceKey.generated(.max)

    public init(
        key: ReferenceKey = Self.blankKey, location: ResolvedFormID?, position: SIMD3<Float> = .zero
    ) {
        self.key = key
        self.location = location
        self.position = position
    }
}

nonisolated extension ConditionCall {
    /// The stand-in, when the condition runs on it.
    public var subjectStandIn: ConditionStandIn? {
        guard
            let standIn = context.data.standIn, case let .success(key) = referenceKey(),
            key == standIn.key
        else { return nil }
        return standIn
    }
}

/// The cell a reference stands in, in the load-order FormID space.
nonisolated public struct ReferenceCell: Equatable, Sendable {
    public let cell: FormID
    /// Nil for an interior cell.
    public let worldspace: FormID?

    public init(cell: FormID, worldspace: FormID?) {
        self.cell = cell
        self.worldspace = worldspace
    }
}

/// Where a reference outside the loaded cells is now
/// (docs/skyrim/scripting/condition-functions-unloaded.md#where-the-actor-is).
nonisolated public struct UnloadedPlace: Equatable, Sendable {
    /// Nil outdoors, where an unloaded reference has no cell.
    public let interior: FormID?
    /// Nil in an interior.
    public let worldspace: FormID?
    public let location: ResolvedFormID?

    public init(interior: FormID?, worldspace: FormID?, location: ResolvedFormID?) {
        self.interior = interior
        self.worldspace = worldspace
        self.location = location
    }
}
