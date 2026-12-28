// The crime numbers that come from game settings, not from a faction's `CRVA`: the
// default prices a "Use Defaults" faction charges, the jail sentence, how far an
// alarm reaches a guard, and the trespass grace period. Defaults are the CK wiki's
// Category:Settings values. See docs/skyrim/crime/bounty.md and docs/skyrim/crime/jail.md.

public import OpenSkyFormatsESM
public import OpenSkyGameData

/// The prices a crime faction with the `crimeGoldUseDefaults` flag charges.
nonisolated public struct CrimePrices: Equatable, Sendable {
    public var murder: Int32
    public var assault: Int32
    public var trespass: Int32
    public var pickpocket: Int32
    public var stealMultiplier: Float
    public var escape: Int32
    public var werewolf: Int32

    public init(
        murder: Int32, assault: Int32, trespass: Int32, pickpocket: Int32,
        stealMultiplier: Float, escape: Int32, werewolf: Int32
    ) {
        self.murder = murder
        self.assault = assault
        self.trespass = trespass
        self.pickpocket = pickpocket
        self.stealMultiplier = stealMultiplier
        self.escape = escape
        self.werewolf = werewolf
    }

    /// The prices a faction's own `CRVA` sets. Only the "Use Defaults" flag fills in a
    /// price, so a short record charges 0 for a theft, an escape, and a werewolf.
    public init(values: Faction.CrimeValues) {
        self.init(
            murder: Int32(values.murder), assault: Int32(values.assault),
            trespass: Int32(values.trespass), pickpocket: Int32(values.pickpocket),
            stealMultiplier: values.stealMultiplier ?? 0,
            escape: Int32(values.escape ?? 0), werewolf: Int32(values.werewolf ?? 0)
        )
    }
}

