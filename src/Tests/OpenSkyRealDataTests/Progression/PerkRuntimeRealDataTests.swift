// Perk runtime spot check on the real load order: a pinned vanilla damage perk
// moves the melee number in the documented direction and by the documented size.

import Foundation
@testable import OpenSkyActors
@testable import OpenSkyActorsInterface
@testable import OpenSkyCombat
@testable import OpenSkyCombatInterface
import OpenSkyConditions
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyMagic
import OpenSkyMagicInterface
@testable import OpenSkyProgression
@testable import OpenSkyProgressionInterface
import OpenSkyWorldConditions
@testable import OpenSkyWorldState
import Testing

struct PerkRuntimeRealDataTests {
    /// A ten-damage swing, which is a sword's order of magnitude and keeps the
    /// assertion arithmetic rather than data-dependent.
    private static let baseDamage: Float = 10

    @MainActor
    static func runtime(root: GameDataRoot) -> (PerkRuntime, PerkStore) {
        let store = PerkStoreLoader.load(root: root)
        var conditions = ConditionContext(functions: .standard)
        conditions.data = ConditionDataResolution(
            keywords: KeywordStore(index: RecordIndex(
                plugins: ActivePluginFiles.load(root: root), recordTypes: ["KYWD", "WEAP"]
            )),
            sourcePlugin: "Skyrim.esm"
        )
        return (
            PerkRuntime(
                store: WorldStateStore(),
                perks: store,
                conditions: conditions
            ),
            store
        )
    }

    /// The Iron Sword, whose keyword `WeapTypeSword` the Armsman weapon tab asks for.
    static let ironSword = PerkEvaluationSubjects(owner: .player).binding(
        .weapon,
        to: ConditionFormSubject(id: ResolvedFormID(plugin: "Skyrim.esm", objectID: 0x012EB7))
    )

    /// `Armsman00` is authored as `Mod Attack Damage` × 1.2 with a perk-owner
    /// tab carrying `HasPerk Armsman20 == 0` and a weapon-type tab. So a player who
    /// owns the first rank alone deals 1.2× with a sword, and 1× with no weapon.
    @MainActor
    @Test(.enabled(if: RealDataEnvironment.hasDataRoot))
    func grantingArmsmanMovesTheMeleeNumberByTheAuthoredFactor() throws {
        let root = try #require(RealDataEnvironment.dataRoot)
        var (perks, store) = Self.runtime(root: root)
        let armsman = try #require(store.perk(editorID: "Armsman00"))
        let weapon = MeleeWeaponProfile(damage: Self.baseDamage, reach: 1, handType: .sword)

        let before = MeleeDamage.resolve(weapon: weapon, block: nil, settings: .synthetic)
        #expect(before.applied == Self.baseDamage)

        perks.add(ReferenceKey(resolved: armsman.id), to: .player)
        let empty = perks.multiplier(at: PerkEntryPoint(rawValue: 35), on: .player)
        #expect(empty == 1)
        let multiplier = perks.multiplier(
            at: PerkEntryPoint(rawValue: 35), on: .player, subjects: Self.ironSword
        )
        let after = MeleeDamage.resolve(
            weapon: weapon,
            block: nil,
            settings: .synthetic,
            strike: WeaponStrike(damage: Self.baseDamage * multiplier)
        )

        #expect(multiplier > 1)
        #expect(abs(multiplier - 1.2) < 0.0001)
        #expect(after.applied > before.applied)
        #expect(abs(after.applied - Self.baseDamage * 1.2) < 0.001)
        #expect(perks.tally.unboundConditionSubjects[.weapon] == 1)
        print(
            "[INFO] Armsman00: melee \(before.applied) -> \(after.applied) "
                + "(x\(multiplier)), unbound tabs "
                + "\(perks.tally.unboundConditionSubjects.count)"
        )
    }

