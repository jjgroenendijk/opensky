// What a crime is, and what one is worth. Seven kinds: theft, pickpocketing, assault,
// murder, trespass, a jail escape, and a seen werewolf or vampire lord transformation.
// Prices come from each crime faction's `CRVA`, or from the `iCrimeGold*` settings when
// the faction sets "Use Defaults"; both match UESP's bounty table
// (<https://en.uesp.net/wiki/Skyrim:Crime>). See docs/skyrim/crime/bounty.md.

import Foundation
public import OpenSkyFormatsESM
public import OpenSkyGameData

/// One kind of crime the engine can witness happening.
nonisolated public enum CrimeKind: String, CaseIterable, Equatable, Sendable, Comparable {
    /// Taking a reference somebody else owns, whether off the ground or out of
    /// their container.
    case theft
    /// A pickpocket attempt the target noticed. It costs the flat `CRVA` pickpocket price.
    case pickpocket
    /// The first blow against an actor that was not already hostile.
    case assault
    /// That actor dying of it.
    case murder
    /// Being somewhere an owner has not let this actor be.
    case trespass
    /// Leaving jail before the sentence ends. It costs the `CRVA` escape price.
    case escape
    /// Being seen changing into or out of a werewolf or a vampire lord
    /// (`Game.SendWereWolfTransformation`).
    case werewolf

    /// The kinds the ledger counts, in the order the save writes them. The werewolf
    /// count only decides whether a change still costs gold.
    public static let counted: [CrimeKind] = [
        .theft, .pickpocket, .assault, .murder, .trespass, .escape, .werewolf
    ]

    /// Report ordering, which is also the order the save writes counts in.
    public static func < (lhs: Self, rhs: Self) -> Bool {
        guard
            let left = allCases.firstIndex(of: lhs),
            let right = allCases.firstIndex(of: rhs)
        else { return false }
        return left < right
    }

    /// The FACT flag that makes this faction ignore the crime entirely; nil when no
    /// flag can. Bit names and values are xEdit's `wbFACT` DATA flags, which UESP's
    /// FACT page spells identically; `Faction.Flags` carries them.
    public var ignoreFlag: Faction.Flags? {
        switch self {
        case .theft: .ignoreStealing
        case .pickpocket: .ignorePickpocket
        case .escape: nil
        case .assault: .ignoreAssault
        case .murder: .ignoreMurder
        case .trespass: .ignoreTrespass
        case .werewolf: .ignoreWerewolf
        }
    }

    /// Whether the bounty lands in the violent half of the ledger: the "Major
    /// Crimes" of <https://ck.uesp.net/wiki/Crime> (assault, murder, escape). [WARNING]
    /// The werewolf change is a "Special Crime" there; violent is our reading.
    public var isViolent: Bool {
        switch self {
        case .assault, .murder, .escape, .werewolf: true
        case .theft, .pickpocket, .trespass: false
        }
    }
}

/// Some copies of one item that a theft took.
nonisolated public struct StolenStack: Equatable, Sendable {
    public let item: FormID
    public let count: Int32
    /// The copies that count for the value of the theft. A copy marked with another owner than
    /// the container's does not (docs/skyrim/crime/bounty.md#what-is-a-theft).
    public let valuedCount: Int32

    /// Without `valuedCount`, every copy counts.
    public init(item: FormID, count: Int32, valuedCount: Int32? = nil) {
        self.item = item
        self.count = max(0, count)
        self.valuedCount = max(0, valuedCount ?? count)
    }
}

