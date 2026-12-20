// The attach node of attached references and the particle array exclude list
// (docs/skyrim/formats/placed-references.md, docs/skyrim/formats/art-objects.md#particle-arrays).

import Foundation
import OpenSkyEngineTesting
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import Testing

@Suite("Attach settings")
struct AttachSettingsTests {
    @Test func theSettingNamesTheAttachNode() throws {
        let store = try GameSettingFixture.store(["sRefAttachNodeName": .text("Hook")])
        #expect(AttachNodeSettings.resolve(store: store) { _ in "Hook" }.nodeName == "Hook")
        #expect(AttachNodeSettings.resolve(store: store) { _ in "" }.nodeName == "REF_ATTACH_NODE")
        #expect(AttachNodeSettings.resolve(store: store) == .vanilla)
    }

    @Test func theExcludeListSplitsOnCommasOnly() throws {
        let store = try GameSettingFixture.store([
            "sParticleArrayAttachExcludeList": .text("Node1, Node2,,Node3")
        ])
        let settings = ParticleArraySettings.resolve(store: store) { _ in "Node1, Node2,,Node3" }
        #expect(settings.excludedNodes == ["Node1", " Node2", "Node3"])
        #expect(ParticleArraySettings.resolve(store: store) == .vanilla)
        #expect(ParticleArraySettings.excludedNodes(in: "").isEmpty)
    }
}
