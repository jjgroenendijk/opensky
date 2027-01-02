// An idle prop's assets leave the caches with its actor's cell, because the idle's
// own end finds no reference to remove the prop from by then.

import OpenSkyActorPresentation
import OpenSkyBehavior
import OpenSkyCells
import OpenSkyEngineTesting
import OpenSkyFormatsAnimation
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPlayer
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

    /// The renderer holds the player's body, so its objects do not wait for a cell's actor.
    @Test func thePlayersPropsStayBetweenCells() {
        let runner = ManualCellBuildRunner()
        let streamer = CellStreamerFixture.makeStreamer(runner: runner, radius: 0)
        var held: [PlayerHeldModels] = []
        streamer.events.onPlayerPropsChanged = { held.append($0) }
        let player = FormID(0x14)
        let lute = ActorPropAttachment(modelPath: "lute.nif", bone: "WEAPON")
        streamer.props.setActorProps([lute], on: player)
        #expect(streamer.doorState.actorProps[player]?.map(\.prop) == [lute])
        #expect(held.map(\.locksView) == [false], "the model is still loading")

        streamer.coverage.evictUnused(CellAssets())
        #expect(streamer.doorState.actorProps[player]?.count == 1)
        streamer.props.setActorProps([], on: player)
        #expect(streamer.doorState.actorProps.isEmpty)
    }

    /// The view at the end of the load picks the skeleton, and a hidden object locks the view.
    @Test func thePlayersObjectHangsOnTheViewInUse() {
        let runner = ManualCellBuildRunner()
        let streamer = CellStreamerFixture.makeStreamer(runner: runner, radius: 0)
        var held = PlayerHeldModels()
        var isFirstPerson = false
        streamer.events.onPlayerPropsChanged = { held = $0 }
        streamer.events.isFirstPersonView = { isFirstPerson }
        let player = FormID(0x14)
        var lute = ActorPropAttachment(modelPath: "lute.nif", bone: "WEAPON", isShown: false)
        streamer.props.setActorProps([lute], on: player)
        isFirstPerson = true
        runner.completeActorProp()
        #expect(!streamer.props.integrateActorProps())
        #expect(!held.locksView, "the arms need the model fitted to them")
        #expect(runner.enqueuedActorProps.last?.skeletonPath
            == PlayerBehaviorGraph.firstPersonRigPath)
        runner.completeActorProp()
        _ = streamer.props.integrateActorProps()
        #expect(held.locksView)
        #expect(held.arms.isEmpty)
        lute.isShown = true
        streamer.props.setActorProps([lute], on: player)
        #expect(held.arms.count == 1)
        isFirstPerson = false
        streamer.props.setActorProps([lute], on: player)
        #expect(held.body.isEmpty)
        streamer.props.setActorProps([], on: player)
        #expect(!held.locksView)
        #expect(held.arms.isEmpty)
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
