// Reader for the OpenSky save container: header, load-order fingerprint, chunks.
// An unknown chunk is skipped, so a newer save still loads. An unknown component
// kind inside a known chunk throws, because losing a component corrupts the world.

public import Foundation
import OpenSkyFormatsESM
import OpenSkySaveInterface
import OpenSkyWorldState

nonisolated public enum OpenSkySaveDecoder: Sendable {
    public static func decode(_ data: Data) throws -> OpenSkySaveFile {
        var reader = SaveReader(data)
        let magic = try reader.bytes(OpenSkySaveFormat.magic.count, "magic")
        guard magic == OpenSkySaveFormat.magic else {
            throw OpenSkySaveError.badMagic
        }
        let version = try reader.uint32("format version")
        guard version == OpenSkySaveFormat.currentVersion else {
            throw OpenSkySaveError.unsupportedVersion(found: version)
        }
        let metadata = try decodeMetadata(&reader)
        let fingerprint = try decodeFingerprint(&reader)
        let body = try decodeChunks(&reader)
        return OpenSkySaveFile(
            formatVersion: version,
            metadata: metadata,
            fingerprint: fingerprint,
            snapshot: WorldStateSnapshot(
                entries: Body.mergedEntries(of: body),
                nextGeneratedSequence: body.nextGeneratedSequence,
                globals: body.globals,
                sequence: 0
            ),
            allocator: GeneratedReferenceAllocator(nextSequence: body.nextGeneratedSequence),
            clock: body.clock,
            scripts: body.scripts,
            timers: body.timers,
            calls: body.calls,
            playerPlace: body.playerPlace,
            weather: body.weather
        )
    }

    // MARK: - Header

    /// Metadata is length-delimited so unknown trailing fields a newer build
    /// added are skipped rather than mistaken for the fingerprint.
    static func decodeMetadata(_ reader: inout SaveReader) throws -> SaveCreationMetadata {
        let length = try Int(reader.uint32("metadata length"))
        let block = try reader.bytes(length, "metadata")
        var blockReader = SaveReader(block)
        let timestamp = try blockReader.uint64("metadata creation timestamp")
        let appVersion = try blockReader.string("metadata app version")
        return SaveCreationMetadata(creationTimestamp: timestamp, appVersion: appVersion)
    }

    static func decodeFingerprint(
        _ reader: inout SaveReader
    ) throws -> [SavePluginFingerprint] {
        let count = try reader.uint32("fingerprint plugin count")
        try SaveCountCheck.validate(
            count: count,
            minimumElementSize: OpenSkySaveFormat.minimumFingerprintEntrySize,
            remaining: reader.bytesRemaining,
            chunk: "fingerprint"
        )
        var plugins: [SavePluginFingerprint] = []
        plugins.reserveCapacity(Int(count))
        for _ in 0 ..< count {
            let name = try reader.string("plugin name")
            let hedrVersion = try Float(bitPattern: reader.uint32("plugin HEDR version"))
            let recordCount = try Int32(bitPattern: reader.uint32("plugin record count"))
            let nextObjectID = try reader.uint32("plugin next object ID")
            plugins.append(SavePluginFingerprint(
                name: name,
                hedrVersion: hedrVersion,
                recordCount: recordCount,
                nextObjectID: nextObjectID
            ))
        }
        return plugins
    }

    // MARK: - Chunks

    private static func decodeChunks(_ reader: inout SaveReader) throws -> Body {
        var body = Body()
        while !reader.isAtEnd {
            let tag = try tagName(reader.bytes(4, "chunk tag"))
            let length = try Int(reader.uint32("chunk length"))
            guard length <= reader.bytesRemaining else {
                throw OpenSkySaveError.chunkBoundsViolation(tag: tag)
            }
            let payload = try reader.bytes(length, "chunk payload")
            try apply(tag: tag, payload: payload, to: &body)
        }
        return body
    }

    /// Printable name for a four-byte chunk tag.
    ///
    /// A tag that is not valid UTF-8 is reported as hex rather than dropped:
    /// an unreadable tag is exactly the corruption whose error message needs to
    /// say what it saw, and an unknown tag is skipped by its length anyway.
    static func tagName(_ bytes: Data) -> String {
        String(bytes: bytes, encoding: .utf8) ?? bytes.map { unsafe String(format: "%02X", $0) }
            .joined()
    }

    private static func apply(tag: String, payload: Data, to body: inout Body) throws {
        switch tag {
        case OpenSkySaveFormat.ChunkTag.allocator:
            guard payload.count == MemoryLayout<UInt64>.size else {
                throw OpenSkySaveError.invalidValue(
                    context: "GALC payload is \(payload.count) bytes, expected 8"
                )
            }
            var payloadReader = SaveReader(payload)
            body.nextGeneratedSequence = try payloadReader.uint64("GALC next generated sequence")
        case OpenSkySaveFormat.ChunkTag.referenceDeltas:
            body.entries = try OpenSkySaveEntryDecoder.decodeEntries(payload)
        case OpenSkySaveFormat.ChunkTag.globalValues:
            body.globals = try OpenSkySaveEntryDecoder.decodeGlobals(payload)
        case OpenSkySaveFormat.ChunkTag.clock:
            body.clock = try decodeClock(payload)
        case OpenSkySaveFormat.ChunkTag.papyrusScripts:
            body.scripts = try OpenSkySaveScriptDecoder.decodeScripts(payload)
        case OpenSkySaveFormat.ChunkTag.papyrusTimers:
            body.timers = try OpenSkySaveTimerDecoder.decodeTimers(payload)
        case OpenSkySaveFormat.ChunkTag.papyrusCalls,
             OpenSkySaveFormat.ChunkTag.papyrusVariables,
             OpenSkySaveFormat.ChunkTag.papyrusFragments,
             OpenSkySaveFormat.ChunkTag.papyrusQuestScripts,
             OpenSkySaveFormat.ChunkTag.papyrusRegistrations,
             OpenSkySaveFormat.ChunkTag.papyrusFunctions,
             OpenSkySaveFormat.ChunkTag.papyrusTypes,
             OpenSkySaveFormat.ChunkTag.papyrusUserLogs:
            try OpenSkySaveCallDecoder.decode(tag: tag, payload: payload, into: &body.calls)
        default:
            // The gameplay-state chunks, in their own pass: the switch above is
            // at the strict cyclomatic-complexity limit, and a new chunk tag
            // belongs beside its siblings rather than pushing this one over.
            try applyGameplay(tag: tag, payload: payload, to: &body)
        }
    }

    /// The per-subsystem chunks that hang off `WorldStateSnapshot` entries.
    /// An unknown tag falls through here and is skipped by its declared length,
    /// which is the whole tolerance rule the chunk stream exists to provide.
    private static func applyGameplay(
        tag: String,
        payload: Data,
        to body: inout Body
    ) throws {
        switch tag {
        case OpenSkySaveFormat.ChunkTag.inventories:
            body.inventories = try OpenSkySaveInventoryDecoder.decodeInventories(payload)
        case OpenSkySaveFormat.ChunkTag.spawnedReferences:
            body.spawns = try OpenSkySaveSpawnDecoder.decodeSpawns(payload)
        case OpenSkySaveFormat.ChunkTag.spawnLevels:
            body.spawnLevels = try OpenSkySaveSpawnDecoder.decodeLevels(payload)
        case OpenSkySaveFormat.ChunkTag.questStates:
            body.quests = try OpenSkySaveQuestDecoder.decodeQuestStates(payload)
        case OpenSkySaveFormat.ChunkTag.questAliases:
            body.questAliases = try OpenSkySaveQuestDecoder.decodeQuestAliases(payload)
        case OpenSkySaveFormat.ChunkTag.questLocationAliases:
            body.questLocationAliases = try OpenSkySaveQuestDecoder
                .decodeQuestLocationAliases(payload)
        case OpenSkySaveFormat.ChunkTag.questStartEvents:
            body.questStartEvents = try OpenSkySaveQuestDecoder.decodeQuestStartEvents(payload)
        case OpenSkySaveFormat.ChunkTag.questJournalLogs:
            body.questJournalLogs = try OpenSkySaveQuestDecoder.decodeQuestJournalLogs(payload)
        case OpenSkySaveFormat.ChunkTag.actorValues:
            body.actorValues = try OpenSkySaveActorValueDecoder.decodeActorValues(payload)
        case OpenSkySaveFormat.ChunkTag.actorValueOverrides:
            body.actorValueOverrides = try OpenSkySaveActorValueDecoder
                .decodeActorValueOverrides(payload)
        default:
            // The actor-side chunks continue in a second pass, which is what
            // keeps this switch inside the strict cyclomatic-complexity cap.
            try ActorChunks.applyActorGameplay(tag: tag, payload: payload, to: &body)
        }
    }
}

