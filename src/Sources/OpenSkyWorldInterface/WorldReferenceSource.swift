import Foundation
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyWorldState

/// Decoded references and their resident cell, as the bridge needs them.
///
/// Nonisolated because `CellStreamer` is: the bridge only ever calls it from
/// the main actor, on the same thread that drives `draw(in:)`.
nonisolated public protocol PapyrusWorldReferenceSource: AnyObject {
    func referenceEntry(formID: FormID) -> RuntimeReferenceEntry?
    func referenceEntry(key: ReferenceKey) -> RuntimeReferenceEntry?
    /// The reference an `XESP` link names, loaded or not.
    func enableParent(formID: FormID) -> RuntimeReferenceEntry?
    /// Cell the reference is currently resident in, or nil when nothing
    /// resident holds it. A write attributed to a cell rebuilds that cell
    /// alone; nil rebuilds every resident cell.
    func cellLocation(of key: ReferenceKey) -> CellSceneLocation?
    /// Resident references whose `XAPR` names `key`: activating `key` activates them too.
    func activateChildren(of key: ReferenceKey) -> [ActivateChild]
    /// The plugin record behind `key` and the cell that draws it there, loaded or not.
    func pluginPlacement(of key: ReferenceKey) -> PluginPlacement?
    /// Every resident reference, in key order, for the radius searches.
    func residentEntries() -> [RuntimeReferenceEntry]
    /// Every resident actor, in no fixed order. Cheaper than filtering `residentEntries()`.
    func residentActorEntries() -> [RuntimeReferenceEntry]
    /// The editor ID of the worldspace whose exterior cells are resident; nil in an interior.
    var residentWorldspace: String? { get }
    /// The cell the player stands in, where anything placed at the player belongs.
    var playerCellLocation: CellSceneLocation? { get }
}

nonisolated extension PapyrusWorldReferenceSource {
    public func enableParent(formID: FormID) -> RuntimeReferenceEntry? {
        referenceEntry(formID: formID)
    }

    public func residentEntries() -> [RuntimeReferenceEntry] {
        []
    }

    public func residentActorEntries() -> [RuntimeReferenceEntry] {
        residentEntries().filter { $0.placedActor != nil }
    }

    public func pluginPlacement(of _: ReferenceKey) -> PluginPlacement? {
        nil
    }

    public var playerCellLocation: CellSceneLocation? {
        nil
    }

    public var residentWorldspace: String? {
        nil
    }
}

/// A placed record and its plugin cell, as `MoveTo` needs them for an unloaded reference.
nonisolated public struct PluginPlacement: Sendable {
    public let entry: RuntimeReferenceEntry
    public let home: CellSceneLocation
    /// The editor ID of the worldspace of an exterior `home`; nil for an interior.
    public let worldspace: String?

    public init(entry: RuntimeReferenceEntry, home: CellSceneLocation, worldspace: String? = nil) {
        self.entry = entry
        self.home = home
        self.worldspace = worldspace
    }
}

/// A reference an activate parent passes its activation to.
nonisolated public struct ActivateChild: Equatable, Sendable {
    public let key: ReferenceKey
    /// `XAPR` delay: seconds after the parent's activation before the child's.
    public let delay: Float

    public init(key: ReferenceKey, delay: Float = 0) {
        self.key = key
        self.delay = delay
    }
}

nonisolated extension ActivateChild {
    /// Each parent's children among `entries`, in sequence order.
    public static func index(
        _ entries: some Sequence<RuntimeReferenceEntry>
    ) -> [FormID: [ActivateChild]] {
        var index: [FormID: [ActivateChild]] = [:]
        for entry in entries {
            let details = entry.placedReference?.details ?? entry.placedActor?.details
            var seen: Set<FormID> = []
            for parent in details?.activateParents ?? []
                where seen.insert(parent.reference).inserted
            {
                let delay = parent.delay.isFinite ? Swift.max(0, parent.delay) : 0
                index[parent.reference, default: []].append(ActivateChild(
                    key: entry.key,
                    delay: delay
                ))
            }
        }
        return index
    }
}

nonisolated extension Sequence<RuntimeReferenceEntry> {
    /// The entries whose `XAPR` activate parents include `parent`, in sequence order.
    public func activateChildren(of parent: FormID) -> [ActivateChild] {
        ActivateChild.index(self)[parent] ?? []
    }
}