    /// The rank chain's own switch, against the real records: owning both ranks
    /// applies the later one alone, because `Armsman00` carries
    /// `HasPerk Armsman20 == 0`. Without the `HasPerk` condition function every
    /// rank of every vanilla chain would stack.
    @MainActor
    @Test(.enabled(if: RealDataEnvironment.hasDataRoot))
    func aLaterRankSwitchesTheEarlierOneOff() throws {
        let root = try #require(RealDataEnvironment.dataRoot)
        var (perks, store) = Self.runtime(root: root)
        let first = try #require(store.perk(editorID: "Armsman00"))
        let second = try #require(store.perk(editorID: "Armsman20"))
        let attackDamage = PerkEntryPoint(rawValue: 35)

        perks.add(ReferenceKey(resolved: first.id), to: .player)
        perks.add(ReferenceKey(resolved: second.id), to: .player)
        let outcome = perks.modify(
            Self.baseDamage, at: attackDamage, on: .player, subjects: Self.ironSword
        )

        // The second rank alone: 1.4 rather than 1.2 x 1.4.
        #expect(outcome.applied == 1)
        #expect(abs(outcome.value - Self.baseDamage * 1.4) < 0.001)
        #expect(perks.tally.conditionsFailed >= 1)
        print(
            "[INFO] Armsman00 + Armsman20: \(Self.baseDamage) -> \(outcome.value), "
                + "effects applied \(outcome.applied)"
        )
    }

    /// The spell-cost seam against a real record.
    ///
    /// `Flames` costs 24 and names `DestructionNovice00` in SPIT, and that
    /// perk's only effect is `Mod Spell Cost` x 0.5 — the same discount authored
    /// twice. A caster who owns it pays half, not a quarter, which is what the
    /// no-double-count rule in `CasterRuntimePerkCost` exists for.
    @MainActor
    @Test(.enabled(if: RealDataEnvironment.hasDataRoot))
    func theHalfCostPerkHalvesARealSpellOnlyForItsOwner() throws {
        let root = try #require(RealDataEnvironment.dataRoot)
        let plugins = ActivePluginFiles.load(root: root)
        let index = RecordIndex(
            plugins: plugins, recordTypes: ["MGEF", "SPEL", "SCRL", "EQUP", "PERK"]
        )
        let spells = SpellStore(index: index, effects: MagicEffectStore(index: index))
        let store = WorldStateStore()
        let caster = CasterRuntime(
            spellbook: SpellbookRuntime(
                store: store, spells: spells, equipSlots: EquipSlotStore(index: index)
            ),
            values: ActorValueRuntime(store: store, baselines: ActorValueBaselineResolver())
        )
        var perks = PerkRuntime(
            store: store,
            perks: PerkStore(index: index, spells: spells),
            conditions: ConditionContext(functions: .standard)
        )
        // The entry's spell tab asks `SpellHasCastingPerk`, which reads the spell
        // store the app's magic seam supplies.
        perks.conditions.magic = MagicConditionResolution(
            spells: spells, sourcePlugin: "Skyrim.esm"
        )
        // Flames is the vanilla Novice Destruction spell every character starts
        // with, and its SPIT names the Novice Destruction perk.
        let flames = try #require(spells.spell(editorID: "Flames"))
        let link = try #require(flames.data?.halfCostPerk)
        let perk = try #require(perks.perks.resolve(link, fromPlugin: flames.sourcePlugin))

        caster.perks = perks
        let full = caster.cost(of: flames, caster: .player)
        perks.add(ReferenceKey(resolved: perk.id), to: .player)
        caster.perks = perks
        let halved = caster.cost(of: flames, caster: .player)

        #expect(full > 0)
        #expect(abs(halved - full / 2) < 0.001)
        // Not a quarter: the header link and the entry point are one discount.
        #expect(halved > full / 4)
        #expect(SpellCostRules.reducesSpellCost(perk))
        print(
            "[INFO] \(flames.displayName) cost \(full) -> \(halved) with "
                + "\(perk.editorID ?? perk.id.description)"
        )
    }
}
