// PACK values used by AI schedule selection and procedures. Unknown enum
// values stay raw; malformed fixed-width values throw.
// Layout, sources, and skipped fields: docs/skyrim/formats/packages.md.

import Foundation
public import OpenSkyFormatsCore

nonisolated public struct Package: Equatable, Sendable {
    public struct GeneralFlags: OptionSet, Equatable, Sendable {
        public let rawValue: UInt32

        public init(rawValue: UInt32) {
            self.rawValue = rawValue
        }

        static let offersServices = GeneralFlags(rawValue: 0x0000_0001)
        public static let mustComplete = GeneralFlags(rawValue: 0x0000_0004)
        static let maintainSpeedAtGoal = GeneralFlags(rawValue: 0x0000_0008)
        public static let unlockDoorsAtStart = GeneralFlags(rawValue: 0x0000_0040)
        public static let unlockDoorsOnChange = GeneralFlags(rawValue: 0x0000_0080)
        static let continueIfPlayerNear = GeneralFlags(rawValue: 0x0000_0200)
        public static let oncePerDay = GeneralFlags(rawValue: 0x0000_0400)
        public static let usesPreferredSpeed = GeneralFlags(rawValue: 0x0000_2000)
        static let alwaysSneak = GeneralFlags(rawValue: 0x0002_0000)
        /// Allow Swimming: out of combat, a race that both walks and swims may swim.
        public static let allowsSwimming = GeneralFlags(rawValue: 0x0004_0000)
        public static let ignoreCombat = GeneralFlags(rawValue: 0x0010_0000)
        static let weaponsUnequipped = GeneralFlags(rawValue: 0x0020_0000)
        static let weaponDrawn = GeneralFlags(rawValue: 0x0080_0000)
        static let wearSleepOutfit = GeneralFlags(rawValue: 0x2000_0000)
    }

    public enum Kind: Equatable, Sendable {
        case package
        case template
        case unknown(UInt8)

        init(rawValue: UInt8) {
            switch rawValue {
            case 18: self = .package
            case 19: self = .template
            default: self = .unknown(rawValue)
            }
        }
    }

    /// The game walks for every value it does not name
    /// (docs/skyrim/formats/packages.md#preferred-speed).
    public enum PreferredSpeed: Equatable, Sendable {
        case walk
        case jog
        case run
        case fastWalk

        init(rawValue: UInt8) {
            switch rawValue {
            case 1: self = .jog
            case 2: self = .run
            case 3: self = .fastWalk
            default: self = .walk
            }
        }
    }

    public struct GeneralData: Equatable, Sendable {
        public let flags: GeneralFlags
        let kind: Kind
        let interruptOverride: UInt8
        public let preferredSpeed: PreferredSpeed
        public let interruptFlags: UInt16

        /// Kind 18 or 19: a template it uses must pass its own conditions too
        /// (docs/skyrim/formats/packages.md).
        public var checksTemplateConditions: Bool {
            kind == .package || kind == .template
        }

        /// Offers Services and Continue If Player Near, which the game reads only together.
        public var endsServicesWithoutPlayer: Bool {
            flags.isSuperset(of: [.offersServices, .continueIfPlayerNear])
        }

        /// The actor sneaks while the package runs and it is not in combat.
        public var alwaysSneaks: Bool {
            flags.contains(.alwaysSneak)
        }

        /// Each High update draws the actor's weapon
        /// (docs/skyrim/formats/packages.md#weapon-flags).
        public var holdsWeaponDrawn: Bool {
            flags.contains(.weaponDrawn)
        }

        /// The end of each Travel step empties the actor's hands
        /// (docs/skyrim/formats/packages.md#weapon-flags).
        public var putsWeaponAway: Bool {
            flags.contains(.weaponsUnequipped)
        }

        /// Interrupt override 4: the package runs during combat. One from the combat override
        /// list gets Ignore Combat on its running copy (docs/skyrim/ai/package-schedules.md).
        public var isCombatOverride: Bool {
            interruptOverride == 4
        }

        /// `PKDT` type 9, an Ambush package. No vanilla package has it.
        public var isAmbush: Bool {
            kind == .unknown(9)
        }
    }

    public struct Schedule: Equatable, Sendable {
        /// -1 means any; positive values are 1-based months.
        public let month: Int8
        /// -1 any, 0...6 individual weekdays, 7...10 grouped weekdays.
        public let dayOfWeek: Int8
        /// 0 means any; otherwise a 1-based day of month.
        public let date: Int8
        /// -1 means any; otherwise 0...23.
        public let hour: Int8
        /// -1 means the start of the authored hour; otherwise 0...59.
        public let minute: Int8
        public let durationMinutes: UInt32

        public static let anytime = Schedule(
            month: -1,
            dayOfWeek: -1,
            date: 0,
            hour: -1,
            minute: -1,
            durationMinutes: 0
        )
    }

    public enum LocationKind: Int32, Equatable, Sendable {
        case nearReference = 0
        case inCell = 1
        case nearPackageStart = 2
        case nearEditorLocation = 3
        case nearLinkedReference = 6
        case referenceAlias = 8
        case locationAlias = 9
        /// The value is the index of another data input, which names a reference.
        case dataInput = 11
        case nearSelf = 12
    }

    public struct Location: Equatable, Sendable {
        let rawKind: Int32
        public let value: UInt32
        public let radius: Int32

        public var kind: LocationKind? {
            LocationKind(rawValue: rawKind)
        }

        public var formID: FormID? {
            switch kind {
            case .nearReference, .inCell, .nearLinkedReference:
                value == 0 ? nil : FormID(value)
            default: nil
            }
        }
    }

    public enum TargetKind: Int32, Equatable, Sendable {
        case specificReference = 0
        case objectID = 1
        case objectType = 2
        case linkedReference = 3
        case referenceAlias = 4
        case unknown = 5
        case actor = 6
    }

    public struct Target: Equatable, Sendable {
        let rawKind: Int32
        public let value: UInt32
        let countOrDistance: Int32

        public var kind: TargetKind? {
            TargetKind(rawValue: rawKind)
        }

        /// The place of a target that names one reference, as a location at it: a reference
        /// itself, the actor's linked reference with the keyword in `value`, or an alias.
        public var referenceLocation: Location? {
            switch kind {
            case .specificReference where value != 0:
                Location(rawKind: LocationKind.nearReference.rawValue, value: value, radius: 0)
            case .linkedReference:
                Location(
                    rawKind: LocationKind.nearLinkedReference.rawValue, value: value, radius: 0
                )
            case .referenceAlias:
                Location(rawKind: LocationKind.referenceAlias.rawValue, value: value, radius: 0)
            default: nil
            }
        }
    }

    public enum DataValue: Equatable, Sendable {
        case boolean(Bool)
        case integer(Int32)
        case float(Float)
        case location(Location)
        case target(Target)
        case topic(FormID)
        /// `PDTO` type 1: a dialogue subtype code, such as `HELO`, in place of a `DIAL`.
        case topicSubtype(String)
        case unknown(type: String, bytes: Int)
    }

    /// What a force greet opens with instead of the speaker's normal greeting.
    public enum GreetingTopic: Equatable, Sendable {
        case topic(FormID)
        case subtype(FourCC)
    }

    public struct DataInput: Equatable, Sendable {
        public let index: Int8?
        let type: String
        public let value: DataValue
    }

    public let formID: FormID
    public let editorID: String?
    public let general: GeneralData
    public let schedule: Schedule
    public let conditions: ConditionList
    public let template: FormID?
    public let dataInputs: [DataInput]
    /// Procedure names from template-package PNAM zstrings, in record order.
    public let procedureTypes: [String]
    public let scriptData: ScriptData
    public internal(set) var details = PackageDetails()
    public let skipped: FieldTally
}