/// One crime, fully described: who did it, to whom, where, who answers for it,
/// and whether anybody saw. The caller resolves the crime faction once.
nonisolated public struct CrimeEvent: Equatable, Sendable {
    public let kind: CrimeKind
    /// Who committed it. The player in every path this milestone builds; the
    /// field is general because a follower commanded to steal is the same event
    /// with a different perpetrator.
    public let perpetrator: ReferenceKey
    /// The owner robbed or the actor struck, or nil for a crime with no
    /// individual victim — a trespass against a faction-owned building.
    public let victim: ReferenceKey?
    /// The crime faction that charges the crime, or nil when none does. Then it costs
    /// nothing, as the killing of a bandit does.
    public var crimeFaction: ReferenceKey?
    /// Cell the act happened in, so the ledger write is attributed to the cell
    /// whose rebuild made it visible.
    public let cell: CellSceneLocation?
    /// Whether a live witness detected the perpetrator as it happened.
    ///
    /// Resolved by the caller through `CrimeWitnessSource` rather than here,
    /// because witnessing is a perception question and this is a value type.
    public var witnessed: Bool
    /// Total gold value of what was taken, before the steal multiplier. Zero
    /// for every kind but theft.
    public var stolenValue: Int64
    /// How many items a theft took, for the "Items Stolen" stat.
    public var stolenCount: Int32 = 0
    /// True for riding an owned horse, which counts "Horses Stolen" instead.
    public var isHorseTheft = false
    /// The faction of the place, which only counts the value of a theft nobody detects.
    public var placeFaction: ReferenceKey?
    /// An alarm from a script. The flags of the faction that charges it do not count.
    public var isScripted = false
    /// False for an assault on a simple actor, which no story event tells.
    public var hasStoryEvent = true
    /// What a theft took, so a victim can take it back. Empty for a horse.
    public var stolenStacks: [StolenStack] = []

    public init(
        kind: CrimeKind,
        perpetrator: ReferenceKey,
        victim: ReferenceKey? = nil,
        crimeFaction: ReferenceKey? = nil,
        cell: CellSceneLocation? = nil,
        witnessed: Bool = false,
        stolenValue: Int64 = 0
    ) {
        self.kind = kind
        self.perpetrator = perpetrator
        self.victim = victim
        self.crimeFaction = crimeFaction
        self.cell = cell
        self.witnessed = witnessed
        self.stolenValue = stolenValue
    }
}

/// The bounty one faction charges for one crime: its `CRVA` block, or the game
/// setting defaults when the faction sets "Use Defaults".
nonisolated public struct CrimeGoldTable: Equatable, Sendable {
    public let prices: CrimePrices?

    /// Nothing priced, which is what a faction with no `CRVA` charges: zero for
    /// every kind, and the crime is still counted.
    static let unpriced = CrimeGoldTable(prices: nil)

    public init(prices: CrimePrices?) {
        self.prices = prices
    }

    init(values: Faction.CrimeValues?) {
        self.init(prices: values.map { CrimePrices(values: $0) })
    }

    public init(faction: Faction, settings: CrimeSettings = .vanilla) {
        self.init(prices: settings.prices(for: faction))
    }

    /// What `event` costs, in gold. Theft is the item value times the steal
    /// multiplier, rounded down (<https://en.uesp.net/wiki/Skyrim:Crime>), and at least
    /// 1 unless the multiplier is 0. The others are flat amounts.
    public func bounty(for event: CrimeEvent) -> Int32 {
        guard let prices else { return 0 }
        return switch event.kind {
        case .pickpocket: prices.pickpocket
        case .escape: prices.escape
        case .theft: Self.stealBounty(of: event.stolenValue, multiplier: prices.stealMultiplier)
        case .assault: prices.assault
        case .murder: prices.murder
        case .trespass: prices.trespass
        case .werewolf: prices.werewolf
        }
    }

    /// The theft amount on its own, so a readout can price a take before it
    /// happens.
    ///
    /// Computed in `Double` and clamped into `Int32`: a mod may author a large
    /// multiplier, and a stack of a thousand jewels times it must saturate
    /// rather than wrap into a negative bounty.
    public static func stealBounty(of value: Int64, multiplier: Float) -> Int32 {
        guard multiplier.isFinite, multiplier > 0 else { return 0 }
        let gold = (Double(max(0, value)) * Double(multiplier)).rounded(.down)
        return Int32(clamping: max(1, Int64(gold)))
    }
}