nonisolated extension OpenSkySaveDecoder {
    /// The social and progression half: who an actor sides with, what two actors
    /// are to each other, how far the player has come, and what they owe for.
    /// Split from `applyActorGameplay` only for the complexity cap.
    private static func applySocialGameplay(
        tag: String,
        payload: Data,
        to body: inout Body
    ) throws {
        switch tag {
        case OpenSkySaveFormat.ChunkTag.factions:
            body.factions = try OpenSkySaveFactionDecoder
                .decodeFactionMemberships(payload)
        case OpenSkySaveFormat.ChunkTag.relationships,
             OpenSkySaveFormat.ChunkTag.relationshipFavour:
            try applyRelationships(tag: tag, payload: payload, to: &body)
        case OpenSkySaveFormat.ChunkTag.playerProgress:
            body.playerProgress = try OpenSkySaveDecoder.ProgressDecoder
                .decodePlayerProgress(payload)
        case OpenSkySaveFormat.ChunkTag.legendarySkills:
            body.legendarySkills = try OpenSkySaveDecoder.ProgressDecoder
                .decodeLegendarySkills(payload)
        case OpenSkySaveFormat.ChunkTag.trainingSessions:
            body.trainingSessions = try OpenSkySaveDecoder.ProgressDecoder
                .decodeTrainingSessions(payload)
        case OpenSkySaveFormat.ChunkTag.crimeLedgers:
            body.crimeLedgers = try OpenSkySaveCrimeDecoder.decodeCrimeLedgers(payload)
        case OpenSkySaveFormat.ChunkTag.stolenGoods:
            body.stolenGoods = try OpenSkySaveCrimeDecoder.decodeStolenGoods(payload)
        case OpenSkySaveFormat.ChunkTag.violentCrimeGold:
            body.side.violentCrimeGold = try OpenSkySaveCrimeDecoder.decodeViolentGold(payload)
        case OpenSkySaveFormat.ChunkTag.harvests:
            body.side.harvests = try OpenSkySaveHarvestDecoder.decodeHarvests(payload)
        case OpenSkySaveFormat.ChunkTag.harvestDays:
            body.side.harvestDays = try OpenSkySaveHarvestDecoder.decodeHarvestDays(payload)
        case OpenSkySaveFormat.ChunkTag.locks:
            body.side.locks = try OpenSkySaveLockDecoder.decodeLocks(payload)
        default:
            try applyStory(tag: tag, payload: payload, to: &body)
        }
    }
}

