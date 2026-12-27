// Enchantment acceptance against the user's install, headless: a real
// enchanted weapon hits and runs down, and a Fortify One-Handed armour
// enchantment changes a damage number. Both items are found by search, not
// pinned FormID. The summary goes to gitignored `.logs/`: counts, editor IDs,
// and numbers only.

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
@testable import OpenSkyMagicInterface
@testable import OpenSkyProgression
import OpenSkyProgressionInterface
import OpenSkyTagsTesting
import OpenSkyWorldConditions
@testable import OpenSkyWorldState
import Testing

@Suite(.tags(.acceptance))
struct EnchantmentAcceptanceRealDataTests {
    /// The weapon UESP prints as 1000 charge at 18 per use — 55 uses.
    private static let publishedWeaponID: UInt32 = 0x000A_CC70

    /// The stores the chain needs, loaded once.
    private struct Indexes {
        let plugin: String
        let index: RecordIndex
        let effects: MagicEffectStore
        let enchantments: EnchantmentStore
        let items: ItemDefinitionStore

        init(root: GameDataRoot) throws {
            let plugins = ActivePluginFiles.load(root: root)
            plugin = try #require(plugins.first?.name)
            index = RecordIndex(
                plugins: plugins,
                recordTypes: ["MGEF", "ENCH", "WEAP", "ARMO"]
            )
            let effects = MagicEffectStore(index: index)
            self.effects = effects
            let enchantments = EnchantmentStore(index: index, effects: effects)
            self.enchantments = enchantments
            items = try ItemDefinitionStore(
                file: ESMFile(url: root.dataURL.appending(path: plugin)),
                enchantments: ItemEnchantmentResolver(
                    store: enchantments,
                    pluginName: plugin
                )
            )
        }

        /// One item's resolved enchantment, or nil when it carries none.
        func profile(of formID: UInt32) -> ItemEnchantmentProfile? {
            items.definition(FormID(formID))
                .flatMap { ItemEnchantmentProfile.resolve($0, using: enchantments) }
        }

        /// The first worn enchantment whose effect list moves `index`, searched
        /// in ascending FormID order so the answer is the same on every run.
        func firstWornProfile(moving actorValue: Int32) -> ItemEnchantmentProfile? {
            first { $0.isWorn && moves(actorValue, in: $0) }
        }

        /// The first metered contact enchantment whose effects this engine applies to
        /// health. Searched, because the weapon UESP names carries an Absorb effect,
        /// which OpenSky counts but does not apply.
        func firstDamagingContactProfile() -> ItemEnchantmentProfile? {
            let health = ActorValueIdentity.storedIndices[.health] ?? 24
            return first { profile in
                profile.isContact && profile.fullCharge.isMetered
                    && moves(health, in: profile, implementedOnly: true, detrimental: true)
            }
        }

        private func first(
            where matches: (ItemEnchantmentProfile) -> Bool
        ) -> ItemEnchantmentProfile? {
            for formID in items.definitions.keys.sorted() {
                guard let profile = profile(of: formID), matches(profile) else { continue }
                return profile
            }
            return nil
        }

        /// Whether any of `profile`'s entries acts on `actorValue`, optionally
        /// narrowed to an archetype this engine implements and to a detrimental
        /// effect — which together are what "the struck actor loses health" needs.
        private func moves(
            _ actorValue: Int32,
            in profile: ItemEnchantmentProfile,
            implementedOnly: Bool = false,
            detrimental: Bool = false
        ) -> Bool {
            profile.parts.flatMap { part in part.entries.map { (part.plugin, $0) } }
                .contains { plugin, entry in
                    guard
                        let data = effects.resolve(entry, fromPlugin: plugin)?
                            .effect.data,
                        data.relatedActorValue == actorValue
                    else { return false }
                    if
                        implementedOnly,
                        !MagicEffectPlanner.implements(data.archetype)
                    {
                        return false
                    }
                    return !detrimental || data.flags.contains(.detrimental)
                }
        }
    }

    /// The same stack the app wires, minus the window: the target starts at 500 of
    /// everything and regenerates nothing, so a number the test reads is only ever
    /// what the enchantment moved.
    @MainActor
    private struct Session {
        var effects: ActiveEffectRuntime
        let store: WorldStateStore

        init(indexes: Indexes) {
            let store = WorldStateStore()
            self.store = store
            effects = ActiveEffectRuntime(
                values: ActorValueRuntime(
                    store: store,
                    baselines: ActorValueBaselineResolver(
                        fallback: ActorValueBaseline(
                            maximums: ActorValues(repeating: 500),
                            regenPercentPerSecond: .zero
                        )
                    )
                ),
                effects: indexes.effects,
                conditions: ConditionContext(functions: .standard)
            )
        }
    }

    private static let target = ActorValueHolder(
        key: .plugin(name: "skyrim.esm", objectID: 0x0001_3BAC),
        subject: .player
    )

