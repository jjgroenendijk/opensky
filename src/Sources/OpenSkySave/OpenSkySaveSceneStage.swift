// SCNG chunk: the step of each playing scene, its pause reasons, and the scene clock at
// the save. Apart from `SCNS`, whose entries have no per-entry length, so a save without
// it still loads. Layout: docs/opensky/formats/save-world-chunks.md.

import Foundation
import OpenSkyDialogueInterface
import OpenSkyFormatsCore
import OpenSkyWorldState

nonisolated enum OpenSkySaveSceneStage {
    static func write(_ entries: [WorldStateSnapshotEntry], into writer: inout BinaryWriter) {
        OpenSkySaveStoryWriter.writeStory(
            (SceneRuntimeState.self, OpenSkySaveFormat.ChunkTag.sceneStages), entries, &writer
        ) { state, payload in
            payload.writeUInt8(state.stage.rawValue)
            payload.writeUInt8(state.pauses.rawValue)
            payload.writeUInt8(state.savedAt == nil ? 0 : 1)
            payload.writeUInt64((state.savedAt ?? 0).bitPattern)
        }
    }

    static func decode(_ payload: Data) throws -> [SaveStoryEntry<SceneRuntimeState>] {
        try OpenSkySaveStoryDecoder.decode(
            payload, tag: OpenSkySaveFormat.ChunkTag.sceneStages,
            minimumSize: OpenSkySaveFormat.sceneStageEntrySize
        ) { reader in
            let raw = try reader.uint8("SCNG stage")
            guard let stage = SceneStage(rawValue: raw) else {
                throw OpenSkySaveError.invalidValue(context: "SCNG stage \(raw)")
            }
            var state = SceneRuntimeState(stage: stage)
            state.pauses = try ScenePauseReasons(rawValue: reader.uint8("SCNG pause reasons"))
            let hasClock = try reader.bool("SCNG has clock")
            let seconds = try Double(bitPattern: reader.uint64("SCNG clock"))
            guard seconds.isFinite else {
                throw OpenSkySaveError.invalidValue(context: "SCNG clock is not finite")
            }
            state.savedAt = hasClock ? seconds : nil
            return state
        }
    }

    /// Lays each stage onto its `SCNS` scene. A stage with no scene is dropped.
    static func applying(
        _ stages: [SaveStoryEntry<SceneRuntimeState>],
        to scenes: [SaveStoryEntry<SceneRuntimeState>]
    ) -> [SaveStoryEntry<SceneRuntimeState>] {
        let byKey = Dictionary(stages.map { ($0.key, $0.state) }) { _, last in last }
        return scenes.map { entry in
            guard let stage = byKey[entry.key] else { return entry }
            var state = entry.state
            state.stage = stage.stage
            state.pauses = stage.pauses
            state.savedAt = stage.savedAt
            return SaveStoryEntry(key: entry.key, cell: entry.cell, state: state)
        }
    }
}

nonisolated extension OpenSkySaveDecoder {
    /// False when `tag` is not `SCNG`.
    static func applySceneStages(
        tag: String, payload: Data, to body: inout Body
    ) throws -> Bool {
        guard tag == OpenSkySaveFormat.ChunkTag.sceneStages else { return false }
        body.side.sceneStages = try OpenSkySaveSceneStage.decode(payload)
        return true
    }
}
