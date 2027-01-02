// Lower bounds on one entry's size per save chunk. The decoder checks a declared count
// against the bytes left, so a corrupt length throws instead of allocating gigabytes.
// Bounds, not sizes, where an entry has optional parts; fixed widths are noted.

import Foundation

nonisolated extension OpenSkySaveFormat {
    /// Smallest number of bytes a single `RDLT` entry can occupy: a plugin key
    /// with an empty name (1 + 2 + 4), the "no cell" tag (1) and a zero
    /// component count (1). Used to reject an impossible entry count before
    /// any array is reserved.
    static let minimumEntrySize = 9
    /// Smallest number of bytes a single `GVAR` entry can occupy: a plugin key
    /// with an empty name (1 + 2 + 4), the declared-type tag (1) and the
    /// float32 value (4).
    static let minimumGlobalEntrySize = 12
    /// Smallest number of bytes one fingerprint plugin entry can occupy: an
    /// empty name (2) plus the three stats fields (12).
    static let minimumFingerprintEntrySize = 14
    /// Smallest number of bytes a single `PSCR` instance entry can occupy: a
    /// plugin key with an empty name (1 + 2 + 4), an empty script name (2), an
    /// empty active-state name (2), the `OnInit`-fired flag (1) and a zero
    /// variable count (4).
    static let minimumScriptEntrySize = 16
    /// Smallest number of bytes a single `PSCR` variable can occupy: an empty
    /// declaring-script name (2), an empty variable name (2) and the value tag
    /// (1), which is the whole entry when the value is `none`.
    static let minimumScriptVariableSize = 5
    /// Smallest number of bytes a single `INVN` entry can occupy: a plugin key
    /// with an empty name (1 + 2 + 4), the "no cell" tag (1), a zero stack
    /// count (4), a zero equipped count (4), the two outfit words (4 each), and the left
    /// hand (4 + 1).
    static let minimumInventoryEntrySize = 29
    /// Bytes one `INVN` stack occupies: item FormID plus count, both `UInt32`.
    /// Fixed width, so this is the exact size rather than a lower bound.
    static let inventoryStackSize = 8
    /// Bytes one `INVN` equipped entry occupies: a single `UInt32` FormID.
    static let inventoryEquippedSize = 4
    /// Smallest number of bytes a single `SPWN` entry can occupy: a plugin key
    /// with an empty name (1 + 2 + 4), the base FormID (4), an interior cell
    /// tag (1 + 4), six placement floats (24), the scale (4) and the count (4).
    /// A real entry carries a generated key and may name an exterior cell, both
    /// of which are longer, so this is a lower bound rather than the size.
    static let minimumSpawnEntrySize = 48
    /// `SPLV` entry: the smallest key (7) and the level (4).
    static let minimumSpawnLevelSize = 11
    /// Smallest number of bytes a single `PTMR` entry can occupy: a plugin key
    /// with an empty name (1 + 2 + 4), an empty script name (2), the slot byte
    /// (1) and the two `Float64` bit patterns (8 + 8). Nothing in the entry is
    /// optional, so this is also the size of every entry whose names are
    /// empty.
    static let minimumTimerEntrySize = 26
    /// Smallest `PCAL` array: an empty element type (2) and a zero element count (4).
    static let minimumCallArraySize = 6
    /// Smallest `PCAL` call: the flag byte (1), three empty strings (6), a wake tag (1),
    /// a return tag (1), and a zero frame count (4).
    static let minimumCallEntrySize = 13
    /// Smallest `PVAR` script: a plugin key with an empty name (7), the effect flag (1), two
    /// empty strings (4), and a zero variable count (4).
    static let minimumSavedScriptSize = 16
    /// Smallest `PVAR` variable: two empty strings (4) and a value tag (1).
    static let minimumSavedVariableSize = 5
    /// Smallest `PCAL` frame: an empty script name (2), the ordinal (4), the instruction
    /// count (4), the instance flag (1), a return tag (1), the instruction index (4), and
    /// a zero slot count (4).
    static let minimumCallFrameSize = 20
    /// Smallest `PFNC` function: two empty strings (4), the kind (1), an empty return type (2),
    /// the flags (1), and three zero counts (12).
    static let minimumSavedFunctionSize = 20
    /// Smallest `PFNC` instruction: the opcode (1) and a zero operand count (4).
    static let minimumSavedInstructionSize = 5
    /// Smallest typed name of `PFNC` and `PTYP`: two empty strings.
    static let minimumTypedNameSize = 4
    /// Smallest `PTYP` script: an empty name (2) and a zero variable count (4).
    static let minimumScriptTypesSize = 6
    /// Smallest `SMST` event: the number (8), the code (4), four empty member flags (4), four
    /// forms (16), and two values (8).
    static let minimumStoryEventSize = 40
    /// Smallest `GDCR` entry: a plugin key with an empty name (7), no cell (1), a zero count (4).
    static let minimumGuardCrimesEntrySize = 12
    /// Smallest `PFRG` call mark: the call index (4) and the flag byte (1).
    static let minimumFragmentMarkSize = 5
    /// Smallest `PFRG` queued fragment: a plugin key with an empty name (1 + 2 + 4), two empty
    /// strings (2 + 2), the ticket (8), and the flag byte (1).
    static let minimumFragmentEventSize = 20
    /// Smallest `PQSC` entry: two plugin keys with empty names (7 each), an empty script name
    /// (2), and the flag byte (1).
    static let minimumQuestScriptSize = 17
    /// Smallest `PREG` entry: a plugin key with an empty name (7), the effect flag (1), an
    /// empty script name (2), and the kind (1).
    static let minimumRegistrationSize = 11
    /// Smallest `PLOG` entry: an empty name.
    static let minimumUserLogSize = 2
    /// Smallest number of bytes a single `QSTS` entry can occupy: a plugin key
    /// with an empty name (1 + 2 + 4), the running/completed flag byte (1), a
    /// zero stage count (4), a zero objective count (4), a zero global copy count (4),
    /// a zero stored object count (4), and the run (4).
    static let minimumQuestEntrySize = 28
    /// Bytes one `QSTS` reached stage occupies: a single `UInt16` index. Fixed
    /// width, so this is the exact size rather than a lower bound.
    static let questStageSize = 2
    /// Bytes one `QSTS` objective occupies: a `UInt16` index plus its flag
    /// byte. Fixed width, like the stage entry.
    static let questObjectiveSize = 3
    /// Bytes one `QSTS` global copy occupies: a FormID and a float.
    static let questGlobalCopySize = 8
    /// Bytes one `QSTS` stored alias object occupies: an alias ID and a FormID.
    static let questStoredObjectSize = 8
    /// Smallest number of bytes a single `QALS` entry can occupy: a plugin key
    /// with an empty name (1 + 2 + 4) naming the quest, and a zero fill count
    /// (4).
    static let minimumQuestAliasEntrySize = 11
    /// Smallest `QJLG` entry: a plugin key with an empty name (1 + 2 + 4), the stage (2),
    /// and a zero item count (4).
    static let minimumQuestJournalLogEntrySize = 13
    /// Smallest number of bytes one `QALS` fill can occupy: the alias ID (4)
    /// and a plugin key with an empty name (1 + 2 + 4). A generated key is
    /// longer, so this is a lower bound rather than the size.
    static let minimumQuestAliasFillSize = 11
    /// Smallest number of bytes a single `AVAL` entry can occupy: a plugin key
    /// with an empty name (1 + 2 + 4), the "no cell" tag (1) and the three
    /// current-value floats (12). A generated key or a named cell is longer, so
    /// this is a lower bound.
    static let minimumActorValueEntrySize = 20
    /// Smallest number of bytes a single `AVOV` entry can occupy: a plugin key
    /// with an empty name (1 + 2 + 4), the "no cell" tag (1) and a zero value
    /// count (4). An entry with values is longer, so this is a lower bound.
    static let minimumActorValueOverrideEntrySize = 12
    /// Bytes one `AVOV` value record occupies: the actor-value index and the
    /// base-offset, permanent and damage floats.
    static let actorValueOverrideRecordSize = 16
    /// Smallest number of bytes a single `DETH` entry can occupy: a plugin key
    /// with an empty name (1 + 2 + 4), the "no cell" tag (1), the dead and
    /// looted flags (2), the "no resting transform" tag (1), the "no severed node" tag
    /// (1) and the "no head rest" tag (1). A generated key, a named cell or a
    /// recorded transform is longer, so this is a lower bound.
    static let minimumDeathEntrySize = 13
    /// Smallest `HRVS` entry: a plugin key with an empty name (1 + 2 + 4) and the
    /// "no cell" tag (1).
    static let minimumHarvestEntrySize = 8
    /// Smallest `HRVD` entry: a plugin key with an empty name (7) and the day (4).
    static let minimumHarvestDayEntrySize = 11
    /// Smallest `LOCK` entry: the smallest key and cell (8), the locked byte, the
    /// level byte, and the key FormID (4).
    static let minimumLockEntrySize = 14
    /// Smallest `CRST` entry: an interior cell (5) and the hour (8).
    static let minimumCellResetEntrySize = 13
    /// Smallest `CRST` zone: a plugin key with an empty name (7) and the hour (8).
    static let minimumCellResetZoneSize = 15
    /// Smallest `VRST` entry: a plugin key with an empty name (7) and the hour (8).
    static let minimumVendorRestockEntrySize = 15
    /// Smallest `RLOC` entry: the smallest key and cell (8), an interior target (5), and an
    /// empty worldspace (2).
    static let minimumRelocationEntrySize = 15
    /// Smallest `PTHF` entry: the smallest key and cell (8), the count, the place (12), the
    /// space byte, and the move byte.
    static let minimumPathFailureEntrySize = 23
    /// Smallest `PKRN` entry: the smallest key and cell (8), the flight byte, and the package
    /// byte.
    static let minimumPackageProgressEntrySize = 10
    /// Smallest `PKFN` entry: a plugin key with an empty name (7) and two counts (8).
    static let minimumPackageFindsEntrySize = 15
    /// Smallest `PKUN` entry: a plugin key with an empty name (7), a place (25), the flags for
    /// a walk and an update hour (2), and the gait (1).
    static let minimumPackageUnloadedEntrySize = 35
    /// Smallest `PKTR` entry: a plugin key with an empty name (7), the node count (4), two flags
    /// (2), and nine counts (36).
    static let minimumPackageTreeEntrySize = 49
    /// Smallest `RMOT` entry: the smallest key and cell (8) and the motion byte.
    static let minimumMotionTypeEntrySize = 9
    /// Smallest `RDMG` entry: the smallest key and cell (8) and an empty path (2).
    static let minimumDamageModelEntrySize = 14
    /// Smallest `RDLK` entry: the smallest key and cell (8) and a plugin key with an
    /// empty name (1 + 2 + 4).
    static let minimumDoorLinkEntrySize = 15
    static let minimumRandomDoorMemorySize = 11
    /// Smallest `CMST` entry: the smallest key and cell (8) and a plugin key with an
    /// empty name (1 + 2 + 4).
    static let minimumCombatStyleEntrySize = 15
    /// Smallest `ACAU` entry: that of `CMST` and a position (12).
    static let minimumActorCauseEntrySize = 27
    /// Smallest `EQLK` entry: the smallest key and cell (8) and an item count (4).
    static let minimumRemovalLockEntrySize = 12
    /// Smallest `HNDM` entry: the smallest key and cell (8), four empty forms (4), and the
    /// beast form tag (1).
    static let minimumHandMemoryEntrySize = 13
    /// Smallest `RUNS` entry: two keys with an empty name (14), the hand and the flags (2), the
    /// entry count (4), the position (12), the smallest cell (1), the age (4), and the
    /// countdown tag (1).
    static let minimumPlacedRuneSize = 38
    /// Smallest `APQL` entry: the smallest key and cell (8) and an item count (4).
    static let minimumApparatusQualityEntrySize = 12
    /// Smallest `LVRL` entry: the smallest key and cell (8) and the level (4).
    static let minimumLeveledRollEntrySize = 12
    /// Smallest `ACRC` entry: the smallest key and cell (8), the race (4), and the base (4).
    static let minimumActorRaceEntrySize = 16
    /// Smallest `LVPK` entry: the smallest key and cell (8), the level, and a request count.
    static let minimumLeveledPicksEntrySize = 16
    /// Smallest `TABS` entry: the smallest key and cell (8), the use (1), and a plugin key with
    /// an empty name (1 + 2 + 4).
    static let minimumTemporaryActorBaseEntrySize = 16
    /// Smallest `LVPK` request: the list, the asked count, and a pick count (4 each).
    static let minimumLeveledPicksRequestSize = 12
    /// Smallest `LVPK` pick: four numbers (4 each) and the owner flag.
    static let minimumLeveledPickSize = 17
    /// Smallest `QDNM` entry: the smallest key and cell (8), the message, the quest, and the
    /// run (4 each).
    static let minimumQuestDisplayNameEntrySize = 20
    /// Smallest `SCNS` entry: the smallest key and cell (8), the phase (4), the
    /// entered byte, and the two empty list counts (8).
    static let minimumSceneEntrySize = 21
    /// Smallest `MSTS` entry: the smallest key and cell (8), the stat count (4), and the
    /// three use list counts (12).
    static let minimumMiscStatsEntrySize = 24
    /// Smallest `MSTS` stat: the empty name's length (2) and the value (4).
    static let minimumMiscStatRecordSize = 6
    /// `QTRK` entry: the smallest key and cell (8) and the tracked byte.
    static let questTrackingEntrySize = 9
    /// `QJRN` entry: the smallest key and cell (8) and two list counts (8).
    static let minimumQuestJournalRunsEntrySize = 16
    /// Smallest `QJRN` objective: the smallest key (7), the run (4), and a `QSTS` objective (3).
    static let minimumQuestJournalObjectiveSize = 14
    /// Smallest `QJRN` run: the smallest key (7), the run (4), the log stage (2), and three
    /// list counts (12).
    static let minimumQuestJournalRunSize = 25
    /// `SCNP` entry: the smallest key and cell (8) and the pause time (8).
    static let scenePauseEntrySize = 16

    /// `SCNG` entry: the smallest key and cell (8), three bytes, and the scene clock (8).
    static let sceneStageEntrySize = 19
    /// One `SCNS` running action: index (4), start (8), timed byte, duration (4).
    static let sceneActionRecordSize = 17
    /// `SMQS` entry: the smallest key and cell (8), the start time (8), the count (4).
    static let minimumStoryManagerQuestEntrySize = 20
    /// `SMNS` entry: the smallest key and cell (8) and the node count (4).
    static let minimumStoryManagerNodeEntrySize = 12
    /// One `SMNS` node: the smallest plugin key (7) and the start time (8).
    static let minimumStoryNodeStartSize = 15
    /// `QSEV` entry: the smallest key (7), the code (4), four member flags (4), four forms
    /// (16), and two values (8).
    static let minimumQuestStartEventSize = 39
    /// `DLBS` entry: the smallest key and cell (8) and the branch FormID (4).
    static let minimumDialogueBranchEntrySize = 12
    /// `SCRS` entry: the smallest key and cell (8) and four counts (16).
    static let minimumScriptedStateEntrySize = 24
    /// `HELP` entry: the smallest key and cell (8) and the record count (4).
    static let minimumHelpMessageEntrySize = 12
    /// `IDLP` entry: the smallest key and cell (8), an empty plugin name (2), the object
    /// ID (4), and the target byte.
    static let minimumIdlePlayEntrySize = 15
    /// `TRNS` entry: the smallest key and cell (8), seven vectors (84), two speeds and
    /// the progress (12), and the turning byte.
    static let translationEntrySize = 105
    /// `GSEQ` entry: the smallest key and cell (8), an empty name (2), and the seconds (4).
    static let minimumObjectSequenceEntrySize = 14
    /// `SOCL` entry: the smallest key and cell (8) and the flag byte.
    static let minimumSocialStateEntrySize = 9
    /// `AVDM` entry: the smallest key and cell (8) and three amounts (12).
    static let minimumImportedDamageEntrySize = 20
    /// `RIDE` entry: the smallest key and cell (8) and the flag byte.
    static let minimumRideEntrySize = 9
    /// `DYNG` entry: the smallest key and cell (8), the seconds (4), and the killer byte.
    static let minimumDyingTimeEntrySize = 13
    /// `RGDL` and `OBDY` entry: the smallest key and cell (8) and the body count.
    static let minimumRagdollEntrySize = 9
    /// `AGRF` entry: the smallest key and cell (8), an empty project name (2), the motion byte,
    /// and the graph count (2).
    static let minimumActorGraphsEntrySize = 13
    /// `CRIS` entry: the smallest key and cell (8) and the seconds (4).
    static let minimumCorpseRiseEntrySize = 12
    /// One `HELP` record: an empty event name (2), the count (4), the done byte.
    static let minimumHelpMessageRecordSize = 7
    /// `PRUL` entry: the smallest key and cell (8) and two switch bytes.
    static let playerRulesEntrySize = 10
    /// Smallest number of bytes a single `CBTS` entry can occupy: a plugin key
    /// with an empty name (1 + 2 + 4), the "no cell" tag (1) and the hostility
    /// byte (1). A generated key or a named cell is longer, so this is a lower
    /// bound.
    static let minimumCombatStateEntrySize = 9
    /// `TILT` entry: a plugin key with an empty name (1 + 2 + 4) and two floats.
    static let minimumTiltEntrySize = 15
    /// Smallest number of bytes a single `DLGS` entry can occupy: a plugin key
    /// with an empty name (1 + 2 + 4) naming the INFO, and the said count (4).
    /// A generated key is longer, so this is a lower bound rather than the
    /// size. No cell tag travels with the entry: an INFO is a base record that
    /// belongs to no cell, so the byte could only ever hold one value.
    static let minimumDialogueEntrySize = 11
    /// `DLGT` entry: the smallest INFO key (7) and the speaker count (4).
    static let minimumDialogueSaidDayEntrySize = 11
    /// One `DLGT` speaker: the smallest key (7) and the float64 day (8).
    static let minimumDialogueSaidDaySpeakerSize = 15
    /// Smallest number of bytes a single `AEFF` entry can occupy: a plugin key
    /// with an empty name (1 + 2 + 4), the "no cell" tag (1) and a zero effect
    /// count (4). An entry with effects is longer, so this is a lower bound.
    static let minimumActiveEffectEntrySize = 12
    /// Smallest number of bytes one `AEFF` effect can occupy: the sequence (8),
    /// the source kind (4), a plugin key with an empty name for the source
    /// record and for the MGEF (7 each), the "no caster" and "no keyword" tags
    /// (1 each), the mode (4), the detrimental byte (1), duration, the three taper
    /// words, elapsed and end-mark words (4 each), the asleep byte (1) and a zero value
    /// count (4).
    static let minimumActiveEffectSize = 62
    /// The `AEFF` end mark of an effect that ends with its cast. A count of paid seconds in
    /// an older save never reaches it.
    static let endsWithCastMark = UInt32.max
    /// Bytes one `AEFF` value record occupies: the actor-value index, the
    /// magnitude and the applied modifier amount.
    static let activeEffectValueRecordSize = 12
    /// Smallest number of bytes a single `SPLB` entry can occupy: a plugin key
    /// with an empty name (1 + 2 + 4), the "no cell" tag (1), zero counts for
    /// the known, read-book and spent-power lists (4 each) and the two "no
    /// readied spell" tags (1 each). An entry with contents is longer, so this
    /// is a lower bound.
    static let minimumSpellbookEntrySize = 21
    /// Smallest number of bytes one `SPLB` list member can occupy: a plugin key
    /// with an empty name. A generated key is longer, so this is a lower bound.
    static let minimumSpellbookKeySize = 7
    /// Smallest number of bytes one `SPLB` spent-power record can occupy: the
    /// key lower bound plus the whole game day it was spent on.
    static let minimumSpellbookPowerSize = 11
    /// Smallest number of bytes a single `ECHG` entry can occupy: a plugin key
    /// with an empty name (1 + 2 + 4), the "no cell" tag (1) and zero counts for
    /// the charge and worn-item lists (4 each). An entry with contents is
    /// longer, so this is a lower bound.
    static let minimumEnchantedItemEntrySize = 16
    /// Bytes one `ECHG` charge record occupies: the item FormID and the
    /// remaining charge.
    static let enchantedItemChargeRecordSize = 8
    /// Smallest number of bytes one `ECHG` worn-item record can occupy: the item
    /// FormID (4) and a zero sequence count (4).
    static let minimumEnchantedItemWornSize = 8
    /// Bytes one `ECHG` worn-effect sequence occupies.
    static let enchantedItemSequenceSize = 8
    /// Smallest number of bytes a single `PRKS` entry can occupy: a plugin key
    /// with an empty name (1 + 2 + 4), the "no cell" tag (1) and a zero owned
    /// count (4). An entry with contents is longer, so this is a lower bound.
    static let minimumPerkEntrySize = 12
    /// Smallest number of bytes one `PRKS` owned perk can occupy: a plugin key
    /// with an empty name. A generated key is longer, so this is a lower bound.
    static let minimumPerkKeySize = 7
    /// Smallest number of bytes a single `FCTN` entry can occupy: a plugin key
    /// with an empty name (1 + 2 + 4), the "no cell" tag (1) and a zero
    /// membership count (4). An entry with contents is longer, so this is a
    /// lower bound.
    static let minimumFactionEntrySize = 12
    /// Smallest number of bytes one `FCTN` membership can occupy: a plugin key
    /// with an empty name (7) and the signed rank byte. A generated key is
    /// longer, so this is a lower bound.
    static let minimumFactionMembershipSize = 8
    /// Smallest number of bytes a single `RELS` entry can occupy: a plugin key
    /// with an empty name (1 + 2 + 4), the "no cell" tag (1) and a zero
    /// override count (4). An entry with contents is longer, so this is a lower
    /// bound.
    static let minimumRelationshipEntrySize = 12
    /// Smallest number of bytes one `RELS` override can occupy: a plugin key
    /// with an empty name (7) and the signed rank byte. A generated key is
    /// longer, so this is a lower bound.
    static let minimumRelationshipOverrideSize = 8
    /// Smallest number of bytes a single `PLVL` entry can occupy: a plugin key
    /// with an empty name (1 + 2 + 4), the level, experience, perk points,
    /// pending picks and skill increases (4 each) and a zero pick-history count
    /// (4). Nothing but the key and the history is variable, so this is a lower
    /// bound only because a generated key is longer.
    static let minimumPlayerProgressEntrySize = 31
    /// Bytes one `PLVL` attribute pick occupies: the vanilla actor-value index
    /// it names. Fixed width, so this is the exact size.
    static let playerProgressPickSize = 4
    /// Smallest `PLGD` entry: a plugin key with an empty name (1 + 2 + 4) and a zero
    /// skill count (4).
    static let minimumLegendaryEntrySize = 11
    /// One `PLGD` skill row: the actor-value index and the count, 4 bytes each.
    static let legendarySkillRowSize = 8
    /// One `PTRN` entry at its smallest: a plugin key with an empty name (1 + 2 + 4)
    /// and the session count (4).
    static let minimumTrainingEntrySize = 11
    /// Smallest number of bytes a single `CRIM` entry can occupy: a plugin key
    /// with an empty name (1 + 2 + 4), the "no cell" tag (1) and a zero row
    /// count (4). An entry with contents is longer, so this is a lower bound.
    static let minimumCrimeLedgerEntrySize = 12
    /// Smallest number of bytes one `CRIM` row can occupy: a plugin key with an
    /// empty name (7), the gold (4) and one count per `CrimeKind` (4 each). A
    /// generated key is longer, so this is a lower bound.
    static let minimumCrimeLedgerRowSize = 39
    /// Smallest number of bytes a single `STOL` entry can occupy: a plugin key
    /// with an empty name (1 + 2 + 4) and a zero row count (4). There is no
    /// cell tag — the stolen split belongs to the goods, not to a placement.
    static let minimumStolenGoodsEntrySize = 11
    /// Bytes one `STOL` row occupies: the item FormID and the stolen count.
    /// Fixed width, so this is the exact size.
    static let stolenGoodsRowSize = 8
    /// Smallest number of bytes a single `CRVG` entry can occupy: a plugin key
    /// with an empty name (1 + 2 + 4) and a zero row count (4).
    static let minimumViolentCrimeGoldEntrySize = 11
    /// Smallest number of bytes one `CRVG` row can occupy: a plugin key with an
    /// empty name (7) and the violent gold (4).
    static let minimumViolentCrimeGoldRowSize = 11
    /// Smallest number of bytes a single `RELF` entry can occupy: a plugin key
    /// with an empty name (1 + 2 + 4) and a zero row count (4).
    static let minimumRelationshipFavourEntrySize = 11
    /// Smallest number of bytes one `RELF` row can occupy: a plugin key with an
    /// empty name (7) and the rank byte.
    static let minimumRelationshipFavourRowSize = 8
    /// Smallest `TMPR` entry: a plugin key with an empty name (7), the "no cell"
    /// tag (1), and a zero item count (4).
    static let minimumTemperedEntrySize = 12
    /// Smallest `TMPR` item: the FormID and a zero level count.
    static let minimumTemperedItemSize = 8
    /// Bytes one `TMPR` level occupies.
    static let temperedLevelSize = 4
    /// Smallest `ICPY` copy: the level, the soul, and the flags byte.
    static let minimumItemCopySize = 6
    /// Bytes one `ICPY` outfit mark occupies: the owner, the item, the copy, and the outfit.
    static let itemOutfitMarkSize = 16
    /// Smallest `CPOT` or `INGK` entry: the smallest key and cell (8) and a
    /// zero row count (4).
    static let minimumAlchemyEntrySize = 12
    /// Smallest `CPOT` potion: FormID, an empty name (2), the poison byte, the value,
    /// and a zero effect count.
    static let minimumCreatedPotionSize = 15
    /// Smallest `ENCK` entry: the smallest key and cell (8) and two zero counts (8).
    static let minimumEnchantingEntrySize = 16
    /// Smallest `ENCK` made enchantment: id, an empty name (2), capacity, cost per use,
    /// and a zero base count.
    static let minimumMadeEnchantmentSize = 18
    /// One `CPOT` effect: MGEF, magnitude, area, and duration.
    static let createdPotionEffectSize = 16
    /// One `INGK` row: the ingredient and its effect bits.
    static let ingredientKnowledgeRowSize = 5
    /// Smallest `FAVS` entry: the smallest key and cell (8), a zero item count (4), and
    /// a zero hotkey count (4).
    static let minimumFavouritesEntrySize = 16
    /// One `FAVS` hotkey row: the slot byte and the item.
    static let favouriteHotkeySize = 5
}