    @Test(.enabled(if: RealDataEnvironment.hasDataRoot))
    @MainActor
    func anEnchantedWeaponAppliesItsEffectsAndAFortifyArmorChangesADamageNumber() throws {
        let root = try #require(RealDataEnvironment.dataRoot)
        let indexes = try Indexes(root: root)
        let perks = try Self.fortifyPerks(root: root)
        var session = Session(indexes: indexes)
        let target = Self.target

        // 1. A real enchanted weapon, resolved the way an equip resolves it, whose
        // effect this engine can carry out.
        let weapon = try #require(indexes.firstDamagingContactProfile())
        #expect(weapon.isContact)
        let fullCharge = weapon.fullCharge
        #expect(fullCharge.usesRemaining >= 1)
        // The published charge table, on the weapon UESP prints it for: the same
        // ratio, on a weapon whose Absorb archetype item 19.6 counts rather than
        // applies. Pinned here too so the acceptance covers both facts.
        let published = try #require(indexes.profile(of: Self.publishedWeaponID))
        #expect(published.fullCharge.usesRemaining == 55)

        // 2. Two landed hits apply its effects and take two uses off it.
        let healthBefore = session.effects.values.current(of: target).health
        var reports: [WeaponEnchantmentReport] = []
        for _ in 0 ..< 2 {
            reports.append(WeaponEnchantmentApplication.apply(
                WeaponEnchantmentHit(
                    profile: weapon,
                    attacker: .player,
                    target: target.key
                ),
                owner: .player,
                target: target,
                using: &session.effects
            ))
        }
        let healthAfter = session.effects.values.current(of: target).health
        let lastCharge = try #require(reports.last?.charge)
        let everyHitFired = reports.allSatisfy(\.didFire)
        #expect(everyHitFired)
        #expect(lastCharge.remaining == fullCharge.remaining - 2 * weapon.costPerUse)
        #expect(lastCharge.usesRemaining == fullCharge.usesRemaining - 2)
        // Absorb Health is detrimental, so the struck actor lost health. The
        // magnitude itself is the record's; what this asserts is that the hit
        // reached the actor-value surface at all.
        #expect(healthAfter < healthBefore)

        // 3. The charge is in the world-state store, so it would land in a save.
        let ledger = EnchantmentLedger(store: session.store)
        #expect(
            ledger.charge(of: weapon, on: .player).usesRemaining
                == fullCharge.usesRemaining - 2
        )

        // 4. A real Fortify One-Handed armour enchantment, worn.
        let oneHanded = try #require(ActorValueIdentity.index(named: "One-Handed Modifier"))
        let armor = try #require(indexes.firstWornProfile(moving: oneHanded))
        let plainDamage = Self.damage(perks, reading: session.effects.values)
        let worn = WornEnchantmentApplication.reconcile(
            worn: [armor], on: .player, using: &session.effects
        )
        #expect(worn.storedCount >= 1)
        let points = try #require(session.effects.values.value(at: oneHanded, on: .player))
        #expect(points > 0)

        // 5. The damage number moved, by exactly the documented multiplier.
        let fortifiedDamage = Self.damage(perks, reading: session.effects.values)
        #expect(plainDamage == 10)
        #expect(abs(fortifiedDamage - 10 * (1 + points / 100)) < 0.001)

        // 6. Taking it off puts the number back.
        WornEnchantmentApplication.removeAll(on: .player, using: &session.effects)
        #expect(session.effects.values.value(at: oneHanded, on: .player) == 0)
        #expect(Self.damage(perks, reading: session.effects.values) == plainDamage)

        try writeSummary(Outcome(
            weapon: weapon,
            charge: (fullCharge, lastCharge),
            health: (healthBefore, healthAfter),
            armor: armor,
            points: points,
            damage: (plainDamage, fortifiedDamage)
        ))
    }

    /// `PerkSkillBoosts`, the player's perk that turns the fortify values into damage.
    @MainActor
    private static func fortifyPerks(root: GameDataRoot) throws -> PerkRuntime {
        var (perks, store) = PerkRuntimeRealDataTests.runtime(root: root)
        let boosts = try #require(store.perk(editorID: "PerkSkillBoosts"))
        perks.add(ReferenceKey(resolved: boosts.id), to: .player)
        return perks
    }

    /// A fixed ten damage with an Iron Sword after the player's perks.
    @MainActor
    private static func damage(
        _ perks: PerkRuntime, reading values: any ActorValueAccess
    ) -> Float {
        var perks = perks
        return perks.modify(
            10, at: .modAttackDamage, on: .player,
            subjects: PerkRuntimeRealDataTests.ironSword,
            actorValue: { values.value(at: $0, on: .player) }
        ).value
    }

    /// Everything the run measured, so the writer takes one argument rather than
    /// six.
    private struct Outcome {
        let weapon: ItemEnchantmentProfile
        let charge: (before: EnchantmentCharge, after: EnchantmentCharge)
        let health: (before: Float, after: Float)
        let armor: ItemEnchantmentProfile
        let points: Float
        let damage: (plain: Float, fortified: Float)
    }

    /// A summary into gitignored `.logs/`, so a pull request can link the run
    /// rather than describe it.
    ///
    /// Anchored on the source file rather than the working directory, which in a
    /// test host is `/` — the same rule the other real-data suites that leave
    /// artifacts behind follow.
    private func writeSummary(_ outcome: Outcome) throws {
        let weapon = outcome.weapon
        let charge = outcome.charge
        let health = outcome.health
        let armor = outcome.armor
        let points = outcome.points
        let damage = outcome.damage
        let directory = try RepositoryLogs.directory("enchantment-acceptance")
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        let text = """
        19.9 enchantment acceptance, issue #472
        weapon:         \(weapon.item) \(weapon.name)
        charge:         \(charge.0.describedLine) -> \(charge.1.describedLine)
        target health:  \(health.0) -> \(health.1)
        worn armor:     \(armor.item) \(armor.name)
        fortify points: \(points)
        melee damage:   \(damage.0) -> \(damage.1)

        """
        try text.write(
            to: directory.appending(path: "acceptance.txt"),
            atomically: true,
            encoding: .utf8
        )
    }
}