nonisolated extension OpenSkySaveDecoder {
    /// `CLOK` payload: one `Float64` bit pattern of the clock's total game seconds, then a
    /// `UInt32` of carried days when there are any. A time that no clock can show is corrupt.
    static func decodeClock(_ payload: Data) throws -> GameClock {
        guard payload.count == 8 || payload.count == 12 else {
            throw OpenSkySaveError.invalidValue(
                context: "CLOK payload is \(payload.count) bytes, expected 8 or 12"
            )
        }
        var payloadReader = SaveReader(payload)
        let seconds = try Double(bitPattern: payloadReader.uint64("CLOK total game seconds"))
        guard seconds >= 0, seconds <= GameClock.latestGameSeconds else {
            throw OpenSkySaveError.invalidValue(
                context: "CLOK total game seconds is \(seconds), expected "
                    + "0 to \(GameClock.latestGameSeconds)"
            )
        }
        let carried = payload.count == 12 ? try payloadReader.uint32("CLOK carried days") : 0
        return GameClock(totalGameSeconds: seconds, carriedDays: Int(carried))
    }
}

nonisolated extension OpenSkySaveDecoder.Body {
    /// The `RDLT` entries with every side-chunk laid back over them. Each merge
    /// fills its own component slot, so only the commented steps depend on order.
    static func mergedEntries(of body: Self) -> [WorldStateSnapshotEntry] {
        // A repeated `RDLT` key keeps its last entry, as every merge below does.
        let deltas = OpenSkySaveDeltaMerge.sorted(OpenSkySaveDeltaMerge.index(body.entries))
        var entries = OpenSkySaveDeltaMerge.merge(body.inventories, into: deltas)
        entries = OpenSkySaveDeltaMerge.merge(
            OpenSkySaveSpawnDecoder.applying(body.spawnLevels, to: body.spawns), into: entries
        )
        entries = OpenSkySaveDeltaMerge.merge(
            OpenSkySaveQuestDecoder.applying(
                body.questStartEvents,
                to: OpenSkySaveQuestDecoder.applying(body.questJournalLogs, to: body.quests)
            ),
            into: entries
        )
        entries = OpenSkySaveDeltaMerge.merge(body.questAliases, into: entries)
        entries = OpenSkySaveQuestDecoder.mergeLocationAliases(
            body.questLocationAliases,
            into: entries
        )
        // `AVOV` lays onto the `AVAL` entries before those reach the deltas, so
        // an actor's primaries and its general table arrive as one component.
        let actorValues = OpenSkySaveActorValueDecoder.mergeOverrides(
            body.actorValueOverrides,
            into: body.actorValues
        )
        entries = OpenSkySaveDeltaMerge.merge(actorValues, into: entries)
        entries = OpenSkySaveDeltaMerge.merge(body.deaths, into: entries)
        entries = OpenSkySaveDeltaMerge.merge(body.combatStates, into: entries)
        entries = OpenSkySaveTilt.merge(body.tilts, into: entries)
        let dialogue = OpenSkySaveDecoder.DialogueDecoder.withSaidDays(
            body.dialogueSaidDays,
            in: body.dialogue
        )
        entries = OpenSkySaveDeltaMerge.merge(dialogue, into: entries)
        entries = OpenSkySaveDeltaMerge.merge(body.activeEffects, into: entries)
        entries = OpenSkySaveDeltaMerge.merge(body.spellbooks, into: entries)
        entries = OpenSkySaveDeltaMerge.merge(body.enchantedItems, into: entries)
        entries = OpenSkySaveDeltaMerge.merge(body.perks, into: entries)
        entries = OpenSkySaveDeltaMerge.merge(body.factions, into: entries)
        entries = OpenSkySaveDeltaMerge.merge(relationships(of: body), into: entries)
        // `PLGD` and `PTRN` lay onto `PLVL`, the way `AVOV` lays onto `AVAL`.
        entries = OpenSkySaveDeltaMerge.merge(
            OpenSkySaveDecoder.ProgressDecoder.progress(
                body.playerProgress,
                legendary: body.legendarySkills,
                training: body.trainingSessions
            ),
            into: entries
        )
        // `CRVG` splits the `CRIM` totals before those reach the deltas, the
        // way `AVOV` lays onto `AVAL`.
        let ledgers = OpenSkySaveCrimeDecoder.splittingViolent(
            body.side.violentCrimeGold,
            in: body.crimeLedgers
        )
        entries = OpenSkySaveDeltaMerge.merge(ledgers, into: entries)
        entries = OpenSkySaveDeltaMerge.merge(body.side.harvests, into: entries)
        // After `HRVS`: a day only times a harvest `HRVS` already restored.
        let harvested = Set(body.side.harvests.map(\.key))
        entries = OpenSkySaveDeltaMerge.merge(
            body.side.harvestDays.filter { harvested.contains($0.key) },
            into: entries
        )
        return mergedSideEntries(of: body, into: entries)
    }

    /// The second half of `mergedEntries`: the side chunks, then `STOL`.
    private static func mergedSideEntries(
        of body: Self,
        into merged: [WorldStateSnapshotEntry]
    ) -> [WorldStateSnapshotEntry] {
        var entries = OpenSkySaveDeltaMerge.merge(body.side.locks, into: merged)
        entries = OpenSkySaveDeltaMerge.merge(body.side.relocations, into: entries)
        entries = OpenSkySaveDeltaMerge.merge(body.side.pathFailures, into: entries)
        let packages = OpenSkySavePackageFinds.adding(
            body.side.packageFinds, to: body.side.packageProgress
        )
        let unloaded = OpenSkySavePackageUnloaded.adding(body.side.packageUnloaded, to: packages)
        let trees = OpenSkySavePackageTree.adding(body.side.packageTrees, to: unloaded)
        entries = OpenSkySaveDeltaMerge.merge(trees, into: entries)
        entries = OpenSkySaveDeltaMerge.merge(body.side.motionTypes, into: entries)
        entries = OpenSkySaveDeltaMerge.merge(body.side.damageModels, into: entries)
        entries = OpenSkySaveDeltaMerge.merge(body.side.doorLinks, into: entries)
        entries = OpenSkySaveDeltaMerge.merge(body.side.removalLocks, into: entries)
        entries = OpenSkySaveDeltaMerge.merge(body.side.handMemories, into: entries)
        entries = OpenSkySaveDeltaMerge.merge(body.side.placedRunes, into: entries)
        entries = OpenSkySaveDeltaMerge.merge(body.side.combatStyles, into: entries)
        entries = OpenSkySaveDeltaMerge.merge(body.side.actorCauses, into: entries)
        entries = OpenSkySaveDeltaMerge.merge(body.side.apparatusQualities, into: entries)
        entries = OpenSkySaveDeltaMerge.merge(body.side.leveledRolls, into: entries)
        entries = OpenSkySaveDeltaMerge.merge(body.side.leveledPicks, into: entries)
        entries = OpenSkySaveDeltaMerge.merge(body.side.actorRaces, into: entries)
        entries = OpenSkySaveDeltaMerge.merge(body.side.temporaryActorBases, into: entries)
        entries = OpenSkySaveDeltaMerge.merge(body.side.questDisplayNames, into: entries)
        entries = OpenSkySaveDeltaMerge.merge(body.side.storyManagerStates, into: entries)
        entries = OpenSkySaveDeltaMerge.merge(body.side.guardCrimes, into: entries)
        entries = OpenSkySaveDeltaMerge.merge(body.side.pausedScenes, into: entries)
        entries = OpenSkySaveDeltaMerge.merge(body.side.storyManagerQuests, into: entries)
        entries = OpenSkySaveDeltaMerge.merge(body.side.dialogueBranches, into: entries)
        entries = OpenSkySaveDeltaMerge.merge(body.side.helpMessages, into: entries)
        entries = OpenSkySaveDeltaMerge.merge(body.side.scriptedStates, into: entries)
        entries = mergeJournal(body, into: entries)
        let identities = OpenSkySaveStoryDecoder.mergeComplexions(
            body.side.complexions, into: body.side.identities
        )
        entries = OpenSkySaveDeltaMerge.merge(identities, into: entries)
        entries = OpenSkySaveDeltaMerge.merge(body.side.markers, into: entries)
        entries = OpenSkySaveDeltaMerge.merge(body.side.fog, into: entries)
        entries = OpenSkySaveDeltaMerge.merge(body.side.temperedItems, into: entries)
        entries = OpenSkySaveDeltaMerge.merge(body.side.itemCopies, into: entries)
        entries = mergeRunningState(body, into: entries)
        entries = mergePlayerState(body, into: entries)
        // After `INVN`: `STOL` re-flags stacks the inventory merge has already
        // restored, so it cannot run before those totals are in place.
        return OpenSkySaveCrimeDecoder.mergeStolen(body.stolenGoods, into: entries)
    }
}

