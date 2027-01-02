// The order of the component chunks the encoder writes after `RDLT`. Layout:
// docs/opensky/formats/save-world-chunks.md.

import Foundation
import OpenSkyFormatsCore
import OpenSkyWorldState

nonisolated extension OpenSkySaveEncoder {
    /// Every component that has its own chunk instead of `RDLT`, in file order. Each
    /// writer emits nothing when no entry has its component, so untouched sessions match
    /// older builds' bytes.
    static func writeComponentChunks(
        _ entries: [WorldStateSnapshotEntry],
        into writer: inout BinaryWriter
    ) {
        OpenSkySaveActorChunks.write(entries, into: &writer)
        OpenSkySaveItemAndWorldChunks.write(entries, into: &writer)
    }
}

/// The first component chunks: inventories, quests, actor state, and crime.
nonisolated enum OpenSkySaveActorChunks {
    static func write(
        _ entries: [WorldStateSnapshotEntry],
        into writer: inout BinaryWriter
    ) {
        OpenSkySaveInventoryWriter.writeInventories(entries, into: &writer)
        OpenSkySaveSpawnsWriter.writeSpawnedReferences(entries, into: &writer)
        OpenSkySaveSpawnsWriter.writeSpawnLevels(entries, into: &writer)
        OpenSkySaveQuestsWriter.writeQuestStates(entries, into: &writer)
        OpenSkySaveQuestsWriter.writeQuestAliases(entries, into: &writer)
        OpenSkySaveQuestsWriter.writeQuestLocationAliases(entries, into: &writer)
        OpenSkySaveQuestJournalLogsWriter.writeQuestJournalLogs(entries, into: &writer)
        OpenSkySaveQuestStartEventsWriter.writeQuestStartEvents(entries, into: &writer)
        OpenSkySaveActorValuesWriter.writeActorValues(entries, into: &writer)
        OpenSkySaveActorValuesWriter.writeActorValueOverrides(entries, into: &writer)
        OpenSkySaveDeathsWriter.writeDeaths(entries, into: &writer)
        OpenSkySaveCombatWriter.writeCombatStates(entries, into: &writer)
        OpenSkySaveTilt.write(entries, into: &writer)
        OpenSkySaveDialogueWriter.writeDialogueStates(entries, into: &writer)
        OpenSkySaveActiveEffectsWriter.writeActiveEffects(entries, into: &writer)
        OpenSkySaveSpellbookWriter.writeSpellbooks(entries, into: &writer)
        OpenSkySaveEnchantedItemsWriter.writeEnchantedItems(entries, into: &writer)
        OpenSkySavePerksWriter.writePerks(entries, into: &writer)
        OpenSkySaveFactionsWriter.writeFactionMemberships(entries, into: &writer)
        OpenSkySaveRelationshipsWriter.writeRelationshipRanks(entries, into: &writer)
        OpenSkySaveRelationshipFavourWriter.writeRelationshipFavour(entries, into: &writer)
        OpenSkySaveProgressWriter.writeProgressChunks(entries, into: &writer)
        OpenSkySaveCrimeWriter.writeCrimeLedgers(entries, into: &writer)
        OpenSkySaveCrimeWriter.writeStolenGoods(entries, into: &writer)
    }
}

/// The later component chunks: item copies, world objects, story, and the player.
nonisolated enum OpenSkySaveItemAndWorldChunks {
    static func write(
        _ entries: [WorldStateSnapshotEntry],
        into writer: inout BinaryWriter
    ) {
        OpenSkySaveTemperedItems.write(entries, into: &writer)
        OpenSkySaveItemCopies.write(entries, into: &writer)
        OpenSkySaveAlchemyWriter.writeCreatedPotions(entries, into: &writer)
        OpenSkySaveAlchemyWriter.writeIngredientKnowledge(entries, into: &writer)
        OpenSkySaveFavouritesWriter.writeFavourites(entries, into: &writer)
        OpenSkySaveEnchantingWriter.writeEnchanting(entries, into: &writer)
        OpenSkySaveCrimeViolentGoldWriter.writeViolentCrimeGold(entries, into: &writer)
        OpenSkySaveHarvestWriter.writeHarvests(entries, into: &writer)
        OpenSkySaveLockWriter.writeLocks(entries, into: &writer)
        OpenSkySaveCellResetWriter.writeCellResets(entries, into: &writer)
        OpenSkySaveVendorRestockWriter.writeVendorRestocks(entries, into: &writer)
        OpenSkySaveRelocationWriter.writeRelocations(entries, into: &writer)
        OpenSkySavePathFailures.write(entries, into: &writer)
        OpenSkySavePackageProgress.write(entries, into: &writer)
        OpenSkySavePackageFinds.write(entries, into: &writer)
        OpenSkySavePackageUnloaded.write(entries, into: &writer)
        OpenSkySavePackageTree.write(entries, into: &writer)
        OpenSkySaveMotionTypeWriter.writeMotionTypes(entries, into: &writer)
        OpenSkySaveDamageModelWriter.writeDamageModels(entries, into: &writer)
        OpenSkySaveDoorLinkWriter.writeDoorLinks(entries, into: &writer)
        OpenSkySaveRemovalLockWriter.writeRemovalLocks(entries, into: &writer)
        OpenSkySaveHandMemory.write(entries, into: &writer)
        OpenSkySavePlacedRunes.write(entries, into: &writer)
        OpenSkySaveCombatStyle.write(entries, into: &writer)
        OpenSkySaveActorCause.write(entries, into: &writer)
        OpenSkySaveApparatusQuality.write(entries, into: &writer)
        OpenSkySaveLeveledRollWriter.writeLeveledRolls(entries, into: &writer)
        OpenSkySaveLeveledPicks.write(entries, into: &writer)
        OpenSkySaveActorRace.write(entries, into: &writer)
        OpenSkySaveTemporaryActorBase.write(entries, into: &writer)
        OpenSkySaveQuestDisplayNameWriter.write(entries, into: &writer)
        OpenSkySaveStoryManagerStateWriter.write(entries, into: &writer)
        OpenSkySaveGuardCrimes.write(entries, into: &writer)
        OpenSkySaveJournalWriter.writeSceneChunks(entries, into: &writer)
        OpenSkySaveStoryWriter.writeStoryManagerQuests(entries, into: &writer)
        OpenSkySaveStoryWriter.writeDialogueBranches(entries, into: &writer)
        OpenSkySaveHelpMessagesWriter.writeHelpMessages(entries, into: &writer)
        OpenSkySaveRunningStateWriter.write(entries, into: &writer)
        OpenSkySaveRides.write(entries, into: &writer)
        OpenSkySaveDyingTimes.write(entries, into: &writer)
        OpenSkySaveCorpseRises.write(entries, into: &writer)
        OpenSkySaveRagdolls.write(entries, into: &writer)
        OpenSkySaveRagdolls.writeObjects(entries, into: &writer)
        OpenSkySaveActorGraphs.write(entries, into: &writer)
        OpenSkySavePlayerRulesWriter.writePlayerRules(entries, into: &writer)
        OpenSkySaveScriptedStateWriter.writeScriptedStates(entries, into: &writer)
        OpenSkySaveJournalWriter.writeJournal(entries, into: &writer)
        OpenSkySaveIdentityAndMapWriter.writeIdentityAndMap(entries, into: &writer)
    }
}
