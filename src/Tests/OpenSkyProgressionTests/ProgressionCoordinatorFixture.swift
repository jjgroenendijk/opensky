// A progression coordinator wired over the perk fixture tree, with every actor
// value fixed at one level.

import Foundation
import OpenSkyConditions
import OpenSkyEngineTesting
import OpenSkyFeaturesTesting
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyProgression
@testable import OpenSkyWorldState

@MainActor
enum ProgressionCoordinatorFixture {
    static func make(
        world: FakeProgressionWorld,
        skillLevel: Float = 15,
        storyEvents: (any StoryEventReporting)? = nil,
        texts: ProgressionTexts = .vanilla,
        information: ActorValueInformationStore? = nil
    ) throws -> ProgressionCoordinator {
        let store = WorldStateStore()
        let index = try PerkRuntimeFixture.index()
        let information = information ?? PerkRuntimeFixture.informationStore(index: index)
        let perkStore = PerkRuntimeFixture.perkStore(index: index)
        let perks = PerkCoordinator(
            world: world,
            runtime: PerkRuntime(
                store: store,
                perks: perkStore,
                conditions: ConditionContext(functions: .empty)
            ),
            baselines: nil,
            pluginName: PerkRuntimeFixture.pluginName
        )
        return ProgressionCoordinator(
            perks: perks,
            world: world,
            data: ProgressionSessionData(
                values: FixedActorValues(store: store, indexedValue: skillLevel),
                information: information,
                perkStore: perkStore,
                texts: texts
            ),
            storyEvents: storyEvents
        )
    }

    /// One-Handed from a localized plugin: its `FULL` is entry 5 of the string table.
    static func localizedInformation() throws -> ActorValueInformationStore {
        let fields = ESMFixture.field("EDID", ESMFixture.zstring("AVOneHanded"))
            + ESMFixture.field("FULL", PerkFixture.word(5))
            + ESMFixture.field("AVSK", PerkFixture.floats([6.3, 0, 2, 0]))
        let plugin = ESMFixture.tes4(flags: 0x81) + ESMFixture.topGroup(
            "AVIF", contents: ESMFixture.record("AVIF", formID: 0x300, data: fields)
        )
        return try ActorValueInformationStore(index: RecordIndex(
            plugins: [("Skyrim.esm", ESMFile(data: plugin))], recordTypes: ["AVIF"]
        ))
    }

    static func strings(_ text: String) -> LocalizedStrings {
        LocalizedStrings(
            vfs: InMemoryFileSource(files: [
                "Strings/Skyrim_English.strings": StringTableFixture.table(
                    kind: .strings, entries: [(id: 5, text: text)]
                )
            ]),
            pluginName: "Skyrim.esm"
        )
    }
}
