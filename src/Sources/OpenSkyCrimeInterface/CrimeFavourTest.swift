// A unique NPC who likes the player enough lets a crime it saw pass. Values in, a
// yes or no out. See docs/skyrim/formats/placed-references.md (XFVC) and
// docs/skyrim/crime/bounty.md.

public import OpenSkyFormatsESM

/// What the favour test reads of the witness, the player, and the crime's target.
nonisolated public struct CrimeFavourTerms: Equatable, Sendable {
    /// `ACBS` flag 0x20. Only a unique NPC takes the test.
    public var witnessIsUnique: Bool
    /// The witness's relationship rank with the player, 4 lover down to -4 archnemesis.
    public var rank: Int8
    /// The player's Speech.
    public var speech: Float
    /// `XFVC` of the target reference, 0 without one.
    public var targetFavourCost: Float

    public init(witnessIsUnique: Bool, rank: Int8, speech: Float, targetFavourCost: Float) {
        self.witnessIsUnique = witnessIsUnique
        self.rank = rank
        self.speech = speech
        self.targetFavourCost = targetFavourCost
    }
}

/// The favour test rule.
nonisolated public enum CrimeFavourTest {
    /// The crime value of a werewolf transformation.
    public static let werewolfValue: Int64 = 1000

    /// Whether `witness` judges `event` with the favour test at all: only a crime by
    /// the player, never a pickpocket, and never an assault on the witness itself.
    public static func applies(to event: CrimeEvent, witness: ReferenceKey) -> Bool {
        guard event.perpetrator == .player, event.kind != .pickpocket else { return false }
        return !(event.kind == .assault && event.victim == witness)
    }

    /// The value the test starts from. `quoted` is the bounty the crime would cost,
    /// which OpenSky uses for every kind but theft and a werewolf.
    public static func crimeValue(of event: CrimeEvent, quoted: Int32) -> Int64 {
        switch event.kind {
        case .theft: event.stolenValue
        case .werewolf: werewolfValue
        default: Int64(quoted)
        }
    }

    /// The favour points the crime costs.
    public static func points(
        crimeValue: Int64, terms: CrimeFavourTerms, settings: CrimeSettings
    ) -> Int64 {
        let base = Double(crimeValue) + Double(terms.targetFavourCost).rounded(.towardZero)
        let favour = settings.favour
        let factor = Double(favour.speechMaximum)
            + Double(favour.speechMinimum - favour.speechMaximum) * Double(terms.speech) / 100
        let cost = max(1, (base * factor).rounded(.towardZero))
        return Int64(
            (cost * Double(favour.multiplier) + Double(favour.baseValue)).rounded(.towardZero)
        )
    }

    /// Whether the witness lets the crime pass: the points are at most its rank.
    public static func ignores(
        crimeValue: Int64, terms: CrimeFavourTerms, settings: CrimeSettings
    ) -> Bool {
        terms.witnessIsUnique
            && points(crimeValue: crimeValue, terms: terms, settings: settings)
            <= Int64(terms.rank)
    }
}

/// `fSpeechcraftFavorMax`, `fSpeechcraftFavorMin`, `fCrimeFavorMult`, and
/// `iCrimeFavorBaseValue`.
nonisolated public struct CrimeFavourSettings: Equatable, Sendable {
    public var speechMaximum: Float = 1
    public var speechMinimum: Float = 0.5
    public var multiplier: Float = 1
    public var baseValue: Int32 = 0

    public init() {}
}
