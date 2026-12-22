// The teleport doors a quest marker route crosses, and the space a placed reference
// stands in while its cell is not loaded. See docs/skyrim/formats/quest-records.md.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldState

/// The interior cell or the worldspace that holds a placed reference.
nonisolated public enum PlacedSpace: Hashable, Sendable {
    case interior(FormID)
    case world(String)
}

/// A load door as its plugin placed it, numbered in the load order.
nonisolated public struct TeleportDoorRecord: Sendable {
    public let key: ReferenceKey
    public let reference: PlacedReference
    public let space: PlacedSpace
    /// The door on the other side.
    public let destination: ReferenceKey
    public let isMinimalUse: Bool
}

nonisolated extension PlacedRecordLookup {
    /// Nil when `key` is not a REFR with a teleport destination.
    public func teleportDoor(_ key: ReferenceKey) -> TeleportDoorRecord? {
        guard
            let entry = entry(for: key), let reference = entry.placedReference,
            let link = reference.teleportDestination,
            let destination = ReferenceKey.resolve(link.door, using: resolver),
            let space = space(holding: entry.formID)
        else { return nil }
        return TeleportDoorRecord(
            key: key, reference: reference, space: space, destination: destination,
            isMinimalUse: isMinimalUseDoor(reference.base)
        )
    }

    /// Where `key` stands as its plugin placed it.
    public func placedSpace(of key: ReferenceKey) -> PlacedSpace? {
        guard
            case let .plugin(name, objectID) = key,
            let formID = resolver.localFormID(of: ResolvedFormID(plugin: name, objectID: objectID))
        else { return nil }
        return space(holding: formID)
    }

    private func space(holding formID: FormID) -> PlacedSpace? {
        if let cell = interiorCell(holding: formID) {
            return .interior(cell)
        }
        return worldspaceEditorID(holding: formID).map { .world($0) }
    }

    private func isMinimalUseDoor(_ base: FormID) -> Bool {
        doorBase(base)?.isMinimalUseDoor ?? false
    }

    /// The `DOOR` record `base` names, or nil when it names another kind of record.
    public func doorBase(_ base: FormID) -> ModelBase? {
        modelBase(base, type: "DOOR")
    }

    /// The voice type of the talking activator `base` names; nil for another kind of record.
    public func voiceType(ofActivator base: FormID) -> FormID? {
        modelBase(base, type: "TACT")?.voiceType
    }

    /// The base record `base` names, when it is of a kind that can be used.
    public func activationBase(_ base: FormID) -> ModelBase? {
        recordType(ofBase: base).flatMap { modelBase(base, type: $0) }
    }

    /// A `LIGH` with the flag "Can be Carried".
    public func isCarriedLight(_ base: FormID) -> Bool {
        guard let found = index.record(withFormID: base), found.record.type == "LIGH" else {
            return false
        }
        return attempt { try found.decode { try LightRecord(record: $0) } }?.flags
            .contains(.canBeCarried) == true
    }

    private func modelBase(_ base: FormID, type: FourCC) -> ModelBase? {
        guard
            let found = index.record(withFormID: base), found.record.type == type,
            ModelBase.supportedTypes.contains(type)
        else { return nil }
        return attempt {
            try found.decode { try ModelBase(record: $0, localized: found.localized) }
        }
    }
}