nonisolated public struct CrimeSettings: Equatable, Sendable {
    /// `iCrimeGoldMurder`, `iCrimeGoldAttack`, `iCrimeGoldTrespass`,
    /// `iCrimeGoldPickpocket`, `fCrimeGoldSteal`, and `iCrimeGoldEscape`. A werewolf has
    /// no default price.
    public var defaultPrices = CrimePrices(
        murder: 1000, assault: 40, trespass: 5, pickpocket: 25,
        stealMultiplier: 0.5, escape: 100, werewolf: 0
    )
    /// `iCrimeDaysInPrisonMod`: gold of bounty per day of sentence.
    public var goldPerJailDay = 100
    /// `iCrimeMaxNumberofDaysinJail`: the longest sentence.
    public var maximumJailDays = 7
    /// `fCrimeGoldSkillPenaltyMult`: skills a sentence clears per gold of bounty.
    public var goldSkillPenalty: Float = 0.1
    /// `iCrimeAlarmRecDistance`: how far, in world units, a witness's alarm reaches
    /// a guard. That this is the setting's meaning is OpenSky's reading of its name.
    public var alarmDistance: Float = 4000
    /// UESP "Skyrim:Crime": "you will receive a bounty after 30 seconds". No setting
    /// holds it.
    public var trespassGraceSeconds: Double = 30
    /// `iTrespassWarnings`: how many times an owner warns before the grace period.
    public var trespassWarnings = 2
    /// `fAITrespassWarningTimer`: "Time before an NPC will call the guards when the player
    /// is trespassing in their home". OpenSky waits this long after the last warning.
    public var trespassCallGuardsSeconds: Float = 5
    /// `fWarningTimer`: the shortest gap between two of an owner's trespass warnings. The
    /// wiki table names no use; this one is OpenSky's reading of the name.
    public var trespassWarningInterval: Float = 5
    /// `iAttackOnSightViolent`: violent gold above this makes an attack-on-sight
    /// faction's guards fight instead of talking.
    public var attackOnSightViolent: Int32 = 2999
    /// `iAttackOnSightNonViolent`, the same for non-violent gold. Its default 0 is
    /// read as "off", because guards arrest a thief with any bounty.
    public var attackOnSightNonViolent: Int32 = 0
    /// `iCrimeGoldStealHorse`: the stolen value of riding a horse somebody else owns.
    /// The theft multiplier applies to it, so 100 at 0.5 is UESP's bounty of 50.
    public var stolenHorseValue: Int32 = 100
    /// `iFavorFriendValue`, `iFavorConfidantValue`, `iFavorAllyValue`, and
    /// `iFavorLoverValue`: the most an item may be worth for a friend of that
    /// relationship rank (1 to 4) to let the player take it.
    public var favourAllowances: [Int32] = [25, 50, 100, 500]
    /// The numbers of the favour test a unique witness takes.
    public var favour = CrimeFavourSettings()

    public static let vanilla = Self()

    public init() {}

    /// The prices one faction charges: the defaults when it sets "Use Defaults", with the
    /// werewolf price of its own `CRVA`, else that `CRVA`, and nil when it has neither.
    public func prices(for faction: Faction) -> CrimePrices? {
        let own = faction.crimeValues.map { CrimePrices(values: $0) }
        guard faction.flags.contains(.crimeGoldUseDefaults) else { return own }
        var prices = defaultPrices
        prices.werewolf = own?.werewolf ?? 0
        return prices
    }

    /// Whether an attack-on-sight faction's guards fight over this gold.
    public func attacksOnSight(nonViolent: Int32, violent: Int32) -> Bool {
        violent > attackOnSightViolent
            || (attackOnSightNonViolent > 0 && nonViolent > attackOnSightNonViolent)
    }

    /// The allowance of a friend of `rank`, or nil below Friend (1). A rank a script
    /// set above Lover counts as Lover.
    public func favourAllowance(forRank rank: Int8) -> Int32? {
        guard rank >= 1, !favourAllowances.isEmpty else { return nil }
        return favourAllowances[min(Int(rank), favourAllowances.count) - 1]
    }

    /// Days served for `bounty`: one per `goldPerJailDay`, at least one, at most
    /// `maximumJailDays`.
    public func sentenceDays(bounty: Int32) -> Int {
        guard bounty > 0 else { return 0 }
        let perDay = max(1, goldPerJailDay)
        return min(max(1, maximumJailDays), max(1, Int(bounty) / perDay))
    }

    /// How many skills lose their progress for a sentence that served `bounty`.
    public func jailSkillLosses(bounty: Int32) -> Int {
        max(0, Int(Float(bounty) * goldSkillPenalty))
    }

    public static func resolve(store: GameSettingStore) -> Self {
        func gold(_ editorID: String, _ fallback: Int32) -> Int32 {
            store.integer(editorID).map { Int32(clamping: max(0, $0)) } ?? fallback
        }
        var settings = vanilla
        let defaults = settings.defaultPrices
        settings.defaultPrices = CrimePrices(
            murder: gold("iCrimeGoldMurder", defaults.murder),
            assault: gold("iCrimeGoldAttack", defaults.assault),
            trespass: gold("iCrimeGoldTrespass", defaults.trespass),
            pickpocket: gold("iCrimeGoldPickpocket", defaults.pickpocket),
            stealMultiplier: store.number("fCrimeGoldSteal") ?? defaults.stealMultiplier,
            escape: gold("iCrimeGoldEscape", defaults.escape),
            werewolf: defaults.werewolf
        )
        settings.attackOnSightViolent = gold("iAttackOnSightViolent", settings.attackOnSightViolent)
        settings.attackOnSightNonViolent = gold(
            "iAttackOnSightNonViolent", settings.attackOnSightNonViolent
        )
        settings.stolenHorseValue = gold("iCrimeGoldStealHorse", settings.stolenHorseValue)
        settings.favourAllowances = zip(
            ["iFavorFriendValue", "iFavorConfidantValue", "iFavorAllyValue", "iFavorLoverValue"],
            settings.favourAllowances
        ).map { gold($0, $1) }
        store.read("iCrimeDaysInPrisonMod", into: &settings, \.goldPerJailDay)
        store.read("iCrimeMaxNumberofDaysinJail", into: &settings, \.maximumJailDays)
        store.read("fCrimeGoldSkillPenaltyMult", into: &settings, \.goldSkillPenalty)
        store.read("iTrespassWarnings", into: &settings, \.trespassWarnings)
        store.read("fAITrespassWarningTimer", into: &settings, \.trespassCallGuardsSeconds)
        store.read("fWarningTimer", into: &settings, \.trespassWarningInterval)
        store.read("iCrimeAlarmRecDistance", into: &settings, \.alarmDistance)
        store.read("fSpeechcraftFavorMax", into: &settings, \.favour.speechMaximum)
        store.read("fSpeechcraftFavorMin", into: &settings, \.favour.speechMinimum)
        store.read("fCrimeFavorMult", into: &settings, \.favour.multiplier)
        settings.favour.baseValue = store.integer("iCrimeFavorBaseValue")
            .map { Int32(clamping: $0) } ?? settings.favour.baseValue
        return settings
    }
}
