// The clip sets of the vanilla set file: a sword picks its weapon set, and a wolf has one set
// (docs/skyrim/animation/clip-loading.md). Asserts on names and counts only.

@testable import OpenSkyBehavior
import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
import OpenSkyGameData
import Testing

struct ClipSetRealDataTests {
    private static let man = "meshes\\actors\\character\\defaultmale.hkx"
    private static let wolf = "meshes\\actors\\canine\\wolfproject.hkx"

    @Test(.enabled(if: RealDataEnvironment.hasDataRoot))
    func aSwordAndAWolfFindTheirSets() throws {
        let files = try VirtualFileSystem(root: #require(RealDataEnvironment.dataRoot))
        let library = ClipSetLibrary(files: files)

        let man = try #require(library.sets(ofProject: Self.man, clipPaths: []))
        let sword = try #require(man.weaponSet(
            for: AnimationHandTypes(right: 1, left: 0)
        ) { _ in 0 })
        #expect(man.sets[sword].name.lowercased().hasPrefix("1hmsolo"))
        #expect(man.sets[sword].files.count == 178)
        #expect(man.set(for: "") { _ in 0 } != nil, "the base set")

        let wolf = try #require(library.sets(ofProject: Self.wolf, clipPaths: []))
        #expect(wolf.sets.count == 1)
        #expect(wolf.set(for: "") { _ in 0 } == 0)
        #expect(wolf.weaponSet(for: AnimationHandTypes(right: 0, left: 0)) { _ in 0 } == nil)
    }
}
