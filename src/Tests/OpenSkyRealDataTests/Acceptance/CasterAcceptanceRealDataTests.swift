// The spell acceptance chain on the real install: find a shipped spell tome,
// read it, ready its spell, cast it, and check that magicka drops and health
// returns. Headless, so it proves the engine chain behind the Cast button, not
// the readout. The summary in `.logs/` holds counts and editor IDs only.

import Foundation
@testable import OpenSkyActors
import OpenSkyConditions
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyMagic
@testable import OpenSkyMagicInterface
@testable import OpenSkyProgressionInterface
import OpenSkyTagsTesting
import OpenSkyWorldConditions
@testable import OpenSkyWorldState
import Testing

@Suite(.tags(.acceptance))
struct CasterAcceptanceRealDataTests {
    /// Forwards a cast's effect list into the real active-effect runtime, which
    /// is exactly what `GameViewController` does.
    @MainActor
    private final class RealCasterWorld: CasterWorld {
        var castingGameDay: Int32 = 0
        var effects: ActiveEffectRuntime

        init(effects: ActiveEffectRuntime) {
            self.effects = effects
        }

        func applyCastEffects(
            _ entries: [MagicItemEffect],
            origin: (plugin: String, source: ActiveEffectSource),
            caster: ReferenceKey,
            on target: ActorValueHolder
        ) -> Int {
            let (pluginName, source) = origin
            return effects.apply(
                entries,
                fromPlugin: pluginName,
                source: source,
                caster: caster,
                on: target
            ).count
        }

        /// The chain casts one self-delivered heal, so nothing leaves the
        /// caster. `SpellDeliveryRealDataTests` covers aimed delivery.
        @discardableResult
        func fireSpellProjectile(_ payload: SpellPayload) -> Bool {
            false
        }

        var playerHoldsSomething: Bool {
            false
        }

        func touchTarget(of _: ReferenceKey) -> ReferenceKey? {
            nil
        }

        func aimedSpellTarget(within range: Float, for caster: ReferenceKey) -> SpellAim {
            .none
        }

        @discardableResult
        func applySpellHit(_ hit: SpellHit) -> SpellHitReport {
            .none
        }
    }

    /// The load order's magic side, indexed once.
    @MainActor
    private struct Data {
        let plugin: String
        let index: RecordIndex
        let effects: MagicEffectStore
        let spells: SpellStore
        let items: ItemDefinitionStore

        init(root: GameDataRoot) throws {
            let esmURL = root.dataURL.appending(path: "Skyrim.esm")
            let file = try ESMFile(url: esmURL)
            plugin = esmURL.lastPathComponent
            index = RecordIndex(
                plugins: ActivePluginFiles.load(root: root, baseFile: file),
                recordTypes: ["MGEF", "SPEL", "SCRL", "EQUP"]
            )
            effects = MagicEffectStore(index: index)
            spells = SpellStore(index: index, effects: effects)
            items = ItemDefinitionStore(file: file)
        }

        /// The tome the game ships for `spell`, found by the link rather than
        /// by name: `BOOK.DATA` carries the SPEL it teaches under the 0x04 flag.
        func tome(teaching spell: ResolvedSpell) -> ItemDefinition? {
            items.definitions(of: .book).first { book in
                items.teachesSpell(book.formID)
                    .flatMap { spells.resolvedID($0, fromPlugin: plugin) } == spell.id
            }
        }

        func key(_ id: FormID) -> ReferenceKey? {
            spells.resolvedID(id, fromPlugin: plugin).map(ReferenceKey.init(resolved:))
        }
    }

    /// The same stack the app wires, minus the window: every actor starts at
    /// 500 of everything and regenerates nothing, so a number the test reads is
    /// only ever what the cast moved.
    @MainActor
    private struct Session {
        let values: ActorValueRuntime
        let spellbook: SpellbookRuntime
        let caster: CasterRuntime
        private let world: RealCasterWorld

