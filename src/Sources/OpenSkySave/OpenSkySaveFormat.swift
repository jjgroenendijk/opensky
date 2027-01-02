// OpenSky's own save format, not Bethesda's `.ess`. Bytes after the header are a pure
// function of the snapshot and fingerprint. The body is tagged chunks: a new chunk is
// additive (older builds skip it, and an untouched session writes none), while a
// component kind inside `RDLT` is versioned by `formatVersion`. Every count is checked
// against the remaining bytes before an allocation. See docs/skyrim/saves/backups.md.

public import Foundation

/// Names and version constants of the OpenSky native save container.
nonisolated public enum OpenSkySaveFormat: Sendable {
    /// File magic: ASCII "OSAV", four bytes, first in the file.
    public static let magic = Data("OSAV".utf8)
    /// Version of the layout this build writes and is the only one it reads.
    public static let currentVersion: UInt32 = 1
    /// File extension for saves written by this engine.
    public static let fileExtension = "osav"

    /// Four-character chunk tags defined in version 1.
    public enum ChunkTag: Sendable {
        /// Generated-reference allocator position. Payload is exactly one
        /// `UInt64`.
        public static let allocator = "GALC"
        /// Runtime reference deltas, one entry per dirty reference.
        public static let referenceDeltas = "RDLT"
        /// Runtime global overrides, one entry per global. An additive chunk, so
        /// `currentVersion` did not change.
        public static let globalValues = "GVAR"
        /// Game clock: one `Float64` bit pattern, `GameClock.totalGameSeconds`, then
        /// `carriedDays` when not 0. Absent restores the vanilla-start clock.
        public static let clock = "CLOK"
        /// Papyrus script instances with their variables. A chunk, not an `RDLT`
        /// component kind, so older builds skip it instead of refusing the file.
        public static let papyrusScripts = "PSCR"
        /// Pending Papyrus update timers, one entry per armed slot of a persistent
        /// instance. No armed timer writes no chunk.
        public static let papyrusTimers = "PTMR"
        /// Papyrus calls that were running or waiting, with the arrays they share.
        public static let papyrusCalls = "PCAL"
        /// Script variables with an object or an array, and the scripts of running magic
        /// effects. Their arrays are those of `PCAL`.
        static let papyrusVariables = "PVAR"
        /// The quest fragments that are queued or wait, and which calls wait for them.
        static let papyrusFragments = "PFRG"
        /// The quest and alias of each quest script.
        static let papyrusQuestScripts = "PQSC"
        /// What scripts registered for, but the update timers of `PTMR`.
        static let papyrusRegistrations = "PREG"
        /// The names of the open user logs.
        static let papyrusUserLogs = "PLOG"
        /// The code of the functions that the frames of `PCAL` run.
        static let papyrusFunctions = "PFNC"
        /// The declared types of script variables.
        static let papyrusTypes = "PTYP"
        /// Runtime inventories: stacks and equipped set per deviating owner. Kept out of
        /// `RDLT` (an entry whose only component is inventory is omitted there), so older
        /// builds still load the save. The decoder merges both back into one delta.
        static let inventories = "INVN"
        /// Spawned references, such as dropped items. A chunk for the same reason as
        /// `INVN`.
        static let spawnedReferences = "SPWN"
        /// The leveled difficulty of each spawned actor that has one.
        static let spawnLevels = "SPLV"
        /// Quest runtime state: running, stage and objective deviations per quest.
        static let questStates = "QSTS"
        /// Filled quest aliases per quest. A sibling of `QSTS`: its entries have no
        /// per-entry length, so appending a field would break older readers.
        static let questAliases = "QALS"
        /// Filled location aliases. Separate from QALS so old readers skip
        /// location targets instead of misparsing QALS's flat entries.
        static let questLocationAliases = "QLOC"
        /// The journal's newest log entry per quest. A sibling of `QSTS` for the same
        /// reason as `QALS`.
        static let questJournalLogs = "QJLG"
        /// Actor values: current health, magicka and stamina below full. Current values
        /// only; maximums come from the records.
        static let actorValues = "AVAL"

        /// Actor-value overrides: index, base offset, permanent and damage modifier per
        /// value. A sibling of `AVAL` (fixed layout). It replaced `AVGN`, which stored an
        /// absolute base, under a new tag so neither is misread as the other. The
        /// temporary modifier is skipped: `AEFF` rebuilds it, so saving it would double it.
        static let actorValueOverrides = "AVOV"

        /// Death states with the resting root transform. Not the per-bone pose, so a
        /// reloaded corpse lies in rest pose (docs/skyrim/physics/ragdoll.md).
        static let deaths = "DETH"

        /// Hostility toward the player, where not neutral. The player's own combat state
        /// is derived, so it is not saved.
        static let combatStates = "CBTS"

        /// Each actor's ground tilt, apart from its transform's stored angles.
        static let tilts = "TILT"

        /// Dialogue said-state, one entry per said INFO. Offered topics are derived from
        /// records and quest state, so they are not saved.
        static let dialogueStates = "DLGS"
        /// The game day each speaker last said an INFO with a reset time. Apart
        /// from `DLGS`, so an older build skips it and still loads the counts.
        static let dialogueSaidDays = "DLGT"

        /// Active timed magic effects per actor, with remaining duration. Each owns part
        /// of a temporary slot, which load rebuilds from here. Instant effects already
        /// live in `AVAL` and `AVOV`.
        static let activeEffects = "AEFF"

        /// Spellbooks: known spells, read books, spent powers and readied hands. A cast in
        /// progress is frame state and is not saved.
        static let spellbooks = "SPLB"

        /// Enchanted items: spent weapon charge and the `AEFF` effects each worn item owns.
        /// Not in `INVN`, whose entries are counts; both halves stay together so reloaded
        /// effects can be taken off.
        static let enchantedItems = "ECHG"

        /// Owned perks per actor. Ranks come from the `NNAM` chain and perk abilities
        /// are rebuilt on load, so neither is stored.
        static let perks = "PRKS"

        /// Faction memberships per actor. Hostility is derived from these and the
        /// records, so it is not saved; `CBTS` holds only the explicit override.
        static let factions = "FCTN"

        /// Scripted relationship ranks: per actor, one row per other actor. Both
        /// directions are stored, as `RelationshipRuntime` writes both.
        static let relationships = "RELS"

        /// The player's level progress, only after level 1: level, banked experience,
        /// perk points, owed and made picks. A pick's points live in `AVOV`.
        static let playerProgress = "PLVL"
        /// Legendary counts per skill. A sibling of `PLVL`, whose entries have no
        /// length, so appending a field there would break older readers.
        static let legendarySkills = "PLGD"
        /// Training sessions bought since the last level-up. A sibling of `PLVL` for
        /// the same reason as `PLGD`.
        static let trainingSessions = "PTRN"

        /// Crime ledgers: per faction, the bounty and four crime counts. An unwitnessed
        /// crime moves a count but not the gold.
        static let crimeLedgers = "CRIM"

        /// Stolen goods: per owner, one row per item with its stolen count. A sibling of
        /// `INVN`, which keeps the summed totals so older builds read a full inventory.
        static let stolenGoods = "STOL"

        /// Tempered copies: per owner and item, one quality level per improved copy.
        /// A sibling of `INVN`, whose rows have no room for a quality.
        static let temperedItems = "TMPR"
        /// Every distinct item copy: quality, soul, charge, and made enchantment. Written
        /// beside `TMPR`, which older builds still read, and preferred over it.
        static let itemCopies = "ICPY"
        /// Potions and poisons brewed at an alchemy lab, which no plugin holds.
        static let createdPotions = "CPOT"
        /// The ingredient effects the player has learned, one bit per effect.
        static let ingredientKnowledge = "INGK"
        /// The poison on each weapon and the doses it has left.
        /// The player's favourite items and the hotkeys bound to them.
        static let favourites = "FAVS"
        /// The enchantments the player knows and the ones made at an enchanter.
        static let enchanting = "ENCK"

        /// Violent crime gold: per faction, the violent part of the `CRIM` row. A sibling,
        /// because `CRIM` rows have a fixed layout; `CRIM` keeps the total.
        static let violentCrimeGold = "CRVG"
        /// Relationship favour: per pair, the rank it held when it first reached Friend.
        /// A sibling, because `RELS` overrides have a fixed layout.
        static let relationshipFavour = "RELF"

        /// Harvested flora and trees. Presence means harvested.
        static let harvests = "HRVS"
        /// The game day of each timed harvest. Additive beside `HRVS`, so an older
        /// build skips it and keeps the plant harvested.
        static let harvestDays = "HRVD"
        /// Runtime lock state of doors and containers.
        static let locks = "LOCK"
        /// References moved into another cell, and the cell that draws them.
        static let relocations = "RLOC"
        /// How often an actor's path failed at one spot.
        static let pathFailures = "PTHF"
        /// Where each loaded actor is in its package.
        static let packageProgress = "PKRN"
        /// What the Find steps of those packages found.
        static let packageFinds = "PKFN"
        /// The walks of the unloaded actors among them.
        static let packageUnloaded = "PKUN"
        /// The branches, the waiting steps, and the sandboxes of those packages.
        static let packageTrees = "PKTR"
        /// Motion types scripts set with `SetMotionType`.
        static let motionTypes = "RMOT"
        /// Models destruction stages swapped in.
        static let damageModels = "RDMG"
        /// The doors random doors linked to.
        static let doorLinks = "RDLK"
        /// The worn items scripts locked on with prevent removal.
        static let removalLocks = "EQLK"
        /// What the hands get back when a two-handed thing, a bound weapon, or a beast form ends.
        static let handMemory = "HNDM"
        /// The cast runes that wait on the ground.
        static let placedRunes = "RUNS"
        /// The combat styles set on placed actors.
        static let combatStyles = "CMST"
        /// The actors to blame for what references do.
        static let actorCauses = "ACAU"
        /// The qualities scripts gave apparatus records.
        static let apparatusQualities = "APQL"
        /// The player level each placed actor and container froze for its leveled lists.
        static let leveledRolls = "LVRL"
        /// The entries that those leveled lists gave.
        static let leveledPicks = "LVPK"
        /// The races scripts gave placed actors.
        static let actorRaces = "ACRC"
        /// The temporary bases of leveled actors.
        static let temporaryActorBases = "TABS"
        static let questDisplayNames = "QDNM"
        /// Playing scenes: phase, started actions, and completed actions.
        static let scenes = "SCNS"
        /// The pause time of each paused scene. Apart from `SCNS`, whose entries have no
        /// per-entry length, so an older build skips it and loads the scene unpaused.
        static let scenePauses = "SCNP"
        /// The step, pause reasons, and scene clock of each playing scene.
        static let sceneStages = "SCNG"
        /// Quests the story manager started: last start time and start count.
        static let storyManagerQuests = "SMQS"
        /// When each story-manager node last started its quests.
        static let storyManagerNodes = "SMNS"
        /// The story events that wait for their walk, and the mark of the start-game pass.
        static let storyManagerState = "SMST"
        /// The crimes each guard chases the player for.
        static let guardCrimes = "GDCR"
        /// The story events of quests whose start-up has not run yet.
        static let questStartEvents = "QSEV"
        /// Speakers in an exclusive dialogue branch.
        static let dialogueBranches = "DLBS"
        /// Help messages per input event: times shown and whether the event happened.
        static let helpMessages = "HELP"
        /// God mode and the crime-report switch scripts set for the player.
        static let playerRules = "PRUL"
        /// The player's misc stats: name and value.
        static let miscStats = "MSTS"
        /// Whether the player tracks each quest the journal showed.
        static let questTracking = "QTRK"
        /// The journal's objectives over every run, and the text data of the older runs.
        static let questJournalRuns = "QJRN"
        /// Flags, values, and form links scripts set on forms.
        static let scriptedStates = "SCRS"
        /// The game hour the player last left each cell, for the cell reset.
        static let cellResets = "CRST"
        /// The game hour each merchant chest was last stocked, for the vendor restock.
        static let vendorRestocks = "VRST"
        /// The idle each actor plays and the idle's target.
        static let idlePlays = "IDLP"
        /// Running `TranslateTo` moves.
        static let translations = "TRNS"
        /// Sequences that scripts play on placed meshes.
        static let objectSequences = "GSEQ"
        /// Each actor's social timers and the conversation it started.
        static let socialStates = "SOCL"
        /// Damage an imported Skyrim save gave an actor, before its values are first written.
        static let importedDamage = "AVDM"
        /// Who rides what, and the player's last ridden horse.
        static let rides = "RIDE"
        /// The time until the `OnDeath` of actors that just died, and their killers.
        static let dyingTimes = "DYNG"
        /// The bodies of each corpse.
        static let ragdolls = "RGDL"
        /// The bodies of each moved object that has several.
        static let objectBodies = "OBDY"
        /// The behaviour graphs of each loaded actor.
        static let actorGraphs = "AGRF"
        /// The corpses that get up.
        static let corpseRises = "CRIS"
    }

    /// Bits of a `SOCL` entry's flag byte. Bits 0 to 2 mark the social timer, the
    /// recent-partner timer, and the body check age; each set bit adds one float64.
    enum SocialFlag: Sendable {
        static let conversation: UInt8 = 1 << 3
    }

    /// Discriminator byte in front of a serialized `ReferenceKey`.
    public enum KeyTag: Sendable {
        public static let plugin: UInt8 = 0
        public static let generated: UInt8 = 1
    }

    /// Discriminator byte in front of a serialized `CellSceneLocation`.
    public enum CellTag: Sendable {
        public static let absent: UInt8 = 0
        static let exterior: UInt8 = 1
        static let interior: UInt8 = 2
    }

    /// Discriminator byte in front of a serialized `PapyrusValue` in `PSCR`.
    ///
    /// Only the five persistable kinds have a tag. `PapyrusValue.object` and
    /// `.array` hold runtime-allocated identity with no world meaning, so the
    /// encoder writes them as `none` rather than inventing a wire shape for a
    /// handle that means nothing after a reload.
    enum ValueTag: Sendable {
        static let none: UInt8 = 0
        static let boolean: UInt8 = 1
        static let integer: UInt8 = 2
        static let float: UInt8 = 3
        static let string: UInt8 = 4
    }

    /// Bits of a `QSTS` entry's quest-level flag byte. Ours, not Bethesda's:
    /// the DNAM bits a QUST record carries describe what the plugin authored,
    /// while these describe what the session did.
    enum QuestFlag: Sendable {
        static let running: UInt8 = 1 << 0
        static let completed: UInt8 = 1 << 1
        static let failed: UInt8 = 1 << 2
        /// A start succeeded before, for "Run Once".
        static let hasRun: UInt8 = 1 << 3
        /// A queued start follows the objectives: phase, order, stages, objectives.
        static let startRequest: UInt8 = 1 << 4
    }

    /// Bits of a `QSTS` objective's flag byte, in the order the three Papyrus
    /// natives are usually called: displayed, completed, failed.
    enum QuestObjectiveFlag: Sendable {
        static let displayed: UInt8 = 1 << 0
        static let completed: UInt8 = 1 << 1
        static let failed: UInt8 = 1 << 2
    }
}
