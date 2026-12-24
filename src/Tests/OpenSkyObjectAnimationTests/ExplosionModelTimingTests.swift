// The hit time and the life of an explosion come from its model's area effect sequence
// (docs/skyrim/combat/explosions.md#the-life-of-an-explosion).

import Foundation
@testable import OpenSkyFormatsMesh
import OpenSkyFormatsTesting
import OpenSkyGameData
@testable import OpenSkyObjectAnimation
import OpenSkyPlayer
@testable import OpenSkyRendering
import OpenSkyWorldInterface
import simd
import Testing

private struct OneModel: GameFileSource {
    let path: String
    let data: Data

    func exists(_ path: String) -> Bool {
        path == self.path
    }

    func contents(forPath path: String) throws -> Data {
        guard exists(path) else { throw VFSError.fileNotFound(path: path) }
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
struct ExplosionModelTimingTests {
    private func sequence(
        _ name: String, end: Float, keys: [(Float, String)] = []
    ) -> NIFSequence {
        NIFSequence(
            name: name,
            timing: ControllerTiming(
                cycle: .clamp, frequency: 1, phase: 0, startTime: 0, stopTime: end
            ),
            textKeys: keys.map { NIFKey(time: $0.0, value: $0.1) }, tracks: []
        )
    }

    @Test func theFirstKeyThatStartsWithHitGivesTheHitTime() {
        let timing = ExplosionModelTiming(sequences: [
            sequence("Idle", end: 20, keys: [(5, "Hit")]),
            sequence(
                "specialidle_AREAEFFECT", end: 2,
                keys: [(0, "start"), (0.25, "hitFrame"), (0.5, "Hit"), (2, "end")]
            )
        ])
        #expect(timing.hitSeconds == 0.25)
        #expect(timing.lifeSeconds == 3)
        #expect(timing.lightSeconds == 1.5)
    }

    @Test func aLongSequenceLengthensTheLife() {
        let timing = ExplosionModelTiming(sequences: [
            sequence("SpecialIdle_AreaEffect", end: 14)
        ])
        #expect(timing.hitSeconds == 0)
        #expect(timing.lifeSeconds == 14)
    }

    @Test func otherSequencesChangeNothing() {
        let timing = ExplosionModelTiming(sequences: [
            sequence("Idle", end: 20, keys: [(5, "Hit")])
        ])
        #expect(timing == ExplosionModelTiming())
    }

    private func poser(files: (any GameFileSource)?) -> EffectModelPoser {
        EffectModelPoser(
            files: { files }, meshes: { nil },
            graphs: EffectGraphCoordinator(world: FakeEffectWorld(), files: { nil }),
            makePlayback: { SkinnedPosePlayback(skeleton: $0, pose: $1, models: [$2]) }
        )
    }

    @Test func aModelStartsOnceItHasLoaded() {
        let root = NIFFixture.niNode(prefix: NIFFixture.avObjectPrefix(), children: [])
        let poser = poser(files: OneModel(
            path: "meshes\\fx\\blast.nif",
            data: NIFFixture.file(blocks: [NIFFixture.Block("NiNode", root)])
        ))
        #expect(poser.explosionModelState("fx/blast.nif") == .loading)
        #expect(poser.explosionModelState("fx/gone.nif") == .loading)
        AssetLoadQueue.background.sync {}
        #expect(poser.explosionModelState("fx/blast.nif") == .loaded(ExplosionModelTiming()))
        #expect(poser.explosionModelState("fx/gone.nif") == .failed)
    }

    @Test func aLoadedModelCarriesItsBlastNodes() throws {
        var node = NIFFixture.niNode(
            prefix: NIFFixture.avObjectPrefix(translation: SIMD3(0, 0, 10)), children: []
        )
        node.append(contentsOf: [1, 2, 0])
        let root = NIFFixture.niNode(prefix: NIFFixture.avObjectPrefix(), children: [1])
        let poser = poser(files: OneModel(
            path: "meshes\\clutter\\barrel.nif",
            data: NIFFixture.file(blocks: [
                NIFFixture.Block("NiNode", root), NIFFixture.Block("BSBlastNode", node)
            ])
        ))
        #expect(poser.explosionModelState("clutter/barrel.nif") == .loading)
        AssetLoadQueue.background.sync {}
        guard case let .loaded(model) = poser.explosionModelState("clutter/barrel.nif") else {
            Issue.record("the model did not load")
            return
        }
        let marker = try #require(model.markers.first)
        #expect(marker.transform.columns.3.z == 10)
        #expect((0 ... 3).filter(marker.isActive) == [1, 2])
        #expect(model.bound == nil, "it has no shape")
    }

    @Test func withoutFilesNoModelLoads() {
        #expect(poser(files: nil).explosionModelState("fx/blast.nif") == .failed)
    }
}
