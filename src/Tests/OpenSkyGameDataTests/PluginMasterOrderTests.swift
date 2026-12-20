// How each plugin's own master list changes the active list
// (docs/skyrim/formats/plugins-txt.md, docs/skyrim/formats/formid.md#tes4-record).

import Foundation
import OpenSkyEngineTesting
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import Testing

struct PluginMasterOrderTests {
    private typealias Facts = PluginMasterOrder.HeaderFacts

    private static func arrange(
        _ active: [String], _ files: [(String, Facts)]
    ) -> (names: [String], result: PluginMasterOrder.Result) {
        let candidates = files.map { (name: $0.0, facts: $0.1) }
        let index = { (name: String) in
            candidates.firstIndex { $0.name.lowercased() == name.lowercased() }
        }
        let result = PluginMasterOrder.arrange(
            active: active.compactMap(index), candidates: candidates, index: index
        )
        return (result.order.map { candidates[$0].name }, result)
    }

    private static func master(_ masters: [String] = [], version: Float = 1.71) -> Facts {
        Facts(isMaster: true, version: version, masters: masters)
    }

    private static func plugin(_ masters: [String] = [], version: Float = 1.71) -> Facts {
        Facts(isMaster: false, version: version, masters: masters)
    }

    @Test func masterFilesLoadBeforeTheOthers() {
        let (names, result) = Self.arrange(["A.esp", "B.esm"], [
            ("A.esp", Self.plugin()), ("B.esm", Self.master())
        ])
        #expect(names == ["B.esm", "A.esp"])
        #expect(result.failures.isEmpty)
    }

    /// A master matches any plugin in Data, active or not, master-flagged or not.
    @Test func anInactiveMasterIsMadeActive() {
        let (names, result) = Self.arrange(["Mod.esp"], [
            ("Mod.esp", Self.plugin(["Base.esp"])), ("Base.esp", Self.plugin())
        ])
        #expect(names == ["Mod.esp", "Base.esp"])
        #expect(result.addedMasters.count == 1)
    }

    @Test func aMasterFilesMastersMoveAheadOfIt() {
        let (names, _) = Self.arrange(["Patch.esm", "Base.esm"], [
            ("Patch.esm", Self.master(["Base.esm"])), ("Base.esm", Self.master())
        ])
        #expect(names == ["Base.esm", "Patch.esm"])
    }

    @Test func aMissingOrTooNewMasterStopsTheLoad() {
        let (_, result) = Self.arrange(["Mod.esp"], [
            ("Mod.esp", Self.plugin(["Gone.esm", "New.esm"])),
            ("New.esm", Self.master(version: 1.8))
        ])
        #expect(result.failures.map(\.reason) == [.missing, .tooNew(1.8)])
        #expect(result.failures.first?
            .description == "Mod.esp needs the master Gone.esm, which is not in Data")
    }

    @Test func aFileAboveTheNewestVersionIsDropped() {
        let (names, result) = Self.arrange(["Old.esm", "New.esp"], [
            ("Old.esm", Self.master()), ("New.esp", Self.plugin(version: 1.8))
        ])
        #expect(names == ["Old.esm"])
        #expect(result.failures.isEmpty)
    }

    @Test func headersOnDiskDecideTheOrder() throws {
        let install = try TemporaryInstall(prefix: "opensky-masters")
        try install.touch(["Skyrim.esm"])
        try ESMFixture.tes4(flags: 0, masters: ["Skyrim.esm", "Base.esp"])
            .write(to: install.dataURL.appending(path: "Mod.esp"))
        try ESMFixture.tes4(flags: 0, masters: ["Skyrim.esm"])
            .write(to: install.dataURL.appending(path: "Base.esp"))
        try ESMFixture.tes4(flags: 1, masters: ["Skyrim.esm"])
            .write(to: install.dataURL.appending(path: "Flagged.esp"))
        let url = install.installURL.appending(path: "plugins.txt", directoryHint: .notDirectory)
        try Data("*Mod.esp\n*Flagged.esp\n".utf8).write(to: url)

        let result = PluginLoadOrder.resolve(
            root: install.root, location: .located(url: url, source: .installFolder)
        )

        #expect(result.entries.map(\.name) == ["Skyrim.esm", "Flagged.esp", "Mod.esp", "Base.esp"])
        #expect(result.entries.last?.origin == .requiredMaster)
        #expect(result.masterFailures.isEmpty)
    }
}
