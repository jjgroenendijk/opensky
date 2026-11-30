// The game's mesh LOD distances pick a detail level.

@testable import OpenSkyRenderCore
import Testing

struct MeshLODDistancesTests {
    /// The Low preset: the first distance is the far one.
    @Test
    func levelsFollowTheDistances() {
        let distances = MeshLODDistances(level1: 4000, level2: 1600)
        #expect(distances.level(distance: 100) == 0)
        #expect(distances.level(distance: 1600) == 0)
        #expect(distances.level(distance: 2500) == 1)
        #expect(distances.level(distance: 4000) == 1)
        #expect(distances.level(distance: 9000) == 2)
    }

    @Test
    func noSwitchInsideTheShadowDistance() {
        let distances = MeshLODDistances(level1: 9000, level2: 2000, shadowDistance: 8000)
        #expect(distances.level1 == 9000)
        #expect(distances.level2 == 8000)
        #expect(!MeshLODDistances(level1: 0, level2: 0, shadowDistance: 8000).isOn(forTree: false))
    }

    @Test
    func zeroNeverSwitches() {
        #expect(!MeshLODDistances.off.isOn(forTree: false))
        #expect(!MeshLODDistances.off.isOn(forTree: true))
        #expect(MeshLODDistances.off.level(distance: 1e6, isTree: true) == 0)
        #expect(MeshLODDistances(level1: 0, level2: 4000).level(distance: 1e6) == 1)
        #expect(MeshLODDistances(level1: 2000, level2: 0).level(distance: 1000) == 0)
        #expect(MeshLODDistances(level1: 2000, level2: 0).level(distance: 3000) == 2)
    }

    /// Trees keep their own distances whatever the settings say.
    @Test
    func treesUseTheirOwnDistances() {
        let distances = MeshLODDistances(level1: 0, level2: 0)
        #expect(distances.isOn(forTree: true))
        #expect(distances.level(distance: 2000, isTree: true) == 0)
        #expect(distances.level(distance: 2500, isTree: true) == 1)
        #expect(distances.level(distance: 3000, isTree: true) == 2)
        #expect(distances.level(distance: 3000) == 0)
        // With the default shadow distance both become 8000: no middle band.
        let floored = MeshLODDistances(level1: 0, level2: 0, shadowDistance: 8000)
        #expect(floored.level(distance: 7999, isTree: true) == 0)
        #expect(floored.level(distance: 8001, isTree: true) == 2)
    }
}