nonisolated extension OpenSkySaveDecoder {
    /// The actor-side gameplay chunks.
    enum ActorChunks {}
}

nonisolated extension OpenSkySaveDecoder.ActorChunks {
    /// The half of the gameplay chunks keyed by an actor rather than by a
    /// quest, a container or a placement. Split from `applyGameplay` only for
    /// the complexity cap; the tolerance rule is the same, and an unknown tag
    /// reaching here is skipped by its declared length.
    static func applyActorGameplay(
        tag: String,
        payload: Data,
        to body: inout OpenSkySaveDecoder.Body
    ) throws {
        switch tag {
        case OpenSkySaveFormat.ChunkTag.deaths:
            body.deaths = try OpenSkySaveDeathDecoder.decodeDeaths(payload)
        case OpenSkySaveFormat.ChunkTag.combatStates:
            body.combatStates = try OpenSkySaveCombatDecoder.decodeCombatStates(payload)
        case OpenSkySaveFormat.ChunkTag.tilts:
            body.tilts = try OpenSkySaveTilt.decode(payload)
        case OpenSkySaveFormat.ChunkTag.dialogueStates:
            body.dialogue = try OpenSkySaveDecoder.DialogueDecoder.decodeDialogueStates(payload)
        case OpenSkySaveFormat.ChunkTag.dialogueSaidDays:
            body.dialogueSaidDays = try OpenSkySaveDecoder.DialogueDecoder.decodeSaidDays(payload)
        case OpenSkySaveFormat.ChunkTag.activeEffects:
            body.activeEffects = try OpenSkySaveActiveEffectDecoder.decodeActiveEffects(payload)
        case OpenSkySaveFormat.ChunkTag.spellbooks:
            body.spellbooks = try OpenSkySaveSpellbookDecoder.decodeSpellbooks(payload)
        case OpenSkySaveFormat.ChunkTag.enchantedItems:
            body.enchantedItems = try OpenSkySaveEnchantedItemDecoder
                .decodeEnchantedItems(payload)
        case OpenSkySaveFormat.ChunkTag.perks:
            body.perks = try OpenSkySavePerkDecoder.decodePerks(payload)
        default:
            // Split again for the complexity cap, on the same rule.
            try OpenSkySaveDecoder.applySocialGameplay(tag: tag, payload: payload, to: &body)
        }
    }
}
