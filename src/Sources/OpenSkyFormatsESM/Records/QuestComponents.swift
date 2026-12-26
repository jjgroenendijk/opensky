// The four grouped structures inside a QUST record: stages with their journal
// log entries, objectives with their targets, and alias definitions. See
// Quest.swift for the record's ordering rules and its reference block; the
// grouping state machine that fills these lives in QuestDecoder.swift.

public import Foundation

nonisolated extension Quest {
    /// One INDX group. A quest advances by stage index, and the same index may
    /// legally appear more than once in a record.
    public struct Stage: Equatable, Sendable {
        /// INDX word 0. uint16 per xEdit, and never negative in vanilla data.
        public var index: UInt16 = 0
        public var flags = StageFlags()
        /// QSDT groups under this stage, in file order. More than one means
        /// the journal picks between them by condition.
        public var logEntries: [LogEntry] = []

        /// The first log entry whose conditions the journal would evaluate.
        /// Choosing between several is the runtime's job, not the
        /// decoder's; this is only the file-order default.
        public var primaryLogEntry: LogEntry? {
            logEntries.first { $0.text != nil } ?? logEntries.first
        }
    }

    public struct StageFlags: OptionSet, Equatable, Sendable {
        public let rawValue: UInt8

        public init(rawValue: UInt8) {
            self.rawValue = rawValue
        }

        /// Setting this stage starts the quest.
        public static let startUpStage = StageFlags(rawValue: 1 << 1)
        /// Setting this stage stops the quest.
        public static let shutDownStage = StageFlags(rawValue: 1 << 2)
        /// The next stop keeps the run's instance data (docs/skyrim/quests/flags.md#stage-flags).
        public static let keepsInstanceData = StageFlags(rawValue: 1 << 3)
    }

    /// One QSDT group inside a stage: the journal text shown when the stage is
    /// set, plus the conditions that select it and the quest-ending flags.
    public struct LogEntry: Equatable, Sendable {
        public var flags = LogEntryFlags()
        public var conditions = ConditionList()
        /// CNAM, the journal paragraph. Localized plugins hold a string ID.
        public var text: LString?
        /// NAM0, a QUST this entry starts when it completes its own quest
        /// (docs/skyrim/quests/flags.md#next-quest).
        public var nextQuest: FormID?
        /// SCHR, SCTX, and QNAM left by older Creation Kit versions; xEdit
        /// marks them unused. Raw bytes, in file order.
        var legacyFields: [Data] = []
    }

    public struct LogEntryFlags: OptionSet, Equatable, Sendable {
        public let rawValue: UInt8

        public init(rawValue: UInt8) {
            self.rawValue = rawValue
        }

        public static let completeQuest = LogEntryFlags(rawValue: 1 << 0)
        public static let failQuest = LogEntryFlags(rawValue: 1 << 1)
    }

    /// One QOBJ group: an objective line in the journal and the map targets
    /// it points at.
    public struct Objective: Equatable, Sendable {
        /// QOBJ. By convention it matches a stage index, but nothing enforces
        /// that, and duplicates are legal.
        public var index: UInt16 = 0
        var flags = ObjectiveFlags()
        /// NNAM, the objective text. Required by xEdit; absent only in
        /// malformed data.
        public var displayText: LString?
        public var targets: [Target] = []

        /// The objective is met by itself or by the one before it.
        public var isOredWithPrevious: Bool {
            flags.contains(.oredWithPrevious)
        }
    }

    public struct ObjectiveFlags: OptionSet, Equatable, Sendable {
        public let rawValue: UInt32

        public init(rawValue: UInt32) {
            self.rawValue = rawValue
        }

        /// This objective is satisfied by itself or the previous one.
        static let oredWithPrevious = ObjectiveFlags(rawValue: 1 << 0)
    }

    /// One QSTA group: which alias the compass marker points at.
    ///
    ///   0  int32  alias ID, or a direct reference FormID for the record-level
    ///             legacy target array
    ///   4  uint8  compass marker ignores locks
    ///   5  3      unused
    public struct Target: Equatable, Sendable {
        /// The QSTA word. Read as the alias ID for an objective target and as
        /// a reference FormID for a record-level legacy target, which is why
        /// it is kept as the raw signed word plus the two typed accessors.
        var rawTarget: Int32 = 0
        public internal(set) var compassMarkerIgnoresLocks = false
        public var conditions = ConditionList()

        /// Alias ID this target follows, for an objective target.
        public var aliasID: Int32 {
            rawTarget
        }

        /// Reference this target points at, for a legacy record-level target.
        var reference: FormID {
            FormID(UInt32(bitPattern: rawTarget))
        }
    }

    /// One ALST (reference) or ALLS (location) group. The fill type is implied by
    /// which exclusive subrecords appear, so each slot decodes into its own
    /// property and `fillType` reports the choice afterwards.
    public struct Alias: Equatable, Sendable {
        /// ALST / ALLS. The number scripts and conditions address the alias by.
        public let id: UInt32
        public let category: AliasCategory
        /// ALID, the authoring name — "QuestGiver", "Location". Substituted
        /// into journal text through the <Alias=Name> markup.
        public var name: String?
        public var flags = AliasFlags()
        /// ALFI, the alias this one is forced into when it fills.
        public var forceIntoAlias: Int32?

        // Fill-type slots, one per documented subrecord.
        public var forcedReference: FormID? // ALFR
        public var uniqueActor: FormID? // ALUA
        public var forcedLocation: FormID? // ALFL
        public var aliasReference: Int32? // ALFA
        public var referenceType: FormID? // ALRT
        public var keyword: FormID? // KNAM
        public var externalQuest: FormID? // ALEQ
        public var externalAlias: Int32? // ALEA
        public var createdObject: FormID? // ALCO
        /// ALCA: low 16 bits are the alias to create at; `createInFlag` switches
        /// "create at" to "create in".
        public var createAt: UInt32?
        public static let createInFlag: UInt32 = 0x8000_0000
        public var createLevel: UInt32? // ALCL
        public var nearAlias: Int32? // ALNA
        public var nearType: UInt32? // ALNT
        var fromEvent: UInt32? // ALFE
        public var eventData: UInt32? // ALFD

        /// The CTDA run inside the alias — the "match conditions" the fill
        /// search uses, not conditions on the quest.
        public var matchConditions = ConditionList()
        /// KSIZ/KWDA: keywords added to the target for the quest's duration.
        public var keywords = KeywordList()
        /// COCT as written; advisory, exactly as on CONT.
        public var declaredItemCount: UInt32?
        /// CNTO: items given to the target for the quest's duration.
        public var items: [AliasItem] = []
        public var spells: [FormID] = [] // ALSP
        public var factions: [FormID] = [] // ALFC
        public var packages: [FormID] = [] // ALPC
        public var displayName: FormID? // ALDN
        var voiceTypes: FormID? // VTCK
        public var spectatorOverride: FormID? // SPOR
        public var observeDeadBodyOverride: FormID? // OCOR
        public var guardWarnOverride: FormID? // GWOR
        public var combatOverride: FormID? // ECOR

        public init(id: UInt32, category: AliasCategory) {
            self.id = id
            self.category = category
        }

        /// One branch per documented fill subrecord, in the Creation Kit's
        /// own union order.
        public var fillType: AliasFillType {
            if forcedReference != nil {
                return .specificReference
            }
            if uniqueActor != nil {
                return .uniqueActor
            }
            if forcedLocation != nil {
                return .specificLocation
            }
            if aliasReference != nil, referenceType != nil {
                return .locationAliasReference
            }
            if aliasReference != nil, keyword != nil {
                return .referenceAliasLocation
            }
            if aliasReference != nil {
                // ALFA without its companion: the category still says which of
                // the two forms was meant.
                return category == .reference ? .locationAliasReference : .referenceAliasLocation
            }
            if externalQuest != nil {
                return .externalAlias
            }
            if createdObject != nil {
                return .createReferenceToObject
            }
            if nearAlias != nil {
                return .nearAlias
            }
            if fromEvent != nil {
                return .fromEvent
            }
            return .none
        }
    }

    /// One CNTO entry: an item added to the alias target for the quest.
    /// No COED follows these, unlike the container form.
    public struct AliasItem: Equatable, Sendable {
        public let item: FormID
        public let count: Int32
    }

    /// How the alias gets its value, derived from which slots were filled.
    /// The order matches the Creation Kit's own union order, so an alias
    /// that somehow carries two fill subrecords reports the one the editor
    /// would have shown.
    public enum AliasFillType: Equatable, Sendable {
        /// Ref: ALFR names a specific placed reference.
        case specificReference
        /// Ref: ALUA names an NPC whose unique instance fills the alias.
        case uniqueActor
        /// Ref: ALFA + ALRT — a location alias plus an LCRT ref type.
        case locationAliasReference
        /// Loc: ALFL names a specific LCTN.
        case specificLocation
        /// Loc: ALFA + KNAM — a reference alias plus a keyword.
        case referenceAliasLocation
        /// Loc/Ref: ALEQ + ALEA copy an alias from another quest.
        case externalAlias
        /// Ref: ALCO creates a new instance of a base object.
        case createReferenceToObject
        /// Ref: ALNA + ALNT match a reference near another alias.
        case nearAlias
        /// Loc/Ref: ALFE + ALFD fill from a story-manager event.
        case fromEvent
        /// No fill subrecord: filled by script, forced in from another
        /// alias (ALFI), or matched purely on conditions.
        case none

        public var name: String {
            switch self {
            case .specificReference: "specific reference"
            case .uniqueActor: "unique actor"
            case .locationAliasReference: "location alias reference"
            case .specificLocation: "specific location"
            case .referenceAliasLocation: "reference alias location"
            case .externalAlias: "external alias"
            case .createReferenceToObject: "create reference to object"
            case .nearAlias: "near alias"
            case .fromEvent: "from event"
            case .none: "none"
            }
        }
    }

    public struct AliasFlags: OptionSet, Equatable, Sendable {
        public let rawValue: UInt32

        public init(rawValue: UInt32) {
            self.rawValue = rawValue
        }

        /// "Reserves Reference": no alias of another quest may take the target,
        /// unless that alias has `allowReserved`.
        public static let reservesReference = AliasFlags(rawValue: 1 << 0)
        public static let optional = AliasFlags(rawValue: 1 << 1)
        /// Ref. The alias target is a quest object, undroppable while the
        /// quest runs.
        public static let questObject = AliasFlags(rawValue: 1 << 2)
        public static let allowReuseInQuest = AliasFlags(rawValue: 1 << 3)
        /// Ref. A dead actor may fill the alias.
        public static let allowDead = AliasFlags(rawValue: 1 << 4)
        /// Ref. Find Matching Reference searches only the loaded area.
        public static let matchInLoadedArea = AliasFlags(rawValue: 1 << 5)
        /// Ref. Makes the target essential while the quest runs.
        public static let essential = AliasFlags(rawValue: 1 << 6)
        /// Ref. A disabled reference may fill the alias.
        public static let allowDisabled = AliasFlags(rawValue: 1 << 7)
        /// Ref. A reference another quest reserved may fill the alias.
        public static let allowReserved = AliasFlags(rawValue: 1 << 9)
        /// Loc and Ref. The run stores the alias's object for `<Alias=...>` text.
        public static let storesText = AliasFlags(rawValue: 1 << 8)
        /// Ref. Makes the target protected while the quest runs.
        public static let protected = AliasFlags(rawValue: 1 << 10)
        /// Ref. A destroyed object may fill the alias.
        public static let allowDestroyed = AliasFlags(rawValue: 1 << 12)
        /// Ref. Find Matching Reference prefers the match closest to the player.
        public static let matchClosest = AliasFlags(rawValue: 1 << 13)
        /// Ref. A reference the alias creates is disabled as soon as it exists.
        public static let createdDisabled = AliasFlags(rawValue: 1 << 15)
        /// Ref. A reference that enters gets a display name bound to the run, even without
        /// `ALDN` (docs/skyrim/quests/flags.md#alias-flags).
        public static let usesStoredText = AliasFlags(rawValue: 1 << 14)
        /// Ref. A reference that leaves loses the alias's `ALDN` display name.
        public static let clearsNameWhenRemoved = AliasFlags(rawValue: 1 << 17)
        /// Loc. A cleared location may fill the alias (docs/skyrim/quests/flags.md).
        public static let allowCleared = AliasFlags(rawValue: 1 << 16)
    }

    /// Which subrecord opened the group. Location aliases resolve to an
    /// LCTN, reference aliases to a placed ACHR or REFR.
    public enum AliasCategory: Equatable, Sendable {
        case reference
        case location
    }
}
