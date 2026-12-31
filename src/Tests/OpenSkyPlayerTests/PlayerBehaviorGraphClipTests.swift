// The player graph finds a clip its character lists outside its own folder, such as a paired
// kill move in the shared kill move folder, whether it reads clips inline or on a worker.

import Foundation
@testable import OpenSkyBehavior
import OpenSkyEngineTesting
@testable import OpenSkyFormatsAnimation
import OpenSkyGameData
@testable import OpenSkyPlayer
import Testing

struct PlayerBehaviorGraphClipTests {
    private static let name = "..\\SharedKillMoves\\Human&SabreCat\\Paired_1HMKillMove.hkx"
    static let path =
        "meshes\\actors\\sharedkillmoves\\human&sabrecat\\paired_1hmkillmove.hkx"

    static func files(clipSets: ProjectClipSets? = nil) throws -> PlayerBehaviorGraphFiles {
        try PlayerBehaviorGraphFiles(
            behaviorPath: BehaviorProjectFixture.folder + "\\behaviors\\0_master.hkx",
            objectGraph: BehaviorProjectFixture.objectGraph(),
            behavior: BehaviorProjectFixture.behavior,
            rig: BehaviorProjectFixture.rig,
            ragdoll: nil,
            clipPaths: [path],
            clipSets: clipSets
        )
    }

    @Test func aWorkerLoadsARelativeClip() throws {
        let clip = try BehaviorFixture.splineClip()
        let graph = try PlayerBehaviorGraph.build(
            Self.files(),
            fileSystem: InMemoryFileSource(),
            clipWorker: ImmediateAssetLoadWorker<String, SplineBehaviorClip> { path in
                #expect(path == Self.path)
                return clip
            }
        )
        _ = graph.clips.hold(named: Self.name, bindingIndex: -1, priority: .prefetch)
        #expect(graph.clips.drain() == 1)
        #expect(graph.clips.clip(named: Self.name, bindingIndex: -1) != nil)
    }

    /// The set file names a project by its file name, whatever its folder.
    @Test func aPlayerGraphTakesTheClipSetsOfItsProject() throws {
        let text = [
            "1", "DefaultMaleData\\DefaultMale.txt", "1", "1HMSolo.txt",
            "V3", "0", "0", "0", "0", ""
        ].joined(separator: "\r\n")
        let library = ClipSetLibrary(files: InMemoryFileSource(
            files: [ClipSetLibrary.path: Data(text.utf8)]
        ))
        let files = try Self.files()
        let man = files.adding(library, project: PlayerBehaviorGraph.characterProjectPath)
        #expect(man.clipSets?.sets.map(\.name) == ["1HMSolo.txt"])
        #expect(files.adding(library, project: "meshes\\a\\wolfproject.hkx").clipSets == nil)
    }

    @Test func anInlineReadMissesAnAbsentRelativeClip() throws {
        let graph = try PlayerBehaviorGraph.build(Self.files(), fileSystem: InMemoryFileSource())
        #expect(graph.clips.clip(named: Self.name, bindingIndex: -1) == nil)
        #expect(graph.clips.missCount == 1)
    }
}
