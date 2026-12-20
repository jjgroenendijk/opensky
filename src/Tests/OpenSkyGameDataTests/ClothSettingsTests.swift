// `sVerletCape` names the cloth object of the cape armour (docs/skyrim/actors/cape-cloth.md).

import Foundation
import OpenSkyEngineTesting
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import Testing

@Suite("Cloth settings")
struct ClothSettingsTests {
    @Test func theSettingNamesTheCapeObject() throws {
        let store = try GameSettingFixture.store(["sVerletCape": .text("CapeMesh")])
        #expect(ClothSettings.resolve(store: store) { _ in "CapeMesh" }.capeNode == "CapeMesh")
    }

    @Test func withoutTheSettingTheVanillaNameStays() throws {
        let store = try GameSettingFixture.store([:])
        #expect(ClothSettings.resolve(store: store) { _ in "Other" } == .vanilla)
        #expect(ClothSettings.vanilla.capeNode == "VampLordCapeMesh")
    }

    /// A text that does not resolve, or resolves empty, keeps the vanilla name.
    @Test func anEmptyTextKeepsTheVanillaName() throws {
        let store = try GameSettingFixture.store(["sVerletCape": .text("CapeMesh")])
        #expect(ClothSettings.resolve(store: store) { _ in "" } == .vanilla)
        #expect(ClothSettings.resolve(store: store) == .vanilla)
    }
}
