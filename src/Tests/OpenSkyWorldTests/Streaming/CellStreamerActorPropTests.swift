// An idle prop's assets leave the caches with its actor's cell, because the idle's
// own end finds no reference to remove the prop from by then.

import OpenSkyActorPresentation
import OpenSkyBehavior
import OpenSkyCells
import OpenSkyEngineTesting
import OpenSkyFormatsAnimation
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyRendering
import OpenSkyRuntimeState
import OpenSkyTerrain
import OpenSkyWorld
import OpenSkyWorldFixtures
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import Testing

@MainActor
struct CellStreamerActorPropTests {
    @Test func aPropWhoseActorLeftIsDroppedAndEvicted() {
        let runner = ManualCellBuildRunner()
        let streamer = CellStreamerFixture.makeStreamer(runner: runner, radius: 0)
        let actor = FormID(0x0001_2345)
        streamer.doorState.actorProps[actor] = [ActorPropDraw(
            prop: ActorPropAttachment(modelPath: "clutter\\mug.nif", bone: "WEAPON"),
            assets: CellAssets(
                meshKeys: ["meshes\\clutter\\mug.nif"],
                textureKeys: ["color|mug.dds"]
            )
        )]

        streamer.coverage.evictUnused(CellAssets())

        #expect(streamer.doorState.actorProps.isEmpty)
        #expect(runner.evictedMeshKeys.last == ["meshes\\clutter\\mug.nif"])
        #expect(runner.evictedTextureKeys.last == ["color|mug.dds"])
    }

    /// An object that is only hidden keeps its loaded files; one that is gone gives them back.
    @Test func aHiddenPropStaysLoadedAndARemovedOneIsEvicted() throws {
        let runner = ManualCellBuildRunner()
        let streamer = CellStreamerFixture.makeStreamer(runner: runner, radius: 0)
        let actor = FormID(0x0001_2345)
        let spline = try BehaviorFixture.splineClip(boneIndex: 0)
        let playback = ActorAnimationPlayback(
            actor: actor,
            clip: ActorAnimationClip(
                skeleton: BehaviorProjectFixture.rig, animation: spline.animation,
                binding: spline.binding
            ),
            models: []
        )
        let cell = CellStreamerFixture.coordinate(0, 0)
        let camera = CellGridManager.cellCenter(of: cell)
        streamer.update(cameraPosition: camera)
        runner.complete(cell, with: .success(CellStreamerFixture.cellScene(
            renderScene: RenderScene(instances: [], animations: [playback]),
            location: .exterior(cell)
        )))
        streamer.update(cameraPosition: camera)
        var axe = ActorPropAttachment(modelPath: "axe.nif", bone: "WEAPON")
        let list = ActorPropAttachment(modelPath: "list.nif", bone: "SHIELD")
        streamer.doorState.actorProps[actor] = [
            ActorPropDraw(prop: axe, assets: CellAssets(meshKeys: ["axe"], textureKeys: [])),
            ActorPropDraw(prop: list, assets: CellAssets(meshKeys: ["list"], textureKeys: []))
        ]

        axe.isShown = false
        streamer.props.setActorProps([axe], on: actor)

        let left = streamer.doorState.actorProps[actor] ?? []
        #expect(left.map(\.prop) == [axe])
        #expect(left.map(\.assets.meshKeys) == [["axe"]])
        #expect(runner.evictedMeshKeys.last == ["list"])
    }
}
