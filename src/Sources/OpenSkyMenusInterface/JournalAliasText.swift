import Foundation
public import OpenSkyFormatsESM
public import OpenSkyGameData

/// Resolves one quest alias to the display name of whatever fills it, and
/// substitutes those names into journal text.
nonisolated public struct QuestAliasNaming: Sendable {
    /// Opening delimiter of a replacement tag.
    public static let tagOpen: Character = "<"
    public static let tagClose: Character = ">"
    /// Tag body prefix, matched case-insensitively because the Creation Kit
    /// has never treated authored names as case-sensitive.
    public static let aliasKeyword = "alias"

    /// Naming that resolves nothing, so every tag survives as written.
    public static let none: QuestAliasNaming = {
        var naming = QuestAliasNaming { _, _ in nil }
        naming.marksMissingTags = false
        return naming
    }()

    private let name: @Sendable (FormID, UInt32) -> String?
    package let isFemale: @Sendable (FormID, UInt32) -> Bool?
    /// The `SHRT` short name of what fills one alias, for `<Alias.ShortName=...>`.
    public var shortName: @Sendable (FormID, UInt32) -> String? = { _, _ in nil }
    /// The race name of what fills one alias, for `<Alias.Race=...>`.
    public var raceName: @Sendable (FormID, UInt32) -> String? = { _, _ in nil }
    /// The `FULL` of the `MESG` an alias of this quest has as its display name (`ALDN`).
    public var displayMessage: @Sendable (FormID, FormID) -> String? = { _, _ in nil }
    /// `<Alias=Player>` works in a quest with no `Player` alias.
    public var player: AliasFill?
    public var pronouns = GameSettingTexts<PronounText>.vanilla
    /// What a quest's `<Global=...>` tag shows for the global with this editor ID. Nil
    /// for a global the quest does not list (docs/skyrim/ui/journal.md#text-replacement).
    public var global: @Sendable (FormID, String) -> Float? = { _, _ in nil }
    /// Whether the global with this editor ID is a float, which prints two decimals.
    public var globalIsFloat: @Sendable (String) -> Bool = { _ in false }
    /// The word for what the first alias is to the second, by their relationship record. Nil
    /// for an alias stands for the player.
    public var relationshipWord: @Sendable (FormID, UInt32?, UInt32?) -> String? = { _, _, _ in
        nil
    }

    public var replacementTexts = GameSettingTexts<TextReplacementText>.vanilla
    /// A tag whose alias or global has no value shows `sInvalidTagString`. Off, it stays
    /// as written, for a listing with no session behind it.
    public var marksMissingTags = true

    public init(
        name: @escaping @Sendable (FormID, UInt32) -> String?,
        isFemale: @escaping @Sendable (FormID, UInt32) -> Bool? = { _, _ in nil }
    ) {
        self.name = name
        self.isFemale = isFemale
    }

    /// Display name filling one alias of one quest, or nil when nothing does.
    public func name(ofAlias aliasID: UInt32, in quest: FormID) -> String? {
        name(quest, aliasID)
    }
}

/// What fills one alias: the name, and the sex and race the subtags need.
nonisolated public struct AliasFill: Equatable, Sendable {
    public var name: String
    public var isFemale: Bool?
    /// Empty or nil gives the full name.
    public var shortName: String?
    public var race: String?

    public init(name: String, isFemale: Bool?, shortName: String? = nil, race: String? = nil) {
        self.name = name
        self.isFemale = isFemale
        self.shortName = shortName
        self.race = race
    }
}

/// The words of the `<Alias.Pronoun...>` and `<Alias.Gender=...>` tags.
nonisolated public enum PronounText: String, GameSettingTextKey {
    case male = "sPronounMale", female = "sPronounFemale"
    case objectMale = "sPronounObjMale", objectFemale = "sPronounObjFemale"
    case possessiveMale = "sPronounPosMale", possessiveFemale = "sPronounPosFemale"
    case possessiveObjectMale = "sPronounPosObjMale"
    case possessiveObjectFemale = "sPronounPosObjFemale"
    case reflexiveMale = "sPronounRefMale", reflexiveFemale = "sPronounRefFemale"
    case intensiveMale = "sPronounIntMale", intensiveFemale = "sPronounIntFemale"
    case genderMale = "sGenderMale", genderFemale = "sGenderFemale"

    public var fallback: String {
        switch self {
        case .male: "he"
        case .female: "she"
        case .objectMale: "him"
        case .objectFemale, .possessiveObjectFemale: "her"
        case .possessiveMale, .possessiveObjectMale: "his"
        case .possessiveFemale: "hers"
        case .reflexiveMale, .intensiveMale: "himself"
        case .reflexiveFemale, .intensiveFemale: "herself"
        case .genderMale: "male"
        case .genderFemale: "female"
        }
    }

    /// The two words of one lower-cased subtag, or nil when it is no pronoun.
    package static func pair(subtag: String) -> (male: Self, female: Self)? {
        switch subtag {
        case "pronoun": (.male, .female)
        case "pronounobj": (.objectMale, .objectFemale)
        case "pronounpos": (.possessiveMale, .possessiveFemale)
        case "pronounposobj": (.possessiveObjectMale, .possessiveObjectFemale)
        case "pronounref": (.reflexiveMale, .reflexiveFemale)
        case "pronounint": (.intensiveMale, .intensiveFemale)
        case "gender": (.genderMale, .genderFemale)
        default: nil
        }
    }
}
