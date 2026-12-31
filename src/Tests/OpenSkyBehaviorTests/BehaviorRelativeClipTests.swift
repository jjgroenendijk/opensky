// The character file lists a clip outside its own animations folder through a relative
// path, such as a paired kill move in the shared kill move folder. A graph finds a clip by
// its file name in that list, and plays nothing for a name the list lacks.

import Foundation
@testable import OpenSkyBehavior
import OpenSkyEngineTesting
@testable import OpenSkyFormatsAnimation
import OpenSkyGameData
import Testing

struct BehaviorRelativeClipTests {
    private static let killMove =
        "meshes\\actors\\sharedkillmoves\\human&sabrecat\\paired_1hmkillmove_sabrecatshorta.hkx"

    @Test func joinResolvesDotComponents() {
        let folder = "meshes\\actors\\character"
        #expect(
            BehaviorProjectAsset.join(
                folder, "..\\SharedKillMoves\\Human&SabreCat\\Paired_1HMKillMove_SabreCatShortA.hkx"
            ) == Self.killMove
        )
        #expect(
            BehaviorProjectAsset.join(
                "meshes\\actors\\character\\_1stperson",
                "../Animations/./x.hkx"
            )
                == "meshes\\actors\\character\\animations\\x.hkx"
        )
        #expect(BehaviorProjectAsset
            .join(folder, "Animations\\Walk.hkx") == folder + "\\animations\\walk.hkx")
    }

    @Test func joinKeepsAParentAboveTheRoot() {
        #expect(BehaviorProjectAsset.join("meshes", "..\\..\\x.hkx") == "..\\x.hkx")
        #expect(BehaviorProjectAsset.join("", "..\\x.hkx") == "..\\x.hkx")
    }

    @Test func aListedRelativeClipLoadsByItsFileName() throws {
        let clip = try BehaviorFixture.splineClip()
        let expected = Self.killMove
        let source = InstallBehaviorClipSource(
            paths: ["meshes\\actors\\character\\animations\\walk.hkx", Self.killMove],
            worker: ImmediateAssetLoadWorker<String, SplineBehaviorClip> { path in
                guard path == expected else { throw RelativeClipTestError.wrongPath(path) }
                return clip
            }
        )
        let name = "Paired_1HMKillMove_SabreCatShortA.hkx"
        #expect(source.clip(named: name, bindingIndex: -1) == nil)
        #expect(source.isLoading(named: name, bindingIndex: -1))
        source.drain()
        #expect(source.clip(named: name, bindingIndex: -1)?.duration == clip.duration)
        #expect(source.missCount == 0)
    }

    @Test func theLastListEntryWithAFileNameWins() throws {
        let clip = try BehaviorFixture.splineClip()
        let later = "meshes\\actors\\character\\animations\\mt\\walk.hkx"
        let source = InstallBehaviorClipSource(
            paths: ["meshes\\actors\\character\\animations\\walk.hkx", later],
            worker: ImmediateAssetLoadWorker<String, SplineBehaviorClip> { path in
                guard path == later else { throw RelativeClipTestError.wrongPath(path) }
                return clip
            }
        )
        _ = source.hold(named: "Walk.hkx", bindingIndex: -1, priority: .prefetch)
        #expect(source.drain() == 1)
        #expect(source.clip(named: "walk.hkx", bindingIndex: -1) != nil)
    }

    @Test func aNameTheListLacksIsAMissWithNoFallback() throws {
        let clip = try BehaviorFixture.splineClip()
        let source = InstallBehaviorClipSource(
            paths: ["meshes\\actors\\character\\animations\\walk.hkx"],
            worker: ImmediateAssetLoadWorker<String, SplineBehaviorClip> { _ in clip }
        )
        let name = "..\\SharedKillMoves\\x.hkx"
        _ = source.hold(named: name, bindingIndex: -1, priority: .prefetch)
        #expect(source.drain() == 0)
        #expect(source.clip(named: name, bindingIndex: -1) == nil)
        #expect(!source.isLoading(named: name, bindingIndex: -1))
        #expect(source.missCount == 1)
        #expect(source.unlistedNames == ["x.hkx"])
    }

    /// Each listed name joins the character's folder; an empty entry lists nothing.
    @Test func theCharacterListGivesTheArchivePaths() {
        let character = HKBCharacterData(
            name: "DefaultMale", rigName: nil, ragdollName: nil, behaviorFilename: nil,
            animationNames: ["Animations/Walk.hkx", nil, "..\\SharedKillMoves\\Kill.HKX"],
            characterPropertyNames: [], unresolved: []
        )
        #expect(BehaviorProjectAsset.listedClipPaths(
            of: character, folder: "meshes\\actors\\character"
        ) == [
            "meshes\\actors\\character\\animations\\walk.hkx",
            "meshes\\actors\\sharedkillmoves\\kill.hkx"
        ])
    }

    @Test func aFileSetWithoutACharacterListsNoClips() throws {
        let set = try #require(BehaviorGapSweep.fileSets(in: [
            "meshes\\actors\\character\\behaviors\\0_master.hkx",
            "meshes\\actors\\character\\animations\\walk.hkx"
        ]).first)
        let source = InstallBehaviorClipSource(fileSystem: InMemoryFileSource(), files: set)
        #expect(source.clip(named: "walk.hkx", bindingIndex: -1) == nil)
        #expect(source.unlistedNames == ["walk.hkx"])
    }

    @Test func aFileSetKnowsItsActorFolder() {
        let sets = BehaviorGapSweep.fileSets(in: [
            "meshes\\actors\\character\\_1stperson\\behaviors\\0_master.hkx",
            "meshes\\actors\\character\\behaviors\\0_master.hkx"
        ])
        #expect(
            sets.map(\.folder)
                == ["meshes\\actors\\character\\_1stperson", "meshes\\actors\\character"]
        )
    }
}

private enum RelativeClipTestError: Error {
    case wrongPath(String)
}
