// A scripted effect reaches the world-state journal, from which its scripts start, also when
// it has no time to run or names no actor value.

import Foundation
@testable import OpenSkyActors
import OpenSkyActorsInterface
import OpenSkyFeaturesTesting
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyMagic
import OpenSkyMagicInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct ScriptedEffectApplicationTests {
    /// The Script archetype.
    nonisolated private static let script: UInt32 = 0x60
    /// An archetype without a rule.
    nonisolated private static let unused: UInt32 = 0x61
    /// A value modifier that names no actor value.
    nonisolated private static let valueless: UInt32 = 0x62

    private func runtime() throws -> ActiveEffectRuntime {
        let vmad = ESMFixture.field(
            "VMAD", VMADFixture.payload(scripts: [VMADFixture.Script("Fire", properties: [])])
        )
        func record(_ id: UInt32, archetype: UInt32) -> Data {
            ActiveEffectFixture.magicEffect(
                formID: id, editorID: "Effect\(id)", name: "Effect",
                data: ActiveEffectFixture.data(archetype: archetype, primaryValue: -1),
                conditions: vmad
            )
        }
        let file = try ActiveEffectFixture.plugin(records: [
            record(Self.script, archetype: 1),
            record(Self.unused, archetype: 13),
            record(Self.valueless, archetype: 0)
        ])
        return ActiveEffectRuntime(
            values: ActorValueRuntime(
                store: WorldStateStore(), baselines: ActorValueBaselineFixture.flat()
            ),
            effects: MagicEffectStore(plugins: [(ActiveEffectFixture.pluginName, file)])
        )
    }

    /// Drinks one entry of `effect`.
    private func apply(
        _ effect: UInt32, duration: UInt32, using runtime: inout ActiveEffectRuntime
    ) -> [ActiveEffect] {
        runtime.apply(
            [MagicItemEffect(
                effect: FormID(effect), magnitude: 1, area: 0, duration: duration,
                conditions: ConditionList()
            )],
            fromPlugin: ActiveEffectFixture.pluginName,
            source: ActiveEffectSource(
                kind: .potion, record: .plugin(name: "base.esm", objectID: 0x700)
            ),
            on: .player
        )
    }

    /// How many effects each write left on the player.
    private func counts(_ runtime: ActiveEffectRuntime, since cursor: UInt64) -> [Int] {
        runtime.store.journalEntries(since: cursor).filter { $0.kind == .activeEffects }.map {
            $0.newValue.flatMap(ActiveEffectState.init(erased:))?.effects.count ?? 0
        }
    }

    @Test(arguments: [script, unused, valueless])
    func anInstantScriptedEffectIsThereForOneMoment(effect: UInt32) throws {
        var runtime = try runtime()
        let cursor = runtime.store.nextJournalSequence
        let stored = apply(effect, duration: 0, using: &runtime)
        #expect(stored.isEmpty)
        #expect(counts(runtime, since: cursor) == [1, 0])
        #expect(runtime.active(on: .player).isEmpty)
    }

    @Test(arguments: [script, unused, valueless])
    func aLastingScriptedEffectStaysForItsDuration(effect: UInt32) throws {
        var runtime = try runtime()
        _ = apply(effect, duration: 2, using: &runtime)
        #expect(runtime.active(on: .player).count == 1)
        for _ in 0 ..< 130 {
            runtime.step(over: [.player])
        }
        #expect(runtime.active(on: .player).isEmpty)
    }
}
