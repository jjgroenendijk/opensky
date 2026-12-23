// The spells an actor is authored with: the NPC_ `SPLO` run through the template chain
// (ACBS `Use Spell List`) plus its traits race's `SPLO`. Record-side and immutable.
// LVSP entries roll for the actor's base through the template resolver's
// `LeveledListRoller`, because vanilla casters keep their attack spells there
// (`LvlBanditWizard`). See docs/skyrim/ai/ai-spell-use.md and docs/skyrim/items/leveled-lists.md.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData

/// One actor's authored spell list, kept split so an inspector can say which
/// half a spell came from.
nonisolated public struct ActorSpellBaseline: Equatable, Sendable {
    /// The NPC_'s own `SPLO` run, from whichever chain record supplies it.
    public let actorSpells: [FormID]
    /// The `SPLO` run on the RACE the actor is a member of.
    public let raceSpells: [FormID]

    /// Both lists, actor first, with a FormID named by both kept once. Order is
    /// the record's own, so two runs of the same session grant the same list in
    /// the same sequence.
    public var all: [FormID] {
        var seen: Set<UInt32> = []
        return (actorSpells + raceSpells).filter { seen.insert($0.rawValue).inserted }
    }

    /// An actor with no records behind it — a summon, a synthetic fixture.
    public static let none = ActorSpellBaseline(actorSpells: [], raceSpells: [])
}

/// Re-derives actor spell lists from plugin data.
nonisolated public struct ActorSpellBaselineResolver: Sendable {
    /// Deepest leveled-spell nesting followed before expansion gives up. The
    /// visited set catches a list that points at itself; this cap catches the
    /// long chain that is technically acyclic and still nonsense. The same
    /// number and the same reason as `InventoryBaselineResolver`.
    static let maximumLeveledDepth = 8

    /// Template-chain resolution, which supplies the NPC_ list, the race and
    /// the LVSP index an entry may route through.
    public private(set) var templates: ActorTemplateResolver
    /// RACE decodes by raw FormID, which supply the race list.
    public let races: [UInt32: Race]

    /// This resolver for one placed reference's roll.
    public func rolling(_ roll: LeveledRoll?) -> Self {
        var copy = self
        copy.templates = templates.rolling(roll)
        return copy
    }

    /// Built from the indexes the actor-value side already loaded, rather than
    /// walking the plugin a second time for records that are already in memory.
    public init(actorValues: ActorValueResolver) {
        templates = actorValues.templates
        races = actorValues.races
    }

    init(templates: ActorTemplateResolver, races: [UInt32: Race]) {
        self.templates = templates
        self.races = races
    }

    /// The spell list plugin data authors for `base`. A broken template chain gives an
    /// empty baseline, as in `InventoryBaselineResolver.actorBaseline`.
    public func baseline(for base: FormID) -> ActorSpellBaseline {
        guard let resolved = attempt({ try templates.resolveSpells(base: base) })
        else { return .none }
        return ActorSpellBaseline(
            actorSpells: expand(resolved.spells.value, for: base),
            raceSpells: resolved.race.value.map { raceSpells(of: $0, for: base) } ?? []
        )
    }

    /// The spells `race` gives to an actor of `base`, whatever race its record names.
    func raceSpells(of race: FormID, for base: FormID) -> [FormID] {
        expand(races[race.rawValue]?.spells ?? [], for: base)
    }

    /// `list` with every entry that names an LVSP replaced by the spells that
    /// list rolls for `base`.
    ///
    /// An entry naming nothing this index knows is kept as it is: it may be a
    /// SPEL, which this type does not resolve — `SpellbookRuntime.resolve` is
    /// what decides whether a link is a spell the load order still carries.
    private func expand(_ list: [FormID], for base: FormID) -> [FormID] {
        let roll = templates.roll(for: base)
        return list.flatMap {
            expand($0, roll: roll, depth: 0, visiting: [])
        }
    }

    private func expand(
        _ id: FormID,
        roll: LeveledRoll,
        depth: Int,
        visiting: Set<UInt32>
    ) -> [FormID] {
        guard
            depth < Self.maximumLeveledDepth,
            let list = templates.leveledSpells[id.rawValue],
            !visiting.contains(id.rawValue)
        else { return [id] }
        let picks = templates.leveling.roll(list, count: 1, request: roll.request, seed: roll.seed)
        return picks.flatMap {
            expand(
                $0.entry.reference, roll: roll,
                depth: depth + 1, visiting: visiting.union([id.rawValue])
            )
        }
    }

    /// The spell list for one actor-value subject, rolled by a placed actor's `roll`.
    public func baseline(
        for subject: ActorValueSubject, roll: LeveledRoll? = nil
    ) -> ActorSpellBaseline {
        switch subject {
        case let .actor(base): rolling(roll).baseline(for: base)
        case .player: baseline(for: MenuRecordData.playerBase)
        case .generated: .none
        }
    }
}
