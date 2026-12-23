// CPOT and INGK chunks: brewed potions and known ingredient effects, each merged into
// the `RDLT` deltas by key. Rows ascend by FormID, so equal
// state gives equal bytes. Layout: docs/opensky/formats/save-actor-chunks.md.

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyInventoryInterface
import OpenSkyWorldState

nonisolated enum OpenSkySaveAlchemyWriter {
    /// Per potion: FormID, name, poison byte, value, then each effect's MGEF,
    /// magnitude, area, and duration.
    static func writeCreatedPotions(
        _ entries: [WorldStateSnapshotEntry],
        into writer: inout BinaryWriter
    ) {
        OpenSkySaveStoryWriter.writeStory(
            (CreatedPotionState.self, OpenSkySaveFormat.ChunkTag.createdPotions),
            entries, &writer
        ) { state, payload in
            payload.writeUInt32(UInt32(clamping: state.potions.count))
            for potion in state.potions {
                payload.writeUInt32(potion.id.rawValue)
                payload.writeString(potion.name)
                payload.writeUInt8(potion.isPoison ? 1 : 0)
                payload.writeUInt32(UInt32(bitPattern: potion.value))
                payload.writeUInt32(UInt32(clamping: potion.effects.count))
                for effect in potion.effects {
                    payload.writeUInt32(effect.effect.rawValue)
                    payload.writeFloat32(effect.magnitude)
                    payload.writeUInt32(effect.area)
                    payload.writeUInt32(effect.duration)
                }
            }
        }
    }

    /// Per ingredient: its FormID and one byte with a bit per known effect.
    static func writeIngredientKnowledge(
        _ entries: [WorldStateSnapshotEntry],
        into writer: inout BinaryWriter
    ) {
        OpenSkySaveStoryWriter.writeStory(
            (IngredientKnowledgeState.self, OpenSkySaveFormat.ChunkTag.ingredientKnowledge),
            entries, &writer
        ) { state, payload in
            let rows = state.known.sorted { $0.key.rawValue < $1.key.rawValue }
            payload.writeUInt32(UInt32(clamping: rows.count))
            for (ingredient, mask) in rows {
                payload.writeUInt32(ingredient.rawValue)
                payload.writeUInt8(mask)
            }
        }
    }
}

nonisolated extension OpenSkySaveStoryDecoder {
    static func decodeCreatedPotions(
        _ payload: Data
    ) throws -> [SaveStoryEntry<CreatedPotionState>] {
        let tag = OpenSkySaveFormat.ChunkTag.createdPotions
        return try decode(
            payload, tag: tag, minimumSize: OpenSkySaveFormat.minimumAlchemyEntrySize
        ) { reader in
            let count = try reader.uint32("CPOT potion count")
            try validate(count, OpenSkySaveFormat.minimumCreatedPotionSize, reader, tag)
            var potions: [CreatedPotion] = []
            for _ in 0 ..< count {
                try potions.append(Potions.decodePotion(&reader, tag: tag))
            }
            return CreatedPotionState(potions: potions)
        }
    }

    static func decodeIngredientKnowledge(
        _ payload: Data
    ) throws -> [SaveStoryEntry<IngredientKnowledgeState>] {
        let tag = OpenSkySaveFormat.ChunkTag.ingredientKnowledge
        return try decode(
            payload, tag: tag, minimumSize: OpenSkySaveFormat.minimumAlchemyEntrySize
        ) { reader in
            let count = try reader.uint32("INGK row count")
            try validate(count, OpenSkySaveFormat.ingredientKnowledgeRowSize, reader, tag)
            var known: [FormID: UInt8] = [:]
            for _ in 0 ..< count {
                let ingredient = try FormID(reader.uint32("INGK ingredient"))
                known[ingredient] = try reader.uint8("INGK effects")
            }
            return IngredientKnowledgeState(known: known)
        }
    }

    private static func validate(
        _ count: UInt32, _ size: Int, _ reader: SaveReader, _ tag: String
    ) throws {
        try SaveCountCheck.validate(
            count: count, minimumElementSize: size, remaining: reader.bytesRemaining, chunk: tag
        )
    }
}

nonisolated extension OpenSkySaveDecoder {
    /// False when `tag` is none of the player item chunks.
    static func applyPlayerItems(tag: String, payload: Data, to body: inout Body) throws -> Bool {
        switch tag {
        case OpenSkySaveFormat.ChunkTag.createdPotions:
            body.side.createdPotions = try OpenSkySaveStoryDecoder.decodeCreatedPotions(payload)
        case OpenSkySaveFormat.ChunkTag.ingredientKnowledge:
            body.side.ingredientKnowledge = try OpenSkySaveStoryDecoder
                .decodeIngredientKnowledge(payload)
        case OpenSkySaveFormat.ChunkTag.favourites:
            body.side.favourites = try OpenSkySaveStoryDecoder.decodeFavourites(payload)
        case OpenSkySaveFormat.ChunkTag.enchanting:
            body.side.enchanting = try OpenSkySaveStoryDecoder.decodeEnchanting(payload)
        case OpenSkySaveFormat.ChunkTag.temperedItems:
            body.side.temperedItems = try OpenSkySaveTemperedItems.decode(payload)
        case OpenSkySaveFormat.ChunkTag.itemCopies:
            body.side.itemCopies = try OpenSkySaveItemCopies.decode(payload)
        default:
            return false
        }
        return true
    }
}

nonisolated extension OpenSkySaveDecoder.Body {
    /// `CPOT`, `INGK`, `FAVS`, `PRUL`, and `ENCK`: state of the player and its items.
    static func mergePlayerState(
        _ body: Self,
        into entries: [WorldStateSnapshotEntry]
    ) -> [WorldStateSnapshotEntry] {
        var entries = OpenSkySaveDeltaMerge.merge(body.side.createdPotions, into: entries)
        entries = OpenSkySaveDeltaMerge.merge(body.side.ingredientKnowledge, into: entries)
        entries = OpenSkySaveDeltaMerge.merge(body.side.favourites, into: entries)
        entries = OpenSkySaveDeltaMerge.merge(body.side.playerRules, into: entries)
        entries = OpenSkySaveDeltaMerge.merge(body.side.playerMarkers, into: entries)
        entries = OpenSkySaveDeltaMerge.merge(body.side.exteriorPlaces, into: entries)
        return OpenSkySaveDeltaMerge.merge(body.side.enchanting, into: entries)
    }
}

extension OpenSkySaveStoryDecoder {
    /// Reads the potions the player made.
    nonisolated enum Potions {}
}

nonisolated extension OpenSkySaveStoryDecoder.Potions {
    static func decodePotion(_ reader: inout SaveReader, tag: String) throws
        -> CreatedPotion
    {
        let id = try FormID(reader.uint32("CPOT FormID"))
        let name = try reader.string("CPOT name")
        let isPoison = try reader.bool("CPOT poison")
        let value = try Int32(bitPattern: reader.uint32("CPOT value"))
        let count = try reader.uint32("CPOT effect count")
        try OpenSkySaveStoryDecoder.validate(
            count,
            OpenSkySaveFormat.createdPotionEffectSize,
            reader,
            tag
        )
        var effects: [CreatedPotionEffect] = []
        for _ in 0 ..< count {
            try effects.append(CreatedPotionEffect(
                effect: FormID(reader.uint32("CPOT effect")),
                magnitude: reader.float32("CPOT magnitude"),
                area: reader.uint32("CPOT area"),
                duration: reader.uint32("CPOT duration")
            ))
        }
        return CreatedPotion(id: id, name: name, isPoison: isPoison, value: value, effects: effects)
    }
}