        init(data: Data) {
            let store = WorldStateStore()
            values = ActorValueRuntime(
                store: store,
                baselines: ActorValueBaselineResolver(
                    fallback: ActorValueBaseline(
                        maximums: ActorValues(repeating: 500),
                        regenPercentPerSecond: .zero
                    )
                )
            )
            world = RealCasterWorld(
                effects: ActiveEffectRuntime(
                    values: values,
                    effects: data.effects,
                    conditions: ConditionContext(functions: .standard)
                )
            )
            spellbook = SpellbookRuntime(
                store: store,
                spells: data.spells,
                equipSlots: EquipSlotStore(index: data.index)
            )
            caster = CasterRuntime(spellbook: spellbook, values: values, world: world)
        }
    }

    @Test(.enabled(if: RealDataEnvironment.hasDataRoot))
    @MainActor
    func aTomeTeachesASpellThatCastsForMagickaAndRestoresHealth() throws {
        let data = try Data(root: #require(RealDataEnvironment.dataRoot))

        // The spell the acceptance picture uses: fire and forget, self
        // delivery, one instant restore-health entry.
        let spell = try #require(data.spells.spell(editorID: "FastHealing"))
        let spellKey = spell.key
        let tome = try #require(data.tome(teaching: spell))
        let tomeKey = try #require(data.key(tome.formID))
        let taught = try #require(data.items.teachesSpell(tome.formID).flatMap(data.key))
        #expect(taught == spellKey)

        let session = Session(data: data)
        let spellbook = session.spellbook
        let caster = session.caster
        let values = session.values

        // 1. Read the tome.
        let reading = spellbook.read(book: tomeKey, teaching: taught, on: .player)
        #expect(reading.taught)
        #expect(spellbook.knows(spellKey, .player))

        // 2. Ready it to the right hand.
        let readied = try spellbook.equip(spellKey, in: .right, on: .player)
        #expect(readied.hands == .rightHand)

        // 3. Hurt the player so a heal has somewhere to go, then cast.
        values.damage(.health, by: 200, on: .player)
        let healthBefore = values.current(of: .player).health
        let magickaBefore = values.current(of: .player).magicka
        // The caster's school skill lowers the authored cost, so the charge is below it.
        let charged = caster.cost(of: spell, caster: .player)
        #expect(charged < Float(spell.cost.cost))
        #expect(caster.begin(.right, on: .player).failure == nil)
        try caster.advance(delta: #require(spell.data?.chargeTime), on: .player)
        #expect(caster.phase(of: .right) == .ready)
        let outcome = caster.release(.right, on: .player)

        #expect(outcome.isCast)
        let healthAfter = values.current(of: .player).health
        let magickaAfter = values.current(of: .player).magicka
        #expect(magickaAfter == magickaBefore - charged)
        #expect(healthAfter > healthBefore)

        try writeSummary(
            tome: tome.editorID ?? "-",
            spell: spell.editorID ?? "-",
            cost: spell.cost.cost,
            pools: ((magickaBefore, magickaAfter), (healthBefore, healthAfter))
        )
    }

    /// One line into a run directory under gitignored `.logs/`, so a pull request
    /// can link the run rather than describe it.
    private func writeSummary(
        tome: String,
        spell: String,
        cost: UInt32,
        pools: (magicka: (Float, Float), health: (Float, Float))
    ) throws {
        let (magicka, health) = (pools.magicka, pools.health)
        // Resolved through `RepositoryLogs` rather than the working directory,
        // which in a test host is `/` — the same rule the other real-data
        // suites that leave artifacts behind follow.
        let directory = try RepositoryLogs.directory("caster-acceptance")
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        let text = """
        19.7 caster acceptance, issue #470
        read tome:      \(tome)
        learned spell:  \(spell), cost \(cost)
        magicka:        \(magicka.0) -> \(magicka.1)
        health:         \(health.0) -> \(health.1)

        """
        try text.write(
            to: directory.appending(path: "acceptance.txt"),
            atomically: true,
            encoding: .utf8
        )
    }
}
