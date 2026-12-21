// A scene flagged "Repeat while true" plays again right after its last phase
// (docs/skyrim/dialogue/scenes.md).

import Foundation
@testable import OpenSkyDialogue
import OpenSkyDialogueFixtures
import OpenSkyDialogueInterface
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyWorldState
import Testing

@MainActor
struct SceneRepeatTests {
    private static let sceneID: UInt32 = 0x4010

    /// One empty phase; FNAM 0x08 repeats the scene while its (empty) conditions pass.
    private static func repeatScene() throws -> CatalogScene {
        let fields: [(String, Data)] = [
            ("EDID", ESMFixture.zstring("RepeatScene")),
            ("FNAM", ESMFixture.u32(0x08)),
            ("HNAM", Data()), ("NAM0", ESMFixture.zstring("Idle")), ("NEXT", Data()),
            ("NEXT", Data()), ("HNAM", Data()),
            ("PNAM", ESMFixture.u32(DialogueRuntimeFixture.runningQuest))
        ]
        let record = try Scene(record: ESMFixture.record("SCEN", formID: sceneID, fields: fields))
        return CatalogScene(
            formID: FormID(sceneID),
            key: .plugin(name: DialogueFixture.pluginName, objectID: sceneID),
            scene: record
        )
    }

    /// One frame tests the repeat; phase 1 is tested in the next one.
    @Test func aRepeatingScenePlaysAgain() throws {
        let driver = try SceneDriver(Self.repeatScene())
        try driver.start()
        _ = try driver.run(until: .phaseStarted(0))
        #expect(try driver.frames(6) == [
            [], [.phaseCompleted(0, byConditions: false)], [], [.repeated], [.phaseStarted(0)], []
        ])
    }
}
