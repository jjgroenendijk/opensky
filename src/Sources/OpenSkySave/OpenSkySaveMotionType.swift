// RMOT chunk: the motion types scripts set with `SetMotionType`. Merged into the
// `RDLT` deltas by key. Layout: docs/skyrim/saves/backups.md.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyWorldState

/// One saved motion type, before it is merged back into the delta.
nonisolated struct SaveMotionTypeEntry: Equatable, Sendable {
    let key: ReferenceKey
    let cell: CellSceneLocation?
    let motionType: ReferenceMotionType
}

nonisolated enum OpenSkySaveMotionTypeWriter {
    /// Every reference a script set a motion type on, in snapshot order. None writes no chunk.
    static func writeMotionTypes(
        _ entries: [WorldStateSnapshotEntry],
        into writer: inout BinaryWriter
    ) {
        let saved = entries.compactMap { entry in
            entry.delta.component(ReferenceMotionType.self).map { (entry, $0) }
        }
        guard !saved.isEmpty else { return }
        writer.writeChunk(tag: OpenSkySaveFormat.ChunkTag.motionTypes) { payload in
            payload.writeUInt32(UInt32(clamping: saved.count))
            for (entry, motionType) in saved {
                payload.writeKey(entry.key)
                payload.writeCell(entry.delta.cell)
                payload.writeUInt8(motionType.rawValue)
            }
        }
    }
}

nonisolated enum OpenSkySaveMotionTypeDecoder: Sendable {
    static func decodeMotionTypes(_ payload: Data) throws -> [SaveMotionTypeEntry] {
        var reader = SaveReader(payload)
        let count = try reader.uint32("RMOT entry count")
        try SaveCountCheck.validate(
            count: count,
            minimumElementSize: OpenSkySaveFormat.minimumMotionTypeEntrySize,
            remaining: reader.bytesRemaining,
            chunk: OpenSkySaveFormat.ChunkTag.motionTypes
        )
        var entries: [SaveMotionTypeEntry] = []
        entries.reserveCapacity(Int(count))
        for _ in 0 ..< count {
            let key = try OpenSkySaveEntryDecoder.decodeKey(&reader)
            let cell = try OpenSkySaveEntryDecoder.decodeCell(&reader)
            let raw = try reader.uint8("RMOT motion type")
            guard let motionType = ReferenceMotionType(rawValue: raw) else {
                throw OpenSkySaveError.invalidValue(context: "RMOT motion type \(raw)")
            }
            entries.append(SaveMotionTypeEntry(key: key, cell: cell, motionType: motionType))
        }
        return entries
    }
}

nonisolated extension OpenSkySaveDecoder {
    /// The chunks that say where a reference is, how it moves, the level it rolls at, and
    /// what scripts changed on items. False for any other tag.
    static func applyPlacement(tag: String, payload: Data, to body: inout Body) throws -> Bool {
        switch tag {
        case OpenSkySaveFormat.ChunkTag.relocations:
            body.side.relocations = try OpenSkySaveRelocationDecoder.decodeRelocations(payload)
        case OpenSkySaveFormat.ChunkTag.pathFailures:
            body.side.pathFailures = try OpenSkySavePathFailures.decode(payload)
        case OpenSkySaveFormat.ChunkTag.motionTypes:
            body.side.motionTypes = try OpenSkySaveMotionTypeDecoder.decodeMotionTypes(payload)
        case OpenSkySaveFormat.ChunkTag.damageModels:
            body.side.damageModels = try OpenSkySaveDamageModelDecoder.decodeDamageModels(payload)
        case OpenSkySaveFormat.ChunkTag.doorLinks:
            body.side.doorLinks = try OpenSkySaveDoorLinkDecoder.decodeDoorLinks(payload)
        case OpenSkySaveFormat.ChunkTag.removalLocks:
            body.side.removalLocks = try OpenSkySaveRemovalLockDecoder.decodeRemovalLocks(payload)
        case OpenSkySaveFormat.ChunkTag.combatStyles:
            body.side.combatStyles = try OpenSkySaveCombatStyle.decode(payload)
        case OpenSkySaveFormat.ChunkTag.actorCauses:
            body.side.actorCauses = try OpenSkySaveActorCause.decode(payload)
        case OpenSkySaveFormat.ChunkTag.apparatusQualities:
            body.side.apparatusQualities = try OpenSkySaveApparatusQuality.decode(payload)
        case OpenSkySaveFormat.ChunkTag.storyManagerState:
            body.side.storyManagerStates = try [OpenSkySaveStoryManagerStateDecoder.decode(payload)]
        case OpenSkySaveFormat.ChunkTag.questDisplayNames:
            body.side.questDisplayNames = try OpenSkySaveQuestDisplayNameDecoder.decode(payload)
        default:
            return try applyLeveledRoll(tag: tag, payload: payload, to: &body)
        }
        return true
    }

    private static func applyLeveledRoll(
        tag: String, payload: Data, to body: inout Body
    ) throws -> Bool {
        switch tag {
        case OpenSkySaveFormat.ChunkTag.guardCrimes:
            body.side.guardCrimes = try OpenSkySaveGuardCrimes.decode(payload)
        case OpenSkySaveFormat.ChunkTag.handMemory:
            body.side.handMemories = try OpenSkySaveHandMemory.decode(payload)
        case OpenSkySaveFormat.ChunkTag.placedRunes:
            body.side.placedRunes = try OpenSkySavePlacedRunes.decode(payload)
        case OpenSkySaveFormat.ChunkTag.leveledRolls:
            body.side.leveledRolls = try OpenSkySaveLeveledRollDecoder.decodeLeveledRolls(payload)
        case OpenSkySaveFormat.ChunkTag.leveledPicks:
            body.side.leveledPicks = try OpenSkySaveLeveledPicks.decode(payload)
        case OpenSkySaveFormat.ChunkTag.actorRaces:
            body.side.actorRaces = try OpenSkySaveActorRace.decode(payload)
        case OpenSkySaveFormat.ChunkTag.packageProgress:
            body.side.packageProgress = try OpenSkySavePackageProgress.decode(payload)
        case OpenSkySaveFormat.ChunkTag.packageFinds:
            body.side.packageFinds = try OpenSkySavePackageFinds.decode(payload)
        case OpenSkySaveFormat.ChunkTag.packageUnloaded:
            body.side.packageUnloaded = try OpenSkySavePackageUnloaded.decode(payload)
        case OpenSkySaveFormat.ChunkTag.packageTrees:
            body.side.packageTrees = try OpenSkySavePackageTree.decode(payload)
        case OpenSkySaveFormat.ChunkTag.temporaryActorBases:
            body.side.temporaryActorBases = try OpenSkySaveTemporaryActorBase.decode(payload)
        default:
            return false
        }
        return true
    }
}

nonisolated extension SaveMotionTypeEntry: SaveDeltaComponentEntry {
    var deltaCell: CellSceneLocation? {
        cell
    }

    var deltaComponent: WorldStateComponentValue? {
        motionType.erased
    }
}
