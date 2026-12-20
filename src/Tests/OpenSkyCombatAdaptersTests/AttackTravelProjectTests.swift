// A project's attack travel data loads from the set data file, its clip list, and its
// motion table (docs/skyrim/formats/animation-data.md#animation-set-data).

import Foundation
@testable import OpenSkyCombatAdapters
import OpenSkyFormatsAnimation
import OpenSkyGameData
import Testing

private struct MemoryFiles: GameFileSource {
    let files: [String: Data]

    func exists(_ path: String) -> Bool {
        files[path] != nil
    }

    func contents(forPath path: String) throws -> Data {
        guard let data = files[path] else { throw VFSError.fileNotFound(path: path) }
        return data
    }

    func archiveEntries() -> [VFSEntry] {
        []
    }

    func fileNames(inDirectory _: String) -> [String] {
        []
    }
}

@MainActor
struct AttackTravelProjectTests {
    private static let setData = [
        "1", "DefaultMaleData\\DefaultMale.txt",
        "1", "1HMSolo.txt",
        "V3", "0",
        "1", "iRightHandType", "1", "4",
        "1", "attackStart", "0", "1", "Swing",
        "0", ""
    ].joined(separator: "\r\n")
    private static let clips = [
        "1", "1", "Behaviors\\0_Master.hkx", "1",
        "Swing", "7", "1", "0", "0", "1", "HitFrame:0.5", "", ""
    ].joined(separator: "\n")
    private static let motions = ["7", "1", "1", "1 0 60 80", "0", "", ""].joined(separator: "\n")

    private static func files(setData: Data = Data(setData.utf8)) -> MemoryFiles {
        MemoryFiles(files: [
            AttackTravelProject.setDataPath: setData,
            AttackTravelProject.folder + "defaultmale.txt": Data(clips.utf8),
            AttackTravelProject.folder + "boundanims\\anims_defaultmale.txt": Data(motions.utf8)
        ])
    }

    @Test func aProjectLoadsItsSetsClipsAndMotions() throws {
        let files = Self.files()
        let projects = AttackTravelProjects(worker: ImmediateAssetLoadWorker { project in
            try AttackTravelProject(project: project, files: files)
        })
        // The first ask posts the load; the next one takes it in.
        #expect(projects.project("defaultmale") == nil)
        let project = try #require(projects.project("defaultmale"))
        #expect(project.sets.map(\.name) == ["1HMSolo.txt"])
        #expect(project.clips.clip(named: "Swing") != nil)
        #expect(project.motions.motions[7] != nil)
        #expect(projects.project("wolfproject") == nil)
        #expect(projects.project("wolfproject") == nil)
    }

    @Test func aFileThatIsNotTextFails() {
        let files = Self.files(setData: Data([0xFF, 0xFE, 0xFD]))
        #expect(throws: AttackTravelProjectError.notText(AttackTravelProject.setDataPath)) {
            try AttackTravelProject(project: "defaultmale", files: files)
        }
    }

    @Test func theInstallLoaderLoadsOffTheMainActor() {
        let projects = AttackTravelProjects(files: Self.files())
        #expect(projects.project("defaultmale") == nil)
    }
}
